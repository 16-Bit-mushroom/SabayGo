"""Cooperative configuration: routes, fares, policies, schedules.

This is what makes the system portable. A different cooperative sets up
its own terminals, routes, fare matrix and policy values through these
endpoints -- no code change, no migration, no redeploy.
"""

from __future__ import annotations

import datetime as dt
import uuid
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel, Field
from sqlalchemy import and_, case, func, or_, select

from app.api.v1.deps import MANAGER, OFFICE, CurrentUser, SessionDep
from app.application.finance.statement import Statements
from app.application.operations.waiting import WaitingLimit, paid_seats
from app.application.scheduling.generate_trips import (
    CreateSpecialTripUseCase,
    GenerateDailyTripsUseCase,
)
from app.application.tracking.geometry import haversine_m
from app.core.db import commit_or_conflict
from app.core.exceptions import ConflictError, InvalidInputError, NotFoundError
from app.core.timezone import APP_TZ
from app.infrastructure.models import (
    Booking,
    CheckIn,
    CooperativePolicy,
    DeviceCheckout,
    EdgeDevice,
    FareMatrix,
    Operator,
    PassengerEvent,
    Remittance,
    RemittanceLine,
    Route,
    RouteStop,
    RouteStretch,
    ScheduleTemplate,
    StaffProfile,
    Terminal,
    Trip,
    User,
)
from app.infrastructure.repositories.policy_repository import PolicyRepository

router = APIRouter(prefix="/config", tags=["configuration"])


# ===================================================================
# Policies
# ===================================================================
class PolicyOut(BaseModel):
    policy_key: str
    policy_value: str
    data_type: str
    description: str
    # In force since; who set it (NULL for values set before 021).
    effective_from: dt.datetime
    updated_by: str | None
    updated_by_name: str | None = None
    updated_at: dt.datetime


class PolicyIn(BaseModel):
    policy_value: str


def _policy_out(p: CooperativePolicy, names: dict[str, str] | None = None) -> PolicyOut:
    return PolicyOut(**{c: getattr(p, c) for c in PolicyOut.model_fields if hasattr(p, c)},
                     updated_by_name=(names or {}).get(p.updated_by))


async def _policies_out(session, rows: list[CooperativePolicy]) -> list[PolicyOut]:
    ids = {p.updated_by for p in rows} - {None}
    names = {s.user_id: f"{s.first_name} {s.last_name}" for s in (await session.execute(
        select(StaffProfile).where(StaffProfile.user_id.in_(ids))
    )).scalars()} if ids else {}
    return [_policy_out(p, names) for p in rows]


@router.get("/policies", response_model=list[PolicyOut],
            dependencies=[Depends(OFFICE)])
async def list_policies(session: SessionDep) -> list[PolicyOut]:
    """Every configurable cooperative policy, at the value in force now.

    These are rows precisely so a cooperative can revise them without a
    deployment -- advance-booking cap, geofence radius,
    hold TTL, variance threshold, start window, remittance rate.
    """
    return await _policies_out(session, await PolicyRepository(session).current_rows())


@router.get("/policies/{policy_key}/history", response_model=list[PolicyOut],
            dependencies=[Depends(OFFICE)])
async def policy_history(policy_key: str, session: SessionDep) -> list[PolicyOut]:
    """Every value the key has held, newest first, with who set it."""
    return await _policies_out(session, await PolicyRepository(session).history(policy_key))


@router.put("/policies/{policy_key}", response_model=PolicyOut,
            dependencies=[Depends(MANAGER)])
async def update_policy(
    policy_key: str, payload: PolicyIn, session: SessionDep, user: CurrentUser
) -> PolicyOut:
    """Put a new value in force from now; the old one stays on record."""
    try:
        policy = await PolicyRepository(session).set(
            policy_key, payload.policy_value, user.user_id
        )
    except ValueError as exc:
        raise ConflictError(
            f"'{payload.policy_value.strip()}' is not valid for {policy_key}: {exc}."
        ) from None
    await session.commit()

    # Existing trips are unaffected: seat capacity, advance cap and
    # advance-booking cap are snapshotted onto each trip at generation time.
    return (await _policies_out(session, [policy]))[0]


# ===================================================================
# Terminals and routes
# ===================================================================
class TerminalIn(BaseModel):
    terminal_name: str = Field(min_length=2, max_length=255)
    city: str = Field(min_length=2, max_length=100)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    location_address: str | None = None
    geofence_radius_m: int | None = Field(default=None, ge=25, le=2000)
    is_staffed: bool = True


class TerminalEditIn(TerminalIn):
    is_active: bool = True


class TerminalOut(BaseModel):
    terminal_id: str
    terminal_name: str
    city: str
    location_address: str | None
    latitude: float
    longitude: float
    # NULL: the `default_geofence_radius_m` setting applies.
    geofence_radius_m: int | None
    is_staffed: bool
    is_active: bool
    # Codes of the active routes that stop here.
    routes: list[str]


def _terminal_taken(payload: TerminalIn) -> str:
    return f"A terminal named {payload.terminal_name.strip()} in {payload.city.strip()} already exists."


