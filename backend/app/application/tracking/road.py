"""The vans on the road, for a passenger waiting by it (the owner's
decision of 1 Dec 2026).

A route trip's 15 % is paid at the terminal for a full van
(`finance/statement.py`), so once it has left, the driver may fill empty
seats on the road and the fares are his. A person waiting by the road
sees every van that has left, on the map, with how many seats it has
left, and flags it down; the boarding is alerted to the Terminal Manager
(`edge/capacity.py`) and priced nowhere.

Seats left come from the door camera: the seat capacity less the number
aboard, and only while the camera is live. A camera that is silent,
covered or absent gives no number -- "seats unknown" -- because a stale
count would tell someone to wait for a van that is full. A rental is
private hire and is not listed. Who may call this: `access.py`.
"""

from __future__ import annotations

import datetime as dt
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.application.operations.van_board import door_count
from app.application.tracking.nahgm import TrackingService
from app.core.exceptions import NotFoundError
from app.domain.enums import TripStatus
from app.infrastructure.models import Route, Trip


@dataclass
class RoadVan:
    trip_id: str
    route_id: str
    route_name: str
    trip_label: str | None
    plate_number: str | None
    departure_datetime: dt.datetime
    latitude: float
    longitude: float
    recorded_at: dt.datetime
    is_stale: bool
    nearest_stop_name: str | None
    next_stop_name: str | None
    next_stop_minutes: int | None
    seat_capacity: int
    seats_left: int | None      # None: no live camera, so not known


async def vans_on_the_road(session: AsyncSession, route_id: str | None = None) -> list[RoadVan]:
    query = select(Trip).where(Trip.status == TripStatus.DEPARTED.value, Trip.route_id.is_not(None))
    if route_id:
        query = query.where(Trip.route_id == route_id)
    tracking = TrackingService(session)
    out: list[RoadVan] = []
    for trip in (await session.execute(query.order_by(Trip.departure_datetime))).scalars():
        try:
            pos = await tracking.current_position(trip_id=trip.trip_id)
        except NotFoundError:
            continue  # no reading yet: nothing to put on a map
        aboard, camera = await door_count(session, trip)
        seats_left = (max(0, trip.seat_capacity - aboard)
                      if camera == "live" and aboard is not None else None)
        route = await session.get(Route, trip.route_id)
        ahead = pos.etas[0] if pos.etas else None
        out.append(RoadVan(
            trip_id=trip.trip_id, route_id=trip.route_id,
            route_name=route.route_name if route else "", trip_label=trip.trip_label,
            plate_number=pos.plate_number, departure_datetime=trip.departure_datetime,
            latitude=pos.latitude, longitude=pos.longitude, recorded_at=pos.recorded_at,
            is_stale=pos.is_stale, nearest_stop_name=pos.nearest_stop_name,
            next_stop_name=ahead.terminal_name if ahead else None,
            next_stop_minutes=ahead.minutes_away if ahead else None,
            seat_capacity=trip.seat_capacity, seats_left=seats_left,
        ))
    return out
