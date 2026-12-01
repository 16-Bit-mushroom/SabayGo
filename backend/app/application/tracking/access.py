"""Who may see where a van is (the group's decision C5, 12 Nov; the
owner's decisions of 1 Dec 2026).

A van's position is a person's position. The operator owns the van and
always drives it, and its plate is on every trip, so the map and the GPS
trail say where one named person is and has been. The Data Privacy Act
(RA 10173) asks for a legitimate purpose and no more than that purpose
needs. The purposes, and so the rule:

- **The Terminal Manager** (and the admin, the development team) sees
  every van, live and afterwards: the trail is what a driving flag or a
  dispute is checked against. Since 1 Dec the Cashier and the Dispatcher
  do not: the office's live map is the Terminal Manager's alone.
- **A passenger** sees the van of a trip they hold a seat on (confirmed,
  checked in or boarded; not cancelled, not a no-show) while it is
  boarding or on the road, and -- since 1 Dec -- **every van on the road**
  on a route, with its seats left (`road.py`): its 15 % was paid at the
  terminal for a full van, so a person waiting by the road may flag it
  down and pay the driver. Its position only: the trail stays with the
  seat holders. A rental is private hire and is not shown.
  Before boarding there is nothing to watch; after arrival the reason to
  watch is gone, so the trail goes with it.
- **Nobody signed out** sees any van.

Before boarding and after the trip ends the answer is "not found" with a
sentence, not "forbidden": the app's map already reads a 404 as "the van
has not reported yet" and keeps its last fix, so a rider whose trip ends
while the map is open sees the van stop, not an error page.

A share link for family that ends at arrival (option D) is not built.
"""

from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.exceptions import NotFoundError, PermissionDeniedError
from app.domain.enums import BookingStatus, Role, TripStatus
from app.infrastructure.models import Booking, Trip, User

# Every van, live and afterwards: the Terminal Manager's alone (1 Dec).
SEES_EVERY_VAN = frozenset(r.value for r in (Role.TERMINAL_MANAGER, Role.ADMIN))
HOLDS_A_SEAT = (
    BookingStatus.CONFIRMED.value,
    BookingStatus.CHECKED_IN.value,
    BookingStatus.BOARDED.value,
)
LIVE = frozenset((TripStatus.BOARDING.value, TripStatus.DEPARTED.value))


async def ensure_can_see_van(session: AsyncSession, user: User, trip_id: str, *,
                             trail: bool = False) -> None:
    """Return quietly when `user` may see this trip's van; raise otherwise.
    `trail`: the GPS trail, which a van on the road does not open to every
    passenger -- its position is enough to flag it down."""
    if user.role in SEES_EVERY_VAN:
        return
    if user.role != Role.PASSENGER.value:
        raise PermissionDeniedError("Only the Terminal Manager sees where the vans are.")
    trip = await session.get(Trip, trip_id)
    if trip is None:
        raise NotFoundError("Trip not found.")
    if not trail and trip.status == TripStatus.DEPARTED.value and trip.route_id is not None:
        return  # on the road: any passenger may see where it is (1 Dec)
    seat = await session.scalar(
        select(Booking.booking_id)
        .where(
            Booking.trip_id == trip_id,
            Booking.passenger_user_id == user.user_id,
            Booking.status.in_(HOLDS_A_SEAT),
        )
        .limit(1)
    )
    if seat is None:
        raise PermissionDeniedError(
            "Only a passenger with a seat on this trip can see where its van is."
        )
    if trip.status == TripStatus.SCHEDULED.value:
        raise NotFoundError("The van shows here once the trip starts boarding.")
    if trip.status not in LIVE:
        raise NotFoundError("This trip has ended, so its van is no longer shown.")