def _place(t: Terminal, payload: TerminalIn) -> None:
    t.terminal_name = payload.terminal_name.strip()
    t.city = payload.city.strip()
    t.location_address = (payload.location_address or "").strip() or None
    t.latitude = Decimal(str(round(payload.latitude, 6)))
    t.longitude = Decimal(str(round(payload.longitude, 6)))
    t.geofence_radius_m = payload.geofence_radius_m
    t.is_staffed = payload.is_staffed


async def _active_routes_at(session, terminal_ids: list[str] | None = None) -> dict[str, list[str]]:
    """terminal_id -> codes of the active routes that stop there."""
    query = (select(RouteStop.terminal_id, Route.route_code)
             .join(Route, Route.route_id == RouteStop.route_id)
             .where(Route.is_active.is_(True)).order_by(Route.route_code))
    if terminal_ids is not None:
        query = query.where(RouteStop.terminal_id.in_(terminal_ids))
    out: dict[str, list[str]] = {}
    for terminal_id, code in (await session.execute(query)).all():
        out.setdefault(terminal_id, []).append(code)
    return out


def _terminal_out(t: Terminal, routes: list[str]) -> TerminalOut:
    return TerminalOut(
        terminal_id=t.terminal_id, terminal_name=t.terminal_name, city=t.city,
        location_address=t.location_address, latitude=float(t.latitude),
        longitude=float(t.longitude), geofence_radius_m=t.geofence_radius_m,
        is_staffed=t.is_staffed, is_active=t.is_active, routes=routes,
    )


@router.get("/terminals", response_model=list[TerminalOut], dependencies=[Depends(OFFICE)])
async def list_config_terminals(session: SessionDep) -> list[TerminalOut]:
    """Every terminal, closed ones too. The passengers' picker is
    `GET /trips/terminals` (open terminals on active routes only)."""
    routes = await _active_routes_at(session)
    rows = (await session.execute(
        select(Terminal).order_by(Terminal.city, Terminal.terminal_name))).scalars()
    return [_terminal_out(t, routes.get(t.terminal_id, [])) for t in rows]


@router.post("/terminals", status_code=201, dependencies=[Depends(MANAGER)])
async def create_terminal(payload: TerminalIn, session: SessionDep) -> dict:
    terminal = Terminal(terminal_id=str(uuid.uuid4()), is_active=True,
                        created_at=dt.datetime.now(APP_TZ))
    _place(terminal, payload)
    session.add(terminal)
    await commit_or_conflict(session, _terminal_taken(payload))
    return {"terminal_id": terminal.terminal_id, "terminal_name": terminal.terminal_name}


@router.put("/terminals/{terminal_id}", response_model=TerminalOut,
            dependencies=[Depends(MANAGER)])
async def edit_terminal(
    terminal_id: str, payload: TerminalEditIn, session: SessionDep,
) -> TerminalOut:
    """Correct a terminal, or close it.

    A terminal closes only while no active route stops there: a route's
    stops are fixed once it exists, so the route is deactivated first.
    Moving a terminal re-measures the stretches of every route through it,
    keeping their speed limits, because a stretch is measured terminal to
    terminal and a stale length would time a slow stretch wrongly.
    """
    terminal = await session.get(Terminal, terminal_id)
    if terminal is None:
        raise NotFoundError("Terminal not found.")
    routes = (await _active_routes_at(session, [terminal_id])).get(terminal_id, [])
    if not payload.is_active and routes:
        raise ConflictError(
            f"Active routes stop here ({', '.join(routes)}). Deactivate them before closing "
            "the terminal.")
    before = (terminal.latitude, terminal.longitude)
    _place(terminal, payload)
    terminal.is_active = payload.is_active
    if (terminal.latitude, terminal.longitude) != before:
        await session.flush()
        through = (await session.execute(
            select(RouteStop.route_id).where(RouteStop.terminal_id == terminal_id))).scalars()
        for route_id in through:
            stretches = (await session.execute(
                select(RouteStretch).where(RouteStretch.route_id == route_id)
                .order_by(RouteStretch.stretch_no))).scalars().all()
            if stretches:
                await _measure_stretches(session, route_id, await _stop_points(session, route_id),
                                         [s.speed_limit_kmh for s in stretches],
                                         stretches[0].stop_zone_radius_m)
    await commit_or_conflict(session, _terminal_taken(payload))
    return _terminal_out(terminal, routes)


