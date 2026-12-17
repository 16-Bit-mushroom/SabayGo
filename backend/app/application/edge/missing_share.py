"""The 15 % that is missing: people the door camera saw who are not on the
paid list (A2Z's interview, 17 Dec 2026; migration 047).

A2Z's 15 % is counted on the passengers (`finance/statement.py`), so a
passenger nobody listed is 15 % nobody handed over. The camera is there
so that the office can check a trip for itself, and a driver may not
collect fares at all. For a route trip that has left:

    missing people = more aboard than listed at the departure
                   + picked up on the road after it
    missing 15 %   = missing people x the route's price x the rate

**At the departure**: the door count (boardings less alightings, less the
Dispatcher as crew) less the paid seats and less the boardings the
Dispatcher gave a reason for -- the excess that blocks Depart
(`checking.py`). Fewer aboard than listed is a no-show, never a credit.

**On the road**: each boarding after the departure, except
  - someone coming back: an alighting within 300 m and 30 minutes before
    it, each used once, so a rest stop accuses nobody. The passengers whose
    listed drop-off is that stop got off there for good, so a new passenger
    taking one's place is counted;
  - a home-pickup passenger, who has a paid seat and boards at the pin.
With no position for an event, the doubt goes to the driver: it counts as
the same place.

**The camera sets no fee.** It can miscount, so the amount is shown and
billed only when the Terminal Manager decides, once per trip after it has
arrived: `bill` adds it to the van's terminal fees, `clear` charges nothing
and needs a reason. The decision keeps the count, the fare and the rate it
was made on, and later uploads do not change it.

What the camera could not see is said, never counted as zero: `watched` is
'all' when the phone covered the trip, 'part' when it was out for some of
it (Unaudited, but with door events), and 'none' when it saw nothing. A
trip on a 'full_van' statement has no missing 15 %: a full van was paid for.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.application.finance.statement import FARES, PAID_SEAT, Statements, share_of
from app.application.tracking.geometry import haversine_m
from app.application.tracking.nahgm import TrackingService
from app.core import timezone as app_tz
from app.core.exceptions import ConflictError, NotFoundError
from app.domain.enums import BookingStatus, TripAuditStatus, TripStatus
from app.infrastructure.models import (
    AssistedPickup,
    Booking,
    MissingShare,
    PassengerEvent,
    Remittance,
    Trip,
    User,
)

SAME_PLACE_M = 300.0
BACK_WITHIN = timedelta(minutes=30)
LEFT = (TripStatus.DEPARTED.value, TripStatus.COMPLETED.value)
BILLED, CLEARED = "billed", "cleared"

Place = tuple[float, float] | None


@dataclass
class Missing:
    """What the camera says is missing on one trip that has left."""
    watched: str                    # 'all' | 'part' | 'none'
    at_departure: int | None        # None: the camera saw nothing
    on_the_road: int | None
    explained: int                  # given a reason by the Dispatcher, not counted
    fare: Decimal | None            # the route's price; None when it has none
    rate_pct: Decimal
    decision: MissingShare | None = None

    @property
    def people(self) -> int | None:
        if self.at_departure is None:
            return None
        return self.at_departure + self.on_the_road

    @property
    def amount(self) -> Decimal | None:
        if self.people is None or self.fare is None:
            return None
        return share_of(self.fare * self.people, self.rate_pct)


@dataclass
class _Route:
    """Where people may get on or off for a reason the list knows."""
    stops: dict[int, tuple[float, float]] = field(default_factory=dict)
    dropping: dict[int, int] = field(default_factory=dict)      # stop -> paid seats to it
    pins: list[tuple[float, float]] = field(default_factory=list)
    picked_up: int = 0              # home pickups the Dispatcher marked aboard


def picked_up_on_the_road(
    events: list[tuple[PassengerEvent, Place]], route: _Route,
) -> list[PassengerEvent]:
    """The boardings after the departure nobody on the list accounts for.
    `events` are the door events after it, in time order, with their place."""
    dropping, pins = dict(route.dropping), list(route.pins)
    waiting: list[tuple[datetime, Place]] = []      # got off, and may come back
    counted: list[PassengerEvent] = []
    met = 0
    for event, place in events:
        if event.event_type != "board":
            stop = next((s for s, n in dropping.items()
                         if n > 0 and place is not None and s in route.stops
                         and _near(place, route.stops[s])), None)
            if stop is not None:
                dropping[stop] -= 1
            else:
                waiting.append((event.event_at, place))
            continue
        back = next((i for i, (at, where) in enumerate(waiting)
                     if event.event_at - at <= BACK_WITHIN and _near(place, where)), None)
        if back is not None:
            waiting.pop(back)
            continue
        pin = next((i for i, p in enumerate(pins) if _near(place, p)), None)
        if pin is not None:
            pins.pop(pin)
            met += 1
            continue
        counted.append(event)
    # A home pickup the Dispatcher marked aboard, away from its pin.
    late = max(0, route.picked_up - met)
    return counted[:len(counted) - late] if late else counted


def _near(a: Place, b: Place) -> bool:
    return a is None or b is None or haversine_m(*a, *b) <= SAME_PLACE_M


class MissingShares:
    def __init__(self, session: AsyncSession):
        self.session = session
        self.money = Statements(session)
        self.tracking = TrackingService(session)

    # --------------------------------------------------------- the count
    async def of(self, trip: Trip) -> Missing | None:
        """The trip's missing 15 %. None when there is none to speak of: a
        trip still at the terminal, a rental, one with no van, or one whose
        statement was paid on a full van."""
        if trip.route_id is None or trip.status not in LEFT or trip.departed_at is None:
            return None
        statement = await self._statement(trip)
        if statement is None or statement.fee_basis != FARES:
            return None
        decision = (await self.session.execute(
            select(MissingShare).where(MissingShare.trip_id == trip.trip_id)
        )).scalar_one_or_none()
        fare = await self.money.full_route_fare(trip.route_id, trip.service_date)
        events = await self._events(trip)
        audited = trip.audit_status == TripAuditStatus.AUDITED.value
        if not events and not audited:
            return Missing("none", None, None, 0, fare, statement.rate_pct, decision)
        departed = _naive(trip.departed_at)
        before = [e for e in events if e.event_at < departed]
        aboard = max(0, sum(1 if e.event_type == "board" else -1 for e in before)
                     - (1 if trip.crew_aboard else 0))
        explained = sum(1 for e in before
                        if e.event_type == "board" and e.resolution_status == "explained")
        return Missing(
            watched="all" if audited else "part",
            at_departure=max(0, aboard - await self._listed(trip) - explained),
            on_the_road=len(await self.road_pickups(trip, events)),
            explained=explained, fare=fare, rate_pct=statement.rate_pct, decision=decision,
        )

    async def road_pickups(
        self, trip: Trip, events: list[PassengerEvent] | None = None,
    ) -> list[PassengerEvent]:
        """The boardings after the departure that are not on the list."""
        if trip.route_id is None or trip.departed_at is None:
            return []
        events = await self._events(trip) if events is None else events
        departed = _naive(trip.departed_at)
        after = [e for e in events if e.event_at >= departed]
        if not any(e.event_type == "board" for e in after):
            return []
        return picked_up_on_the_road(
            [(e, await self._place(trip, e)) for e in after], await self._route(trip))

    async def one_person(self, trip: Trip) -> Decimal | None:
        """The 15 % of one unlisted passenger, for the road alert; None where
        a trip has no missing 15 % or its route no price."""
        statement = await self._statement(trip)
        if statement is None or statement.fee_basis != FARES or trip.route_id is None:
            return None
        fare = await self.money.full_route_fare(trip.route_id, trip.service_date)
        return None if fare is None else share_of(fare, statement.rate_pct)

    # ------------------------------------------------------ the decision
    async def decide(self, trip_id: str, *, by: User, bill: bool, reason: str | None) -> Missing:
        """The Terminal Manager bills the van for the missing 15 %, or
        clears it with a reason. Once per trip, after it has arrived."""
        trip = (await self.session.execute(
            select(Trip).where(Trip.trip_id == trip_id).with_for_update()
            .execution_options(populate_existing=True)
        )).scalar_one_or_none()
        if trip is None:
            raise NotFoundError("Trip not found.")
        if trip.status != TripStatus.COMPLETED.value:
            raise ConflictError("Decide once the trip has arrived: the camera may still count.")
        missing = await self.of(trip)
        if missing is not None and missing.decision is not None:
            raise ConflictError("This trip was already decided.")
        if missing is None or not missing.people:
            raise ConflictError("The camera shows nobody missing from this trip's list.")
        if missing.amount is None:
            raise ConflictError("This route has no price, so there is no amount to decide on.")
        reason = (reason or "").strip()[:255] or None
        if not bill and reason is None:
            raise ConflictError("Write the reason for clearing it.")
        statement = await self.money.statement_for(trip.van_id, trip.service_date)
        decision = MissingShare(
            missing_share_id=str(uuid.uuid4()), trip_id=trip.trip_id,
            remittance_id=statement.remittance_id, decision=BILLED if bill else CLEARED,
            passenger_count=missing.people, fare_per_passenger=missing.fare,
            rate_pct=missing.rate_pct, amount=missing.amount, reason=reason,
            decided_by=by.user_id, decided_at=app_tz.now().replace(tzinfo=None),
        )
        self.session.add(decision)
        await self.session.flush()
        await self.money.recompute(statement)
        await self.session.commit()
        missing.decision = decision
        return missing

    # ----------------------------------------------------------- reading
    async def _statement(self, trip: Trip) -> Remittance | None:
        if trip.van_id is None:
            return None
        return (await self.session.execute(
            select(Remittance).where(Remittance.van_id == trip.van_id,
                                     Remittance.service_date == trip.service_date)
        )).scalar_one_or_none()

    async def _events(self, trip: Trip) -> list[PassengerEvent]:
        return list((await self.session.execute(
            select(PassengerEvent).where(PassengerEvent.trip_id == trip.trip_id)
            .order_by(PassengerEvent.event_at)
        )).scalars())

    async def _place(self, trip: Trip, event: PassengerEvent) -> Place:
        """The event's own fix, else the van's reading around that time."""
        if event.latitude is not None and event.longitude is not None:
            return float(event.latitude), float(event.longitude)
        tag = await self.tracking.geotag(trip, event.event_at)
        return None if tag is None else (tag.latitude, tag.longitude)

    async def _listed(self, trip: Trip) -> int:
        """Paid seats that boarded at the terminal: a home-pickup seat boards
        later, at its pin."""
        return await self.session.scalar(
            select(func.count()).select_from(Booking).where(
                Booking.trip_id == trip.trip_id, *PAID_SEAT,
                Booking.is_home_pickup_seat.is_(False)))

    async def _route(self, trip: Trip) -> _Route:
        dropping = dict((await self.session.execute(
            select(Booking.alighting_stop_sequence, func.count())
            .where(Booking.trip_id == trip.trip_id, *PAID_SEAT)
            .group_by(Booking.alighting_stop_sequence)
        )).all())
        pickups = (await self.session.execute(
            select(AssistedPickup, Booking.status)
            .join(Booking, Booking.booking_id == AssistedPickup.booking_id)
            .where(AssistedPickup.trip_id == trip.trip_id, *PAID_SEAT,
                   AssistedPickup.status.in_(("activated", "arrived", "boarded")))
        )).all()
        return _Route(
            stops={rs.stop_sequence: (float(t.latitude), float(t.longitude))
                   for rs, t in await self.tracking._route_stops(trip.route_id)},
            dropping=dropping,
            pins=[(float(p.pickup_latitude), float(p.pickup_longitude)) for p, _ in pickups],
            picked_up=sum(status == BookingStatus.BOARDED.value for _, status in pickups),
        )


def _naive(at: datetime) -> datetime:
    return at.astimezone(app_tz.APP_TZ).replace(tzinfo=None) if at.tzinfo else at
