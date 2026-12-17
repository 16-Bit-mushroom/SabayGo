"""Who acts on a trip and takes its cash.

A Dispatcher acts on their own trip only. On a trip with the camera and no
Dispatcher (049, A2Z's interview of 17 Dec 2026) the Cashier stands in, and
on no other: a Cashier who could mark seats Paid on any trip would be both
the person who takes the cash and the person who records it handed over.
"""

from __future__ import annotations

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.exceptions import NotFoundError, PermissionDeniedError
from app.domain.enums import Role
from app.infrastructure.models import Trip, User


def takes_the_cash(trip: Trip) -> str:
    """Who the passenger pays, as a message names them."""
    return "the Cashier" if trip.camera_only else "the Dispatcher"


async def assert_assigned_to_trip(
    session: AsyncSession, *, trip_id: str, user: User
) -> Trip:
    """A Dispatcher may only act on the trip they are assigned to, and a
    Cashier only on a camera-only trip.

    Without this, any Dispatcher could mark seats Paid or list cash
    passengers on any trip in the system -- which makes the remittance
    record meaningless, since the fares a person is accountable for would
    no longer correspond to the runs they actually worked.

    The Terminal Manager and system admins are exempt: someone has to be
    able to step in when a Dispatcher's phone dies mid-route.
    """
    trip = await session.get(Trip, trip_id)
    if trip is None:
        raise NotFoundError("Trip not found.")

    if user.role in (Role.TERMINAL_MANAGER.value, Role.ADMIN.value):
        return trip

    if user.role == Role.CASHIER.value:
        if trip.camera_only:
            return trip
        raise PermissionDeniedError(
            "The trip's Dispatcher takes its cash. The Cashier does only on a trip "
            "with its camera and no Dispatcher."
        )

    if user.user_id == trip.dispatcher_id:
        return trip

    if trip.camera_only:
        raise PermissionDeniedError(
            "This trip runs with its camera only: the Cashier takes its cash."
        )
    # An unassigned trip is a roster gap, not an open invitation. Say so
    # plainly rather than returning a bare 403 the crew cannot act on.
    if trip.dispatcher_id is None:
        raise PermissionDeniedError(
            "No Dispatcher is assigned to this trip. Ask the office to assign one."
        )

    raise PermissionDeniedError(
        "You are not assigned to this trip. Ask the office if this is wrong."
    )