@router.delete("/terminals/{terminal_id}", dependencies=[Depends(MANAGER)])
async def delete_terminal(terminal_id: str, session: SessionDep) -> dict:
    """Remove a terminal added by mistake.

    Only a terminal nothing uses: no route stops there, active or not (a
    route's stops are fixed, and its fares and trips are read through
    them), no staff are assigned to it, and no passenger's "I'm here to
    pay" or statement line names it. Anything else is history, so the
    terminal is closed instead (`PUT`, `is_active` off), as a departure
    that made trips is switched off rather than deleted. A passenger's
    saved destination there is cleared (ON DELETE SET NULL).
    """
    terminal = await session.get(Terminal, terminal_id)
    if terminal is None:
        raise NotFoundError("Terminal not found.")
    name = terminal.terminal_name
    routes = (await session.execute(
        select(Route.route_code).join(RouteStop, RouteStop.route_id == Route.route_id)
        .where(RouteStop.terminal_id == terminal_id)
        .distinct().order_by(Route.route_code))).scalars().all()
    if routes:
        raise ConflictError(
            f"{name} is a stop on {', '.join(routes)}. A route's stops cannot change, "
            "so close the terminal instead.")
    staff = (await session.execute(
        select(StaffProfile.first_name, StaffProfile.last_name)
        .where(StaffProfile.assigned_terminal_id == terminal_id)
        .order_by(StaffProfile.last_name, StaffProfile.first_name))).all()
    if staff:
        names = ", ".join(f"{first} {last}" for first, last in staff)
        raise ConflictError(
            f"{names} {'is' if len(staff) == 1 else 'are'} assigned to {name}. "
            "Assign them to another terminal in Staff first, or close the terminal.")
    records = (await session.scalar(
        select(func.count()).select_from(CheckIn).where(CheckIn.terminal_id == terminal_id))
        or 0) + (await session.scalar(
            select(func.count()).select_from(RemittanceLine).where(or_(
                RemittanceLine.origin_terminal_id == terminal_id,
                RemittanceLine.dest_terminal_id == terminal_id))) or 0)
    if records:
        raise ConflictError(
            f"{name} already appears in passenger or money records. Close it instead, "
            "so those records keep it.")
    await session.delete(terminal)
    await commit_or_conflict(session, f"{name} is still in use. Close it instead.")
    return {"terminal_id": terminal_id, "deleted": True}


class RouteStopIn(BaseModel):
    terminal_id: str
    stop_sequence: int = Field(ge=1)
    offset_minutes: int = Field(default=0, ge=0)


class RouteIn(BaseModel):
    route_code: str = Field(min_length=2, max_length=32)
    route_name: str = Field(min_length=2, max_length=255)
    ltfrb_case_no: str | None = Field(default=None, max_length=64)
    stops: list[RouteStopIn] = Field(min_length=2)


class RouteEditIn(BaseModel):
    route_name: str = Field(min_length=2, max_length=255)
    ltfrb_case_no: str | None = Field(default=None, max_length=64)
    is_active: bool


class RouteStopOut(BaseModel):
    stop_sequence: int
    terminal_id: str
    terminal_name: str
    offset_minutes: int


class RouteOut(BaseModel):
    route_id: str
    route_code: str
    route_name: str
    ltfrb_case_no: str | None
    is_active: bool
    stop_count: int
    stops: list[RouteStopOut]


def _route_out(r: Route) -> RouteOut:
    return RouteOut(
        route_id=r.route_id, route_code=r.route_code, route_name=r.route_name,
        ltfrb_case_no=r.ltfrb_case_no, is_active=r.is_active, stop_count=len(r.stops),
        stops=[RouteStopOut(stop_sequence=s.stop_sequence, terminal_id=s.terminal_id,
                            terminal_name=s.terminal.terminal_name,
                            offset_minutes=s.offset_minutes) for s in r.stops],
    )


@router.get("/routes", response_model=list[RouteOut],
            dependencies=[Depends(OFFICE)])
async def list_routes(session: SessionDep) -> list[RouteOut]:
    """Routes with their stops in order, for the pickers and the Routes
    and Fares page.

    `stops` is eager-loaded with each stop's terminal (see the Route
    model), so this is two queries, not N+1.
    """
    result = await session.execute(select(Route).order_by(Route.route_name))
    return [_route_out(r) for r in result.scalars()]


@router.post("/routes", status_code=201, dependencies=[Depends(MANAGER)])
async def create_route(payload: RouteIn, session: SessionDep) -> dict:
    """Create a route with its ordered stop sequence.

    The sequence must be contiguous and start at 1 -- leg k is defined as
    spanning stop k to k+1, so a gap would silently create a leg nobody can
    book across. Stop 1 is the departure (offset 0) and no later stop is
    reached before the one ahead of it. The stops are fixed once the route
    exists: bookings and fares are numbered by them.
    """
    stops = sorted(payload.stops, key=lambda s: s.stop_sequence)
    sequences = [s.stop_sequence for s in stops]
    if sequences != list(range(1, len(sequences) + 1)):
        raise ConflictError(
            "Stop sequences must be contiguous and start at 1 "
            f"(received {sequences})."
        )
    if len({s.terminal_id for s in payload.stops}) != len(payload.stops):
        raise ConflictError("A terminal cannot appear twice on one route.")
    offsets = [s.offset_minutes for s in stops]
    if offsets[0] != 0 or offsets != sorted(offsets):
        raise InvalidInputError(
            "Stop 1 is the departure (0 minutes), and each later stop is reached no "
            "earlier than the one before it.")
    for stop in stops:
        terminal = await session.get(Terminal, stop.terminal_id)
        if terminal is None:
            raise NotFoundError(f"Terminal {stop.terminal_id} not found.")
        if not terminal.is_active:
            raise ConflictError(f"{terminal.terminal_name} is closed. Reopen it first.")

    code = payload.route_code.upper().strip()
    existing = await session.execute(select(Route).where(Route.route_code == code))
    if existing.scalar_one_or_none() is not None:
        raise ConflictError(f"Route code {code} is already in use.")

    route_id = str(uuid.uuid4())
    session.add(
        Route(
            route_id=route_id,
            route_code=code,
            route_name=payload.route_name.strip(),
            ltfrb_case_no=(payload.ltfrb_case_no or "").strip() or None,
            is_active=True,
            created_at=dt.datetime.now(APP_TZ),
        )
    )
    await session.flush()

    for stop in stops:
        session.add(
            RouteStop(
                route_stop_id=str(uuid.uuid4()),
                route_id=route_id,
                terminal_id=stop.terminal_id,
                stop_sequence=stop.stop_sequence,
                offset_minutes=stop.offset_minutes,
            )
        )

    await commit_or_conflict(session, f"Route code {code} is already in use.")
    return {
        "route_id": route_id,
        "route_code": code,
        "stops": len(payload.stops),
        "legs": len(payload.stops) - 1,
        # Every passenger boards at stop 1 (rev 603): one fare per drop-off.
        "fares_required": len(payload.stops) - 1,
    }


