"""Geofenced passenger check-in.

The passenger proves physical presence at the boarding terminal within a
time window before departure. Distance is computed server-side from the
raw coordinate -- the app sends a position, never a verdict, because a
client that decides its own geofence result can simply lie.

Both the raw coordinate and the computed distance are stored. The verdict
drives business logic; the distance is what lets you report GPS accuracy
in the Results chapter.

Check-in is a heads-up for dispatch, not a gate (Group D decision, 15 Sep):
the Dispatcher sees who is already at the terminal and can release the
space of someone who is not coming. It never blocks a scan -- the
Dispatcher looking at a passenger is better proof of presence than a phone
reading. Two consequences:

* The time window is measured against the passenger's OWN boarding stop
  (`departure + route_stops.offset_minutes`), not the origin departure.
  Someone boarding at Kidapawan is not at Ecoland when the van leaves.
* A confirmation can be withdrawn while the booking is still `checked_in`.
  The `check_ins` row is kept and stamped `undone_at`, so the trail is
  intact and a second, genuine check-in is simply a new row.
"""

from __future__ import annotations

import logging
import uuid
from dataclasses import dataclass
from datetime import datetime, timedelta
from decimal import Decimal

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.application.notifications.service import NotificationService
from app.application.tracking.geometry import haversine_m
from app.core import timezone as app_tz
from app.core.exceptions import ConflictError, NotFoundError, PolicyViolationError
from app.domain.enums import BookingStatus, Role
from app.infrastructure.models import Booking as BookingRow
from app.infrastructure.models import CheckIn, Notification, PassengerProfile, RouteStop, Trip
from app.infrastructure.repositories.policy_repository import PolicyRepository

log = logging.getLogger(__name__)


@dataclass(frozen=True)
class CheckInCommand:
    booking_id: str
    latitude: float
    longitude: float
    gps_accuracy_m: float | None = None


@dataclass(frozen=True)
class CheckInResult:
    check_in_id: str
    booking_id: str
    status: str
    terminal_name: str
    distance_m: float
    geofence_radius_m: int
    accepted: bool
    reason: str | None


def stop_departure(trip: Trip, stop: RouteStop) -> datetime:
    """When the van is due at this stop: origin departure plus the stop's offset."""
    return app_tz.localize(trip.departure_datetime) + timedelta(
        minutes=stop.offset_minutes
    )


