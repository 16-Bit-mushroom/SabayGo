"""The fare in force (brief Table 27, `Fare_Matrix` with `EffectiveFrom`).

Per stop pair on a route, the fare is the row with the latest
`effective_from` on or before the trip's service date. A fare change is a
new row dated when it takes effect, never an edit of one already in
force, so a trip keeps the fare of its own day and a change set ahead
waits for its date.

What a passenger pays is the `fare_rule` setting (migration 045):

    one_price     every passenger pays the route's full price -- the fare
                  from its first stop to its last -- wherever they get off
                  (A2Z's interview, 17 Dec 2026: off at Kidapawan on a
                  Cotabato van still pays Cotabato). The default.
    by_drop_off   the fare of the passenger's own pair of stops, the rule
                  until then and the one on A2Z's trip ticket No. 0012223.

The passenger still names a drop-off under either rule: it says where the
van stops for them. A seat already reserved keeps the fare on its booking.

Read fares through this class only. Search, the Dispatcher's walk-in
preview and the charge itself all ask it, so the screen cannot quote one
price while the booking charges another.
"""

from __future__ import annotations

import datetime as dt
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.infrastructure.models import FareMatrix, RouteStop
from app.infrastructure.repositories.policy_repository import PolicyRepository

ONE_PRICE, BY_DROP_OFF = "one_price", "by_drop_off"


class FareRepository:
    def __init__(self, session: AsyncSession):
        self.session = session
        self._one_price: bool | None = None
        self._last_stop: dict[str, int | None] = {}
        self._full: dict[tuple[str, dt.date], Decimal | None] = {}

    async def one_price(self) -> bool:
        """Whether a route has one price for every drop-off now."""
        if self._one_price is None:
            rule = await PolicyRepository(self.session).get_str("fare_rule")
            self._one_price = rule != BY_DROP_OFF
        return self._one_price

    async def last_stop(self, route_id: str) -> int | None:
        if route_id not in self._last_stop:
            self._last_stop[route_id] = await self.session.scalar(
                select(func.max(RouteStop.stop_sequence)).where(RouteStop.route_id == route_id))
        return self._last_stop[route_id]

    async def full_route(self, route_id: str, on: dt.date) -> Decimal | None:
        """The route's price: the fare from its first stop to its last."""
        key = (route_id, on)
        if key not in self._full:
            last = await self.last_stop(route_id)
            self._full[key] = None if last is None else await self._pair(route_id, 1, last, on)
        return self._full[key]

    async def in_force(self, route_id: str, on: dt.date) -> dict[tuple[int, int], Decimal]:
        """(boarding stop, alighting stop) -> what a passenger pays, for
        every pair the route has a fare for on `on`."""
        if await self.one_price():
            price = await self.full_route(route_id, on)
            if price is None:
                return {}
            last = await self.last_stop(route_id)
            return {(a, b): price for a in range(1, last) for b in range(a + 1, last + 1)}
        rows = await self.session.execute(
            select(FareMatrix)
            .where(FareMatrix.route_id == route_id, FareMatrix.effective_from <= on)
            .order_by(
                FareMatrix.from_stop_sequence,
                FareMatrix.to_stop_sequence,
                FareMatrix.effective_from.desc(),
            )
        )
        fares: dict[tuple[int, int], Decimal] = {}
        for f in rows.scalars():
            # The first row per pair is the newest one in force.
            fares.setdefault((f.from_stop_sequence, f.to_stop_sequence), f.fare_amount)
        return fares

    async def fare(self, route_id: str, boarding: int, alighting: int, on: dt.date) -> Decimal | None:
        """What a passenger pays for one pair on `on`; None when the route
        has no fare for it, or does not reach that stop."""
        if await self.one_price():
            last = await self.last_stop(route_id)
            if last is None or not 1 <= boarding < alighting <= last:
                return None
            return await self.full_route(route_id, on)
        return await self._pair(route_id, boarding, alighting, on)

    async def _pair(self, route_id: str, boarding: int, alighting: int, on: dt.date) -> Decimal | None:
        """The newest row in force for the pair."""
        row = await self.session.execute(
            select(FareMatrix.fare_amount)
            .where(
                FareMatrix.route_id == route_id,
                FareMatrix.from_stop_sequence == boarding,
                FareMatrix.to_stop_sequence == alighting,
                FareMatrix.effective_from <= on,
            )
            .order_by(FareMatrix.effective_from.desc())
            .limit(1)
        )
        return row.scalar_one_or_none()