@router.put("/routes/{route_id}", response_model=RouteOut, dependencies=[Depends(MANAGER)])
async def edit_route(route_id: str, payload: RouteEditIn, session: SessionDep) -> RouteOut:
    """Rename a route, record its LTFRB case, or take it out of service.

    An inactive route is not offered to passengers and the timetable
    generates no trips on it; trips already generated keep their bookings
    (void them on the Trips page if they will not run). It returns to
    service only while every terminal it stops at is open.
    """
    route = await session.get(Route, route_id)
    if route is None:
        raise NotFoundError("Route not found.")
    if payload.is_active and not route.is_active:
        closed = [s.terminal.terminal_name for s in route.stops if not s.terminal.is_active]
        if closed:
            raise ConflictError(f"{', '.join(closed)} is closed. Reopen it first.")
    route.route_name = payload.route_name.strip()
    route.ltfrb_case_no = (payload.ltfrb_case_no or "").strip() or None
    route.is_active = payload.is_active
    await session.commit()
    return _route_out(route)


# ===================================================================
# Fares
# ===================================================================
class FareIn(BaseModel):
    from_stop_sequence: int = Field(ge=1)
    to_stop_sequence: int = Field(ge=2)
    fare_amount: Decimal = Field(ge=0, max_digits=10, decimal_places=2)
    effective_from: dt.date | None = None


class FareBulkIn(BaseModel):
    route_id: str
    fares: list[FareIn] = Field(min_length=1)


@router.post("/fares", status_code=201, dependencies=[Depends(MANAGER)])
async def set_fares(payload: FareBulkIn, session: SessionDep) -> dict:
    """Set the pairwise fare matrix for a route.

    Fares mirror the LTFRB-approved matrix per terminal pair -- this is a
    regulatory structure, not a pricing choice, which is why it is a table
    of pairs rather than a rate formula.

    `effective_from` versions the matrix (`FareRepository`): raising fares
    adds rows dated when they take effect, today or later, so trips keep
    the fare of their own day. Saving a pair again for the same date
    corrects that row; a fare already sold is on its booking and keeps it.
    """
    if await session.get(Route, payload.route_id) is None:
        raise NotFoundError("Route not found.")

    stops = await session.execute(
        select(RouteStop)
        .where(RouteStop.route_id == payload.route_id)
        .order_by(RouteStop.stop_sequence)
    )
    max_seq = max((s.stop_sequence for s in stops.scalars()), default=0)

    today = dt.datetime.now(APP_TZ).date()
    wanted: dict[tuple[int, int, dt.date], Decimal] = {}
    for fare in payload.fares:
        if fare.to_stop_sequence <= fare.from_stop_sequence:
            raise ConflictError(
                f"Fare {fare.from_stop_sequence}->{fare.to_stop_sequence}: "
                "the alighting stop must come after the boarding stop."
            )
        if fare.to_stop_sequence > max_seq:
            raise ConflictError(
                f"Stop {fare.to_stop_sequence} is beyond this route "
                f"(it has {max_seq} stops)."
            )
        on = fare.effective_from or today
        if on < today:
            raise InvalidInputError("A fare takes effect today or later, never on a past day.")
        key = (fare.from_stop_sequence, fare.to_stop_sequence, on)
        if key in wanted:
            raise InvalidInputError(
                f"Fare {key[0]}->{key[1]} is given twice for {on:%d %b %Y}.")
        wanted[key] = fare.fare_amount

    existing = {
        (f.from_stop_sequence, f.to_stop_sequence, f.effective_from): f
        for f in (await session.execute(
            select(FareMatrix).where(FareMatrix.route_id == payload.route_id,
                                     FareMatrix.effective_from >= today)
        )).scalars()
    }
    for (a, b, on), amount in wanted.items():
        row = existing.get((a, b, on)) or FareMatrix(
            fare_id=str(uuid.uuid4()), route_id=payload.route_id,
            from_stop_sequence=a, to_stop_sequence=b, effective_from=on)
        row.fare_amount = amount
        session.add(row)

    await commit_or_conflict(session, "These fares were changed at the same moment. Load them again.")
    return {"route_id": payload.route_id, "fares_saved": len(wanted)}


