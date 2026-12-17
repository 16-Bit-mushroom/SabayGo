"""The waiting limit: a van waits for passengers 2 hours 30 minutes at most
(A2Z's interview, 17 Dec 2026; migration 048).

Vans take turns, and others are in line behind the one loading, so a van
leaves when its time is up even without 14 passengers. The trip's own time
is the end of the wait, so a seat reserved days ahead keeps its meaning:

    loading opens   `max_wait_minutes` (150) before the trip time
    may leave       from `start_opens_minutes` (30) before it, as ever; or
                    at any time while loading once every seat is PAID. A
                    seat reserved but unpaid keeps the van waiting, so
                    nobody who reserved is left behind early
    must leave      at the trip time

At the trip time a van still at the terminal is alerted once, 'Must leave
now', to its Dispatcher, the Cashier and the Terminal Manager. The system
never marks a van departed by the clock: only a person or the van's GPS
says it has left. A trip with no van has nothing to send off, and a rental
leaves when its customer does, so neither is alerted.
"""

from __future__ import annotations

import logging
from datetime import datetime, timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.application.finance.statement import PAID_SEAT
from app.application.notifications.service import NotificationService, trip_label
from app.core import timezone as app_tz
from app.domain.enums import Role, TripStatus
from app.infrastructure.models import Booking, Notification, Trip
from app.infrastructure.repositories.policy_repository import PolicyRepository

log = logging.getLogger(__name__)

AT_THE_TERMINAL = (TripStatus.SCHEDULED.value, TripStatus.BOARDING.value)
ALERT = "must_leave"
# A server back from a weekend does not call out Friday's trips.
STILL_WORTH_SAYING = timedelta(hours=12)


async def paid_seats(session: AsyncSession, trip_ids: list[str]) -> dict[str, int]:
    """Trip -> seats on its passenger list."""
    if not trip_ids:
        return {}
    return dict((await session.execute(
        select(Booking.trip_id, func.count()).where(Booking.trip_id.in_(trip_ids), *PAID_SEAT)
        .group_by(Booking.trip_id)
    )).all())


class WaitingLimit:
    def __init__(self, session: AsyncSession):
        self.session = session
        self.policies = PolicyRepository(session)
        self._minutes: tuple[int, int] | None = None

    async def _settings(self) -> tuple[int, int]:
        if self._minutes is None:
            self._minutes = (await self.policies.get_int("max_wait_minutes"),
                             await self.policies.get_int("start_opens_minutes"))
        return self._minutes

    async def loading_opens(self, trip: Trip) -> datetime | None:
        """None for a rental: it waits for its customer, not in line."""
        if trip.route_id is None:
            return None
        wait, _ = await self._settings()
        return trip.departure_datetime - timedelta(minutes=wait)

    async def start_opens(self, trip: Trip, *, paid: int) -> datetime:
        """When Start opens: earlier once every seat is paid."""
        _, window = await self._settings()
        usual = trip.departure_datetime - timedelta(minutes=window)
        loading = await self.loading_opens(trip)
        if loading is not None and paid >= trip.seat_capacity:
            return min(usual, loading)
        return usual

    # ------------------------------------------------------- the alert
    async def alert_overdue(self) -> int:
        """Alert each van still at the terminal at its trip time, once. Does
        not commit; returns the trips alerted."""
        now = app_tz.now().replace(tzinfo=None)
        trips = list((await self.session.execute(
            select(Trip).where(
                Trip.status.in_(AT_THE_TERMINAL), Trip.van_id.is_not(None),
                Trip.route_id.is_not(None),
                Trip.departure_datetime <= now,
                Trip.departure_datetime > now - STILL_WORTH_SAYING,
            )
        )).scalars())
        if not trips:
            return 0
        told = set((await self.session.scalars(
            select(Notification.related_entity_id).where(
                Notification.type == ALERT,
                Notification.related_entity_id.in_([t.trip_id for t in trips]))
        )).all())
        paid = await paid_seats(self.session, [t.trip_id for t in trips])
        overdue = [t for t in trips if t.trip_id not in told]
        for trip in overdue:
            seats = paid.get(trip.trip_id, 0)
            await NotificationService(self.session).notify_trip(
                trip=trip, type=ALERT, title="Must leave now",
                message=(f"{trip_label(trip)}: the waiting time is up, with {seats} of "
                         f"{trip.seat_capacity} seats paid. The van leaves now, full or not: "
                         "the next one is in line."),
                roles=(Role.TERMINAL_MANAGER, Role.CASHIER), dispatcher=True,
            )
        return len(overdue)


async def alert_vans_past_their_time(session_factory) -> None:
    """A `PeriodicJob` tick (`main.py`)."""
    async with session_factory() as session:
        alerted = await WaitingLimit(session).alert_overdue()
        if alerted:
            await session.commit()
            log.info("Waiting limit: %d van(s) told to leave.", alerted)