class CheckInUseCase:
    def __init__(self, session: AsyncSession):
        self.session = session
        self.policies = PolicyRepository(session)

    async def execute(
        self, cmd: CheckInCommand, *, passenger_user_id: str
    ) -> CheckInResult:
        booking = await self.session.get(BookingRow, cmd.booking_id)
        if booking is None or booking.passenger_user_id != passenger_user_id:
            raise NotFoundError("Booking not found.")

        if booking.status == BookingStatus.CHECKED_IN.value:
            raise ConflictError("You have already checked in for this trip.")
        if booking.status != BookingStatus.CONFIRMED.value:
            raise ConflictError(
                f"Only confirmed bookings can check in; this one is "
                f"{booking.status}."
            )

        trip = await self.session.get(Trip, booking.trip_id)
        if trip is None:
            raise NotFoundError("Trip not found.")

        stop = await self._boarding_stop(trip.route_id, booking.boarding_stop_sequence)
        terminal = stop.terminal

        distance = haversine_m(
            cmd.latitude, cmd.longitude,
            float(terminal.latitude), float(terminal.longitude),
        )

        radius = terminal.geofence_radius_m or await self.policies.get_int(
            "default_geofence_radius_m"
        )
        within_fence = distance <= radius

        # D.1: the window is anchored on the passenger's own stop. On a
        # three-stop route the van leaves the origin long before it reaches
        # stop 3, and a stop-3 passenger checking in at origin time would be
        # rejected for being "late" while the van is still an hour away.
        window_minutes = await self.policies.get_int("checkin_window_minutes")
        due_at = stop_departure(trip, stop)
        now = app_tz.now()
        opens = due_at - timedelta(minutes=window_minutes)
        within_window = opens <= now <= due_at

        reason: str | None = None
        if not within_fence:
            reason = (
                f"You are {distance:.0f}m from {terminal.terminal_name}; "
                f"check-in requires being within {radius}m."
            )
        elif not within_window:
            reason = (
                f"Check-in at {terminal.terminal_name} opens at "
                f"{opens:%H:%M}, {window_minutes} minutes before the van is due."
                if now < opens
                else (
                    f"Check-in has closed; the van was due at "
                    f"{terminal.terminal_name} at {due_at:%H:%M}."
                )
            )

        # The attempt is recorded either way. A rejected check-in is
        # evidence too -- it tells the Terminal Manager a passenger tried, and it
        # gives you the distance distribution for accuracy analysis.
        check_in_id = str(uuid.uuid4())
        self.session.add(
            CheckIn(
                check_in_id=check_in_id,
                booking_id=booking.booking_id,
                terminal_id=terminal.terminal_id,
                latitude=Decimal(str(round(cmd.latitude, 6))),
                longitude=Decimal(str(round(cmd.longitude, 6))),
                gps_accuracy_m=(
                    Decimal(str(round(cmd.gps_accuracy_m, 2)))
                    if cmd.gps_accuracy_m is not None
                    else None
                ),
                distance_m=Decimal(str(round(distance, 2))),
                geofence_radius_m=radius,
                is_within_geofence=within_fence,
                is_within_window=within_window,
                rejection_reason=reason,
                checked_in_at=now,
            )
        )

        accepted = within_fence and within_window
        if accepted:
            booking.status = BookingStatus.CHECKED_IN.value
            booking.updated_at = now
            # "I'm here to pay" (12 Nov, the owner's decision): the
            # Dispatcher is told who is waiting at the terminal with cash,
            # so they can find the passenger and mark the seat Paid.
            # On a camera-only trip the Cashiers are, for the same reason.
            # Once: pressed again after an undo, the unread notice stands.
            someone = trip.camera_only or trip.dispatcher_id is not None
            already = await self.session.scalar(
                select(Notification.notification_id).where(
                    (Notification.audience == Role.CASHIER.value) if trip.camera_only
                    else (Notification.user_id == trip.dispatcher_id),
                    Notification.related_entity_id == booking.booking_id,
                    Notification.title == "Here to pay",
                    Notification.is_read.is_(False),
                ).limit(1)
            ) if someone else None
            if someone and booking.payment_status != "paid" and already is None:
                who = await self.session.get(PassengerProfile, booking.passenger_user_id)
                name = f"{who.first_name} {who.last_name}" if who else "A passenger"
                await NotificationService(self.session).notify_staff(
                    type="trip_update",
                    title="Here to pay",
                    message=(f"{name} is at {terminal.terminal_name} to pay "
                             f"₱{booking.fare_amount:,.2f} for seat {booking.booking_code}."
                             + (" The trip has no Dispatcher: take the cash and mark the seat "
                                "Paid on Trips." if trip.camera_only else "")),
                    roles=(Role.CASHIER,) if trip.camera_only else (),
                    entity=("booking", booking.booking_id),
                    also=[] if trip.camera_only else [trip.dispatcher_id],
                )

        await self.session.commit()
        log.info(
            "Check-in %s for booking %s: %.0fm / %dm -> %s",
            check_in_id, booking.booking_id, distance, radius,
            "accepted" if accepted else "rejected",
        )

        if not accepted:
            raise PolicyViolationError(reason or "Check-in rejected.")

        return CheckInResult(
            check_in_id=check_in_id,
            booking_id=booking.booking_id,
            status=BookingStatus.CHECKED_IN.value,
            terminal_name=terminal.terminal_name,
            distance_m=round(distance, 2),
            geofence_radius_m=radius,
            accepted=True,
            reason=None,
        )

    async def _boarding_stop(self, route_id: str, stop_sequence: int) -> RouteStop:
        result = await self.session.execute(
            select(RouteStop).where(
                RouteStop.route_id == route_id,
                RouteStop.stop_sequence == stop_sequence,
            )
        )
        stop = result.scalar_one_or_none()  # .terminal is lazy="joined"
        if stop is None:
            raise NotFoundError("Boarding terminal not found for this route.")
        return stop


@dataclass(frozen=True)
class UndoCheckInResult:
    booking_id: str
    status: str
    message: str


class UndoCheckInUseCase:
    """D.2: withdraw an accidental "I'm here to pay".

    Allowed only while the booking is `checked_in` and unpaid. A paid seat
    was paid at the terminal (12 Nov: paying is the check-in), so presence
    is the Dispatcher's record, not the phone's claim to retract.
    """

    def __init__(self, session: AsyncSession):
        self.session = session

    async def execute(
        self, *, booking_id: str, passenger_user_id: str
    ) -> UndoCheckInResult:
        booking = await self.session.get(BookingRow, booking_id)
        if booking is None or booking.passenger_user_id != passenger_user_id:
            raise NotFoundError("Booking not found.")
        if booking.status == BookingStatus.BOARDED.value:
            raise ConflictError("You have already boarded; check-in cannot be undone.")
        if booking.payment_status == "paid":
            raise ConflictError("You paid at the terminal, so you are there: nothing to undo.")
        if booking.status != BookingStatus.CHECKED_IN.value:
            raise ConflictError(
                f"This booking is {booking.status}, not checked in."
            )

        now = app_tz.now()
        # Stamp the accepted row rather than deleting it -- see module docstring.
        result = await self.session.execute(
            select(CheckIn)
            .where(
                CheckIn.booking_id == booking_id,
                CheckIn.is_within_geofence.is_(True),
                CheckIn.is_within_window.is_(True),
                CheckIn.undone_at.is_(None),
            )
            .order_by(CheckIn.checked_in_at.desc())
            .limit(1)
        )
        accepted = result.scalar_one_or_none()
        if accepted is not None:
            accepted.undone_at = now

        booking.status = BookingStatus.CONFIRMED.value
        booking.updated_at = now
        await self.session.commit()
        log.info("Check-in undone for booking %s", booking_id)

        return UndoCheckInResult(
            booking_id=booking_id,
            status=BookingStatus.CONFIRMED.value,
            message="Check-in withdrawn. You can check in again when you arrive.",
        )