@router.get("/routes/{route_id}/fares", dependencies=[Depends(OFFICE)])
async def list_fares(route_id: str, session: SessionDep) -> list[dict]:
    """Every fare row of the route, newest first per pair. `status` says
    what each row is today: `in_force`, `scheduled` (dated ahead) or
    `replaced` (an older row of a pair)."""
    result = await session.execute(
        select(FareMatrix)
        .where(FareMatrix.route_id == route_id)
        .order_by(
            FareMatrix.from_stop_sequence,
            FareMatrix.to_stop_sequence,
            FareMatrix.effective_from.desc(),
        )
    )
    today = dt.datetime.now(APP_TZ).date()
    seen: set[tuple[int, int]] = set()
    out = []
    for f in result.scalars():
        pair = (f.from_stop_sequence, f.to_stop_sequence)
        if f.effective_from > today:
            status = "scheduled"
        elif pair in seen:
            status = "replaced"
        else:
            status = "in_force"
            seen.add(pair)
        out.append({
            "fare_id": f.fare_id,
            "from_stop_sequence": f.from_stop_sequence,
            "to_stop_sequence": f.to_stop_sequence,
            "fare_amount": f.fare_amount,
            "effective_from": f.effective_from,
            "status": status,
        })
    return out


class StretchesIn(BaseModel):
    """A2Z's speed limit for each stretch in route order, and one stop-zone
    radius for the route's stops (brief 6.3; 100 m in the sample)."""
    speed_limits_kmh: list[int] = Field(min_length=1)
    stop_zone_radius_m: int = Field(default=100, ge=1, le=2000)


class StretchOut(BaseModel):
    stretch_no: int
    from_stop: str
    to_stop: str
    from_distance_m: Decimal
    length_m: Decimal
    speed_limit_kmh: int
    stop_zone_radius_m: int
    expected_time_s: int


async def _stretches(session, route_id: str) -> list[StretchOut]:
    names = dict((await session.execute(
        select(RouteStop.stop_sequence, Terminal.terminal_name)
        .join(Terminal, Terminal.terminal_id == RouteStop.terminal_id)
        .where(RouteStop.route_id == route_id)
    )).all())
    rows = (await session.execute(
        select(RouteStretch).where(RouteStretch.route_id == route_id)
        .order_by(RouteStretch.stretch_no)
    )).scalars()
    return [StretchOut(
        stretch_no=s.stretch_no, from_stop=names[s.stretch_no], to_stop=names[s.stretch_no + 1],
        from_distance_m=s.from_distance_m, length_m=s.length_m,
        speed_limit_kmh=s.speed_limit_kmh, stop_zone_radius_m=s.stop_zone_radius_m,
        expected_time_s=s.expected_time_s,
    ) for s in rows]


@router.get("/routes/{route_id}/stretches", response_model=list[StretchOut],
            dependencies=[Depends(OFFICE)])
async def list_stretches(route_id: str, session: SessionDep) -> list[StretchOut]:
    """The route's stretches as NAHGM measures them. Empty until the
    Terminal Manager sets the speed limits: no overspeed or slow-stretch
    flag is raised on a route without them."""
    return await _stretches(session, route_id)


@router.put("/routes/{route_id}/stretches", response_model=list[StretchOut],
            dependencies=[Depends(MANAGER)])
async def set_stretches(
    route_id: str, payload: StretchesIn, session: SessionDep,
) -> list[StretchOut]:
    """Set the speed limits. Lengths are measured stop to stop along the
    straight route line, as NAHGM snaps to it; each expected time is
    (length - the stop zone at each end) / `expected_speed_kmh` in force
    now, and stays with the stretch until it is saved again."""
    stops = await _stop_points(session, route_id)
    if len(stops) < 2:
        raise NotFoundError("Route not found, or it has fewer than two stops.")
    if len(payload.speed_limits_kmh) != len(stops) - 1:
        raise InvalidInputError(
            f"The route has {len(stops) - 1} stretches: give one speed limit for each.")
    if any(not 1 <= limit <= 200 for limit in payload.speed_limits_kmh):
        raise InvalidInputError("A speed limit is between 1 and 200 km/h.")
    await _measure_stretches(session, route_id, stops, payload.speed_limits_kmh,
                             payload.stop_zone_radius_m)
    await session.commit()
    return await _stretches(session, route_id)


async def _stop_points(session, route_id: str) -> list:
    """(stop_sequence, latitude, longitude) of each stop, in order."""
    return (await session.execute(
        select(RouteStop.stop_sequence, Terminal.latitude, Terminal.longitude)
        .join(Terminal, Terminal.terminal_id == RouteStop.terminal_id)
        .where(RouteStop.route_id == route_id).order_by(RouteStop.stop_sequence)
    )).all()


async def _measure_stretches(session, route_id: str, stops: list, limits: list[int],
                             radius: int) -> None:
    """Measure each stretch stop to stop along the straight route line and
    save it with its speed limit and the stop-zone radius. The expected
    time uses `expected_speed_kmh` in force now."""
    speed = await PolicyRepository(session).get_int("expected_speed_kmh")
    existing = {s.stretch_no: s for s in (await session.execute(
        select(RouteStretch).where(RouteStretch.route_id == route_id)
    )).scalars()}
    travelled = 0.0
    for (seq, alat, alon), (_, blat, blon), limit in zip(stops, stops[1:], limits):
        length = haversine_m(float(alat), float(alon), float(blat), float(blon))
        row = existing.get(seq) or RouteStretch(stretch_id=str(uuid.uuid4()), route_id=route_id,
                                                stretch_no=seq)
        row.from_distance_m = Decimal(f"{travelled:.2f}")
        row.length_m = Decimal(f"{length:.2f}")
        row.speed_limit_kmh = limit
        row.stop_zone_radius_m = radius
        row.expected_time_s = max(0, round((length - 2 * radius) / (speed / 3.6)))
        session.add(row)
        travelled += length


