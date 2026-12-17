"""Operations endpoints: check-in, boarding, manifest, trip lifecycle."""

from __future__ import annotations

import datetime as dt
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Depends
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

from app.api.v1.deps import MANAGER, OFFICE, CurrentUser, SessionDep, require_roles
from app.application.edge import chain
from app.application.edge.boarding_audit import BoardingAudit, MissingOnTrip, TripAudit
from app.application.edge.checking import ListCheck
from app.application.edge.missing_share import MissingShares
from app.application.identity.naming import display_name
from app.application.messaging.service import STORAGE_DIR
from app.application.operations.boarding import (
    DepartTripUseCase,
    ManifestUseCase,
)
from app.application.operations.check_in import (
    CheckInCommand,
    CheckInUseCase,
    UndoCheckInUseCase,
)
from app.application.operations.guards import assert_assigned_to_trip
from app.application.operations.non_passenger import NonPassengerMoves
from app.application.operations.trip_lifecycle import TripLifecycle
from app.application.operations.van_board import door_camera
from app.core import timezone as app_tz
from app.core.exceptions import NotFoundError
from app.domain.enums import DepartureSource, Role, TripStatus
from app.infrastructure.models import PassengerEvent, Trip, User

router = APIRouter(tags=["operations"])

CREW = require_roles(Role.DISPATCHER, Role.TERMINAL_MANAGER)
# The Cashier too, on a camera-only trip and no other: the guard checks
# which (operations/guards.py, 049).
STANDS_IN = require_roles(Role.DISPATCHER, Role.TERMINAL_MANAGER, Role.CASHIER)


