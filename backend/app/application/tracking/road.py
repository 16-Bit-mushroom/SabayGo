"""The vans on the road: where each van that has left is now, for a
signed-in passenger (the owner's decision of 1 Dec 2026).

A position only, with no seat count and no invitation to wave a van down:
A2Z prohibits the driver from collecting fares (the interview of 17 Dec
2026), so a passenger reserves a seat and pays the Dispatcher at the
terminal. From 1 to 17 Dec this listed the seats left from the door
camera. A rental is private hire and is not listed. Who may call this:
`access.py`.
"""

from __future__ import annotations

import datetime as dt
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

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
        ))
    return out