# ===================================================================
# Schedule templates
# ===================================================================
class TemplateIn(BaseModel):
    route_id: str
    departure_time: dt.time
    # Monday-first 7-char mask: '1111100' = weekdays only.
    days_of_week: str = Field(default="1111111", pattern="^[01]{7}$")
    # No van or Dispatcher: the timetable has no usual crew (brief 4.2).
    trip_label: str | None = None
    valid_from: dt.date | None = None
    valid_until: dt.date | None = None


@router.get("/schedule-templates", dependencies=[Depends(OFFICE)])
async def list_templates(session: SessionDep) -> list[dict]:
    result = await session.execute(
        select(ScheduleTemplate).order_by(ScheduleTemplate.departure_time)
    )
    return [
        {
            "template_id": t.template_id,
            "route_id": t.route_id,
            "departure_time": str(t.departure_time),
            "days_of_week": t.days_of_week,
            "trip_label": t.trip_label,
            "is_active": t.is_active,
            "valid_from": t.valid_from,
            "valid_until": t.valid_until,
        }
        for t in result.scalars()
    ]


@router.post("/schedule-templates", status_code=201,
             dependencies=[Depends(MANAGER)])
async def create_template(payload: TemplateIn, session: SessionDep) -> dict:
    route = await session.get(Route, payload.route_id)
    if route is None:
        raise NotFoundError("Route not found.")
    if not route.is_active:
        raise ConflictError(f"{route.route_name} is out of service.")

    template_id = str(uuid.uuid4())
    session.add(
        ScheduleTemplate(
            template_id=template_id,
            route_id=payload.route_id,
            departure_time=payload.departure_time,
            days_of_week=payload.days_of_week,
            trip_label=payload.trip_label,
            is_active=True,
            valid_from=payload.valid_from or dt.date.today(),
            valid_until=payload.valid_until,
            created_at=dt.datetime.now(APP_TZ),
        )
    )
    await session.commit()
    return {"template_id": template_id, "days_of_week": payload.days_of_week}


@router.patch("/schedule-templates/{template_id}/active",
              dependencies=[Depends(MANAGER)])
async def toggle_template(
    template_id: str, is_active: bool, session: SessionDep
) -> dict:
    template = await session.get(ScheduleTemplate, template_id)
    if template is None:
        raise NotFoundError("Template not found.")
    template.is_active = is_active
    await session.commit()
    return {"template_id": template_id, "is_active": is_active}


class TemplateEditIn(BaseModel):
    """A trip schedule changed in place (12 Nov: the schedules' edit). Only
    the fields sent change. Trips already posted from it keep their own
    route and time: a passenger's booking is never moved by an edit."""
    route_id: str | None = None
    departure_time: dt.time | None = None
    days_of_week: str | None = Field(default=None, pattern="^[01]{7}$")
    trip_label: str | None = None


@router.patch("/schedule-templates/{template_id}", dependencies=[Depends(MANAGER)])
async def edit_template(template_id: str, payload: TemplateEditIn, session: SessionDep) -> dict:
    template = await session.get(ScheduleTemplate, template_id)
    if template is None:
        raise NotFoundError("Trip schedule not found.")
    if payload.route_id is not None and payload.route_id != template.route_id:
        route = await session.get(Route, payload.route_id)
        if route is None:
            raise NotFoundError("Route not found.")
        if not route.is_active:
            raise ConflictError(f"{route.route_name} is out of service.")
        template.route_id = payload.route_id
    if payload.departure_time is not None:
        template.departure_time = payload.departure_time
    if payload.days_of_week is not None:
        if payload.days_of_week == "0000000":
            raise ConflictError("Choose at least one day, or pause the schedule instead.")
        template.days_of_week = payload.days_of_week
    if "trip_label" in payload.model_fields_set:
        template.trip_label = (payload.trip_label or "").strip() or None
    # uq_template_slot: one schedule per route and time. Said in words
    # rather than left to the database as a 500.
    with session.no_autoflush:  # ask before the change reaches the table
        clash = (
            await session.execute(
                select(ScheduleTemplate.template_id).where(
                    ScheduleTemplate.route_id == template.route_id,
                    ScheduleTemplate.departure_time == template.departure_time,
                    ScheduleTemplate.valid_from == template.valid_from,
                    ScheduleTemplate.template_id != template_id,
                )
            )
        ).first()
    if clash is not None:
        at = f"{template.departure_time:%H:%M}"  # read before the rollback expires it
        await session.rollback()
        raise ConflictError(f"Another trip schedule already leaves at {at} on this route.")
    await session.commit()
    return {"template_id": template_id}