# ----------------------------------------------------------------- check-in
class CheckInRequest(BaseModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    gps_accuracy_m: float | None = None


class CheckInResponse(BaseModel):
    check_in_id: str
    booking_id: str
    status: str
    terminal_name: str
    distance_m: float
    geofence_radius_m: int
    message: str


@router.post("/bookings/{booking_id}/check-in", response_model=CheckInResponse)
async def check_in(
    booking_id: str,
    payload: CheckInRequest,
    session: SessionDep,
    user: CurrentUser,
) -> CheckInResponse:
    """Confirm physical presence at the boarding terminal.

    The app sends a coordinate; the server decides. A client that computed
    its own geofence verdict could simply report success from anywhere.
    """
    result = await CheckInUseCase(session).execute(
        CheckInCommand(
            booking_id=booking_id,
            latitude=payload.latitude,
            longitude=payload.longitude,
            gps_accuracy_m=payload.gps_accuracy_m,
        ),
        passenger_user_id=user.user_id,
    )
    return CheckInResponse(
        check_in_id=result.check_in_id,
        booking_id=result.booking_id,
        status=result.status,
        terminal_name=result.terminal_name,
        distance_m=result.distance_m,
        geofence_radius_m=result.geofence_radius_m,
        message=f"Checked in at {result.terminal_name} ({result.distance_m:.0f}m).",
    )


class UndoCheckInResponse(BaseModel):
    booking_id: str
    status: str
    message: str


@router.delete("/bookings/{booking_id}/check-in", response_model=UndoCheckInResponse)
async def undo_check_in(
    booking_id: str,
    session: SessionDep,
    user: CurrentUser,
) -> UndoCheckInResponse:
    """Withdraw a check-in (D.2). Only while the booking is still `checked_in`."""
    result = await UndoCheckInUseCase(session).execute(
        booking_id=booking_id, passenger_user_id=user.user_id
    )
    return UndoCheckInResponse(
        booking_id=result.booking_id, status=result.status, message=result.message
    )


# ----------------------------------------------------------------- manifest
class ManifestPassenger(BaseModel):
    booking_id: str
    booking_code: str
    boarding_stop: int
    alighting_stop: int
    booking_type: str
    status: str
    # Only a paid seat is on the passenger list (brief 2.1).
    payment_status: str
    paid_at: dt.datetime | None
    fare_amount: Decimal
    name: str | None


class ManifestResponse(BaseModel):
    trip_id: str
    trip_label: str | None
    departure_datetime: dt.datetime
    status: str
    seat_capacity: int
    total_bookings: int
    boarded: int
    checked_in: int
    awaiting: int
    unpaid: int
    passengers: list[ManifestPassenger]


@router.get(
    "/trips/{trip_id}/manifest",
    response_model=ManifestResponse,
    dependencies=[Depends(CREW)],
)
async def manifest(trip_id: str, session: SessionDep) -> ManifestResponse:
    return ManifestResponse(**await ManifestUseCase(session).for_trip(trip_id))


# ----------------------------------------------------------- lifecycle
# Brief 4.2 and the permission table (section 3), rev 603: the office
# assigns and starts; the Dispatcher taps Depart (the office may too) and
# Arrived; only the Terminal Manager overrides the payment block, reviews
# an automatic start, changes a started trip's van or voids a trip. The
# rules are in application/operations/trip_lifecycle.py.
class TripStateOut(BaseModel):
    trip_id: str
    status: str
    van_id: str | None
    dispatcher_id: str | None
    # The camera stands in for a Dispatcher; the Cashier takes the cash.
    camera_only: bool
    plate_number: str | None
    start_mode: str | None
    start_review_status: str
    audit_status: str
    unaudited_reason: str | None
    departure_source: str | None
    payment_status: str
    list_locked_at: dt.datetime | None
    crew_aboard: bool
    payment_override_note: str | None
    change_note: str | None
    # Shown to whoever started the trip; a start is never refused for these.
    warnings: list[str] = []


def _state(trip: Trip, warnings: list[str] | None = None) -> TripStateOut:
    return TripStateOut(
        trip_id=trip.trip_id,
        status=trip.status,
        van_id=trip.van_id,
        dispatcher_id=trip.dispatcher_id,
        camera_only=bool(trip.camera_only),
        plate_number=trip.van_plate_number or (trip.van.plate_number if trip.van else None),
        start_mode=trip.start_mode,
        start_review_status=trip.start_review_status,
        audit_status=trip.audit_status,
        unaudited_reason=trip.unaudited_reason,
        departure_source=trip.departure_source,
        payment_status=trip.payment_status,
        list_locked_at=trip.list_locked_at,
        crew_aboard=bool(trip.crew_aboard),
        payment_override_note=trip.payment_override_note,
        change_note=trip.change_note,
        warnings=warnings or [],
    )


class AssignmentIn(BaseModel):
    """The whole assignment, not a change to it: what is left out is
    cleared. `camera_only` in place of a Dispatcher when none is free."""
    van_id: str | None = None
    dispatcher_id: str | None = None
    camera_only: bool = False


@router.put("/trips/{trip_id}/assignment", response_model=TripStateOut)
async def assign(
    trip_id: str, payload: AssignmentIn, session: SessionDep,
    user: Annotated[User, Depends(OFFICE)],
) -> TripStateOut:
    """Assign the van and the Dispatcher at the van's turn. The Cashier's
    assignment always works and alerts the Terminal Manager."""
    trip = await TripLifecycle(session).assign(
        trip_id, van_id=payload.van_id, dispatcher_id=payload.dispatcher_id,
        camera_only=payload.camera_only, by=user,
    )
    return _state(trip)


class StartIn(BaseModel):
    # Confirm the assigned van (omit), or start with another validated van.
    van_id: str | None = None


@router.post("/trips/{trip_id}/start", response_model=TripStateOut)
async def start(
    trip_id: str, session: SessionDep, user: Annotated[User, Depends(OFFICE)],
    payload: StartIn | None = None,
) -> TripStateOut:
    outcome = await TripLifecycle(session).start(
        trip_id, by=user, van_id=payload.van_id if payload else None
    )
    return _state(outcome.trip, outcome.warnings)


DEPARTS = require_roles(Role.DISPATCHER, Role.TERMINAL_MANAGER, Role.CASHIER, Role.ADMIN)


@router.post("/trips/{trip_id}/depart")
async def depart(
    trip_id: str, session: SessionDep, user: Annotated[User, Depends(DEPARTS)],
) -> dict:
    """The Dispatcher taps Depart (or the Cashier or the Terminal Manager).
    Anyone confirmed but unscanned becomes a no-show; the list locks."""
    if user.role == Role.DISPATCHER.value:
        await assert_assigned_to_trip(session, trip_id=trip_id, user=user)
        source = DepartureSource.DISPATCHER
    else:
        source = DepartureSource.STAFF
    return await DepartTripUseCase(session).execute(trip_id=trip_id, source=source)


class OverrideIn(BaseModel):
    note: str = Field(min_length=3, max_length=255)


@router.post("/trips/{trip_id}/payment-override", response_model=TripStateOut)
async def override_payment(
    trip_id: str, payload: OverrideIn, session: SessionDep,
    user: Annotated[User, Depends(MANAGER)],
) -> TripStateOut:
    """Lift this trip's payment block (its assignment and its Start) with
    a written reason. The Terminal Manager only; the share stays owed."""
    return _state(await TripLifecycle(session).override_payment(trip_id, by=user, note=payload.note))


class CrewIn(BaseModel):
    aboard: bool


DISPATCHER = require_roles(Role.DISPATCHER)


@router.put("/trips/{trip_id}/crew", response_model=TripStateOut)
async def set_crew(
    trip_id: str, payload: CrewIn, session: SessionDep,
    user: Annotated[User, Depends(DISPATCHER)],
) -> TripStateOut:
    """The assigned Dispatcher adds themselves as crew: not a boarding,
    not counted toward the 14."""
    return _state(await TripLifecycle(session).set_crew(trip_id, by=user, aboard=payload.aboard))


# ------------------------------------------------- aboard against listed
class UnlistedOut(BaseModel):
    event_id: str
    event_at: dt.datetime
    resolution_status: str
    resolution_note: str | None
    has_snapshot: bool


class DoorCheckOut(BaseModel):
    """The Dispatcher's before-departure screen (brief 2.4, 6.1).

    `aboard` is null when nothing was counted: no door event yet and no
    live camera to have seen nobody board (16 Nov). A zero there is only
    ever a live camera's zero while the van is still at the terminal,
    never the absence of a phone shown as a number, nor a phone that came
    on after departure (20 Nov); `camera` says which ('live',
    'lens_blocked', 'silent', 'no_phone'), as on the office's van board."""
    aboard: int | None
    camera: str
    listed: int
    explained: int
    excess: int
    crew_aboard: bool
    unlisted: list[UnlistedOut]


@router.get("/trips/{trip_id}/door-check", response_model=DoorCheckOut)
async def door_check(
    trip_id: str, session: SessionDep, user: Annotated[User, Depends(STANDS_IN)],
) -> DoorCheckOut:
    """The camera's count aboard against the passenger list. More aboard
    than listed: list each person with a destination, or type a reason,
    before Depart. Fewer: no-shows, nothing to do."""
    trip = await assert_assigned_to_trip(session, trip_id=trip_id, user=user)
    check = await ListCheck(session).recheck(trip)
    camera, _ = await door_camera(session, trip.van_id)
    await session.commit()
    # A live camera's zero is a count only while the van is still at the
    # terminal. Once it has left, the camera can no longer see who boarded
    # there, so a phone that came on later shows its state, not a 0 (20 Nov).
    at_terminal = trip.status in (TripStatus.SCHEDULED.value, TripStatus.BOARDING.value)
    return DoorCheckOut(
        aboard=check.aboard if check.seen or (camera == "live" and at_terminal) else None,
        camera=camera, listed=check.listed, explained=check.explained,
        excess=check.excess, crew_aboard=check.crew_aboard,
        unlisted=[UnlistedOut(
            event_id=e.event_id, event_at=e.event_at, resolution_status=e.resolution_status,
            resolution_note=e.resolution_note, has_snapshot=e.snapshot_url is not None,
        ) for e in check.unlisted],
    )


class ChainOut(BaseModel):
    trip_id: str
    events: int
    verified: bool
    broken_at: int | None
    unchained: int


@router.get("/trips/{trip_id}/chain", response_model=ChainOut, dependencies=[Depends(OFFICE)])
async def verify_chain(trip_id: str, session: SessionDep) -> ChainOut:
    """Recompute the trip's door-event hash chain (brief 6.2). A changed,
    removed or reordered event shows as the first link that does not
    hold; a still deleted under retention does not break it (T39)."""
    if await session.get(Trip, trip_id) is None:
        raise NotFoundError("Trip not found.")
    check = await chain.verify(session, trip_id)
    return ChainOut(trip_id=trip_id, events=check.events, verified=check.verified,
                    broken_at=check.broken_at, unchained=check.unchained)


@router.get("/boarding-audit", response_model=list[TripAudit], dependencies=[Depends(MANAGER)])
async def boarding_audit(session: SessionDep, date: dt.date | None = None) -> list[TripAudit]:
    """The day's trips with door events to review (brief 9, Boarding
    Audit): unlisted boardings before departure with the Dispatcher's fix
    or reason, capacity alerts with their general place, departures with
    more aboard than listed, and each trip's hash chain. The Terminal
    Manager only, as the stills are."""
    return await BoardingAudit(session).day(date or app_tz.now().date())


class MissingShareIn(BaseModel):
    """Bill the van for the trip's missing 15 %, or clear it with a reason."""
    bill: bool
    reason: str | None = Field(default=None, max_length=255)


@router.post("/trips/{trip_id}/missing-share", response_model=MissingOnTrip)
async def decide_missing_share(
    trip_id: str, payload: MissingShareIn, session: SessionDep,
    user: Annotated[User, Depends(MANAGER)],
) -> MissingOnTrip:
    """The Terminal Manager's decision on the people the camera saw who are
    not on the list (17 Dec 2026, `edge/missing_share.py`): once per trip,
    after it has arrived. Billed, it joins the van's terminal fees and
    blocks its next assignment until paid."""
    missing = await MissingShares(session).decide(
        trip_id, by=user, bill=payload.bill, reason=payload.reason)
    return await BoardingAudit(session).missing_on(
        await session.get(Trip, trip_id), missing, {user.user_id: display_name(user)})


class ExplainIn(BaseModel):
    note: str = Field(min_length=3, max_length=255)


@router.post("/door-events/{event_id}/explain", response_model=UnlistedOut)
async def explain_unlisted(
    event_id: str, payload: ExplainIn, session: SessionDep,
    user: Annotated[User, Depends(STANDS_IN)],
) -> UnlistedOut:
    """A reason for a boarding that is not on the list, kept with who and
    when. To list the person instead, log the walk-in with `for_event_id`."""
    e = await ListCheck(session).explain(event_id, by=user, note=payload.note.strip())
    return UnlistedOut(
        event_id=e.event_id, event_at=e.event_at, resolution_status=e.resolution_status,
        resolution_note=e.resolution_note, has_snapshot=e.snapshot_url is not None,
    )


@router.get("/door-events/{event_id}/snapshot",
            dependencies=[Depends(require_roles(Role.TERMINAL_MANAGER))])
async def door_event_snapshot(event_id: str, session: SessionDep) -> FileResponse:
    """The blurred still of a door event. The Terminal Manager only (brief
    4.5, T38): no other role is ever given a still or its address."""
    event = await session.get(PassengerEvent, event_id)
    if event is None:
        raise NotFoundError("Door event not found.")
    path = STORAGE_DIR / (event.snapshot_url or "")
    if event.snapshot_url is None or not path.is_file():
        raise NotFoundError(
            "The still is no longer kept: its retention period is over."
            if event.snapshot_deleted_at else "No still was received for this event."
        )
    return FileResponse(path)


class MoveIn(BaseModel):
    reason: str
    note: str | None = Field(default=None, max_length=255)


class MoveOut(BaseModel):
    move_id: str
    van_id: str
    trip_id: str | None
    reason: str
    reason_note: str | None
    started_at: dt.datetime
    ended_at: dt.datetime | None


@router.post("/non-passenger-moves", response_model=MoveOut, status_code=201)
async def start_move(
    payload: MoveIn, session: SessionDep, user: Annotated[User, Depends(DISPATCHER)],
) -> MoveOut:
    """'Not a passenger trip': pressed before the van leaves. Nothing is
    started or owed, and the GPS fallback holds off, until it ends."""
    move = await NonPassengerMoves(session).start(by=user, reason=payload.reason, note=payload.note)
    return MoveOut.model_validate(move, from_attributes=True)


@router.get("/non-passenger-moves/open", response_model=MoveOut | None)
async def open_move(
    session: SessionDep, user: Annotated[User, Depends(DISPATCHER)],
) -> MoveOut | None:
    """The open 'Not a passenger trip' of the van this Dispatcher has the
    phone of, or null."""
    move = await NonPassengerMoves(session).mine(user)
    return None if move is None else MoveOut.model_validate(move, from_attributes=True)


@router.post("/non-passenger-moves/{move_id}/end", response_model=MoveOut)
async def end_move(
    move_id: str, session: SessionDep, user: Annotated[User, Depends(DISPATCHER)],
) -> MoveOut:
    move = await NonPassengerMoves(session).end(move_id, by=user)
    return MoveOut.model_validate(move, from_attributes=True)


@router.post("/trips/{trip_id}/arrive", response_model=TripStateOut,
             dependencies=[Depends(STANDS_IN)])
async def arrive(trip_id: str, session: SessionDep, user: CurrentUser) -> TripStateOut:
    """The Dispatcher taps Arrived: the trip is completed. The Cashier does
    on a camera-only trip."""
    await assert_assigned_to_trip(session, trip_id=trip_id, user=user)
    return _state(await TripLifecycle(session).arrive(trip_id))


class StartReviewIn(BaseModel):
    # Confirm the van (omit), or change it -- then the note says why.
    van_id: str | None = None
    note: str | None = Field(default=None, max_length=200)


@router.post("/trips/{trip_id}/start-review", response_model=TripStateOut)
async def review_start(
    trip_id: str, session: SessionDep, user: Annotated[User, Depends(MANAGER)],
    payload: StartReviewIn | None = None,
) -> TripStateOut:
    payload = payload or StartReviewIn()
    trip = await TripLifecycle(session).review_start(
        trip_id, by=user, van_id=payload.van_id, note=payload.note
    )
    return _state(trip)


class ChangeVanIn(BaseModel):
    van_id: str
    reason: str = Field(min_length=3, max_length=200)


@router.post("/trips/{trip_id}/change-van", response_model=TripStateOut)
async def change_van(
    trip_id: str, payload: ChangeVanIn, session: SessionDep,
    user: Annotated[User, Depends(MANAGER)],
) -> TripStateOut:
    trip = await TripLifecycle(session).change_van(
        trip_id, by=user, van_id=payload.van_id, reason=payload.reason
    )
    return _state(trip)


class VoidIn(BaseModel):
    reason: str = Field(min_length=3, max_length=200)


@router.post("/trips/{trip_id}/void", response_model=TripStateOut)
async def void(
    trip_id: str, payload: VoidIn, session: SessionDep,
    user: Annotated[User, Depends(MANAGER)],
) -> TripStateOut:
    return _state(await TripLifecycle(session).void(trip_id, by=user, reason=payload.reason))
