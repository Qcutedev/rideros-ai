"""Vehicle use cases: running cost per km from fuel records and the rider profile."""

import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.timezones import today_in
from app.modules.users.service import get_locale, get_rider_profile
from app.modules.vehicle import calculator as calc
from app.modules.vehicle import repository as repo
from app.modules.vehicle.schemas import VehicleSummary


async def summary(
    session: AsyncSession, user_id: uuid.UUID, *, now: datetime | None = None
) -> VehicleSummary:
    """Over the last WINDOW_DAYS local days (incl. today)."""
    profile = await get_rider_profile(session, user_id)
    locale = await get_locale(session, user_id)
    last = today_in(locale.zone, now or datetime.now(UTC))
    first = last - timedelta(days=calc.WINDOW_DAYS - 1)
    cost = calc.running_cost(
        profile.vehicle_type,
        await repo.fuel_rows(session, user_id, first, last),
        profile_km_per_liter=profile.fuel_km_per_liter,
        profile_fuel_price=profile.fuel_price_per_liter,
        profile_depreciation_per_km=profile.depreciation_per_km,
    )
    latest = await repo.latest_odometer(session, user_id)
    m = cost.measured
    return VehicleSummary(
        vehicle_type=profile.vehicle_type,
        fuel_unit=cost.fuel_unit,
        latest_odometer_km=None if latest is None else latest[1],
        latest_odometer_on=None if latest is None else latest[0],
        window_days=calc.WINDOW_DAYS,
        start_date=first,
        end_date=last,
        min_fills=calc.MIN_FILLS,
        min_distance_km=calc.MIN_DISTANCE_KM,
        fill_count=m.fill_count,
        distance_km=m.distance_km,
        measured_status=m.status,
        km_per_unit=m.km_per_unit,
        fuel_cost_per_km=cost.fuel_cost_per_km,
        fuel_cost_source=cost.fuel_cost_source,
        depreciation_per_km=cost.depreciation_per_km,
        cost_per_km=cost.cost_per_km,
        currency=locale.currency,
    )