@router.delete("/schedule-templates/{template_id}", dependencies=[Depends(MANAGER)])
async def delete_template(template_id: str, session: SessionDep) -> dict:
    """Removes the trip schedule. Trips already posted from it stay as they
    are -- bookable, with their bookings -- and only lose the link to it
    (ON DELETE SET NULL); no new trips are posted from it."""
    template = await session.get(ScheduleTemplate, template_id)
    if template is None:
        raise NotFoundError("Trip schedule not found.")
    await session.delete(template)
    await session.commit()
    return {"template_id": template_id, "deleted": True}


# ===================================================================
# Trip generation
# ===================================================================
@router.post("/trips/generate", dependencies=[Depends(MANAGER)])
async def generate_trips(
    session: SessionDep,
    service_date: dt.date | None = None,
    days_ahead: int = Query(default=1, ge=1, le=30),
) -> list[dict]:
    """Materialise trips from active schedule templates.

    Safe to run repeatedly -- UNIQUE (template_id, service_date) makes
    re-runs idempotent, so a cron job that fires twice, or is retried after
    a partial failure, cannot duplicate a day's departures.
    """
    reports = await GenerateDailyTripsUseCase(session).execute(
        service_date=service_date, days_ahead=days_ahead
    )
    return [
        {
            "service_date": r.service_date,
            "templates_considered": r.templates_considered,
            "trips_created": r.trips_created,
            "trips_skipped": r.trips_skipped,
            "seat_legs_created": r.seat_legs_created,
            "warnings": r.warnings,
        }
        for r in reports
    ]


class SpecialTripIn(BaseModel):
    route_id: str
    departure_datetime: dt.datetime
    van_id: str | None = None
    dispatcher_id: str | None = None
    camera_only: bool = False
    trip_label: str | None = None
    advance_booking_seat_cap: int | None = Field(default=None, ge=0, le=14)


@router.post("/trips/special", status_code=201)
async def create_special_trip(
    payload: SpecialTripIn, session: SessionDep,
    user: Annotated[User, Depends(MANAGER)],
) -> dict:
    """Create an ad-hoc departure outside the regular schedule."""
    return await CreateSpecialTripUseCase(session).execute(
        route_id=payload.route_id,
        departure_datetime=payload.departure_datetime,
        van_id=payload.van_id,
        dispatcher_id=payload.dispatcher_id,
        camera_only=payload.camera_only,
        trip_label=payload.trip_label,
        advance_booking_seat_cap=payload.advance_booking_seat_cap,
        by=user,
    )


# ------------------------------------------------------------- trip board
class TripBoardOut(BaseModel):
    trip_id: str
    trip_label: str | None
    route_name: str
    departure_datetime: dt.datetime
    status: str
    departed_at: dt.datetime | None
    van_id: str | None
    dispatcher_id: str | None
    plate_number: str | None
    # The van's owner, who drives it. On a trip the operator is only ever
    # a name beside the plate, never a user (brief 9). From the copy made
    # at the start once the trip has started.
    operator_name: str | None
    dispatcher_name: str | None
    # The camera stands in for a Dispatcher, and the Cashier takes the cash.
    camera_only: bool
    # The lifecycle (brief 4): who assigned and started it, and how.
    assigned_by_name: str | None
    start_opens_at: dt.datetime
    # The waiting limit (17 Dec): loading opens 2 h 30 before the trip time,
    # when the van must leave. None on a rental. `paid`: seats on the list;
    # once they are all paid the van may leave early, and start_opens_at
    # says so.
    loading_opens_at: dt.datetime | None
    paid: int
    start_mode: str | None
    started_by_name: str | None
    started_at: dt.datetime | None
    start_review_status: str
    audit_status: str
    unaudited_reason: str | None
    departure_source: str | None
    payment_status: str
    # The Terminal Manager's override, kept after the fees are paid (30 Nov).
    override_by_name: str | None = None
    override_at: dt.datetime | None = None
    override_note: str | None = None
    # On a 'full_van' statement, the trip's fixed 15 %: rate x seat
    # capacity x full-route fare (1 Dec 2026). None otherwise.
    full_van_share: Decimal | None = None
    change_note: str | None
    seat_capacity: int
    booked: int
    checked_in: int
    boarded: int
    no_show: int
    # The camera's door count aboard (boardings less alightings, less the
    # Dispatcher as crew); None when the phone has counted nothing.
    door_aboard: int | None = None
    # The phone out with the van (brief 9, Trip Monitoring); None when no
    # phone is checked out with it.
    phone_last_report_at: dt.datetime | None = None
    phone_battery_pct: int | None = None
    phone_silent: bool | None = None


