"""Vehicle HTTP API (/vehicle/summary)."""

from fastapi import APIRouter

from app.core.deps import CurrentUser, SessionDep
from app.modules.vehicle import service
from app.modules.vehicle.schemas import VehicleSummary

router = APIRouter(prefix="/vehicle", tags=["vehicle"])


@router.get("/summary", response_model=VehicleSummary)
async def vehicle_summary(user: CurrentUser, session: SessionDep) -> VehicleSummary:
    """Running cost per km (fuel + depreciation) for the "below ฿X/km does not cover the vehicle"
    line. Fuel cost is measured from fuel records with odometer readings over the last 90 days
    (at least 4 readings and 200 km), else taken from the rider profile. Also the latest odometer
    reading, as a hint for the fuel form."""
    return await service.summary(session, user.id)