@router.get("/trips", response_model=list[TripBoardOut], dependencies=[Depends(OFFICE)])
async def trip_board(session: SessionDep, date: dt.date | None = None) -> list[TripBoardOut]:
    """Every trip on one service date with its live status and crew -- the
    office's view of what the Dispatcher sees on each van. Per-trip detail
    is the Dispatcher's own manifest, GET /trips/{id}/manifest.

    A separate endpoint, not a column on the revenue view, because status
    is operational and the view is a reconciliation: adding it there would
    put a moving value into a figure the office signs off."""
    day = date or dt.datetime.now(APP_TZ).date()
    trips = (
        await session.execute(
            select(Trip).where(Trip.service_date == day).order_by(Trip.departure_datetime)
        )
    ).scalars().all()
    if not trips:
        return []

    ids = [t.trip_id for t in trips]
    counts = {
        row.trip_id: row
        for row in (
            await session.execute(
                select(
                    Booking.trip_id,
                    # A paid no-show's seat still counts (brief rev 721): it was
                    # sold and paid, so it stays among the spaces booked after
                    # departure. Before 10 Nov a trip that left showed its paid
                    # app passengers as gone ("6 of 14 booked" for 8 sold).
                    func.sum(case((Booking.status.in_(("confirmed", "checked_in", "boarded")), 1),
                                  (and_(Booking.status == "no_show", Booking.payment_status == "paid"), 1),
                                  else_=0)).label("booked"),
                    func.sum(case((Booking.status == "checked_in", 1), else_=0)).label("checked_in"),
                    func.sum(case((Booking.status == "boarded", 1), else_=0)).label("boarded"),
                    func.sum(case((Booking.status == "no_show", 1), else_=0)).label("no_show"),
                )
                .where(Booking.trip_id.in_(ids))
                .group_by(Booking.trip_id)
            )
        ).all()
    }
    people = {t.dispatcher_id for t in trips} | {t.assigned_by for t in trips} \
        | {t.started_by for t in trips} | {t.payment_override_by for t in trips}
    dispatcher_ids = people - {None}
    names = {
        p.user_id: f"{p.first_name} {p.last_name}"
        for p in (
            await session.execute(select(StaffProfile).where(StaffProfile.user_id.in_(dispatcher_ids)))
        ).scalars()
    } if dispatcher_ids else {}
    operator_ids = {t.van.operator_id for t in trips if t.van and t.van.operator_id}
    operators = {
        o.operator_id: o.full_name
        for o in (
            await session.execute(select(Operator).where(Operator.operator_id.in_(operator_ids)))
        ).scalars()
    } if operator_ids else {}

    waiting = WaitingLimit(session)
    paid = await paid_seats(session, ids)
    doors = dict((await session.execute(
        select(PassengerEvent.trip_id,
               func.sum(case((PassengerEvent.event_type == "board", 1), else_=-1)))
        .where(PassengerEvent.trip_id.in_(ids)).group_by(PassengerEvent.trip_id)
    )).all())
    phones = {van_id: device for van_id, device in (await session.execute(
        select(DeviceCheckout.van_id, EdgeDevice)
        .join(EdgeDevice, EdgeDevice.device_id == DeviceCheckout.device_id)
        .where(DeviceCheckout.returned_at.is_(None),
               DeviceCheckout.van_id.in_({t.van_id for t in trips} - {None}))
    )).all()}
    gap = dt.timedelta(seconds=await PolicyRepository(session).get_int("heartbeat_gap_seconds"))
    now = dt.datetime.now(APP_TZ).replace(tzinfo=None)
    money = Statements(session)
    statements = {(r.van_id, r.service_date): r for r in (await session.execute(
        select(Remittance).where(Remittance.van_id.in_({t.van_id for t in trips} - {None}),
                                 Remittance.service_date.in_({t.service_date for t in trips}))
    )).scalars()} if trips else {}
    out = []
    for t in trips:
        held = statements.get((t.van_id, t.service_date))
        c = counts.get(t.trip_id)
        phone = phones.get(t.van_id)
        door = doors.get(t.trip_id)
        out.append(TripBoardOut(
            trip_id=t.trip_id,
            trip_label=t.trip_label,
            route_name=t.route.route_name if t.route else "Van rental",
            departure_datetime=t.departure_datetime,
            status=t.status,
            departed_at=t.departed_at,
            van_id=t.van_id,
            dispatcher_id=t.dispatcher_id,
            plate_number=t.van_plate_number or (t.van.plate_number if t.van else None),
            operator_name=t.driver_name or (operators.get(t.van.operator_id) if t.van else None),
            dispatcher_name=names.get(t.dispatcher_id),
            camera_only=bool(t.camera_only),
            assigned_by_name=names.get(t.assigned_by),
            start_opens_at=await waiting.start_opens(t, paid=paid.get(t.trip_id, 0)),
            loading_opens_at=await waiting.loading_opens(t),
            paid=paid.get(t.trip_id, 0),
            start_mode=t.start_mode,
            started_by_name=names.get(t.started_by),
            started_at=t.started_at,
            start_review_status=t.start_review_status,
            audit_status=t.audit_status,
            unaudited_reason=t.unaudited_reason,
            departure_source=t.departure_source,
            payment_status=t.payment_status,
            override_by_name=names.get(t.payment_override_by),
            override_at=t.payment_override_at,
            override_note=t.payment_override_note,
            full_van_share=await money.trip_share(t, held) if held else None,
            change_note=t.change_note,
            seat_capacity=t.seat_capacity,
            booked=int(c.booked or 0) if c else 0,
            checked_in=int(c.checked_in or 0) if c else 0,
            boarded=int(c.boarded or 0) if c else 0,
            no_show=int(c.no_show or 0) if c else 0,
            door_aboard=None if door is None else max(0, int(door) - (1 if t.crew_aboard else 0)),
            phone_last_report_at=phone.last_heartbeat_at if phone else None,
            phone_battery_pct=phone.battery_pct if phone else None,
            phone_silent=None if phone is None else (
                phone.last_heartbeat_at is None or now - phone.last_heartbeat_at > gap),
        ))
    return out
