from datetime import date
from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, Field

from app.modules.users.schemas import VehicleType


class VehicleSummary(BaseModel):
    """Running cost per km of the rider's vehicle. Measured values are estimates from the rider's
    own fuel records (see app/modules/vehicle/calculator.py). Money is a decimal string."""

    vehicle_type: VehicleType | None
    fuel_unit: Literal["liter", "kwh"] | None = Field(
        description="Unit of an expense's `quantity`; null for a bicycle (cost = depreciation only)"
    )
    latest_odometer_km: Decimal | None = Field(description="Newest reading of any fuel record")
    latest_odometer_on: date | None
    window_days: int
    start_date: date
    end_date: date = Field(description="Inclusive")
    min_fills: int
    min_distance_km: int
    fill_count: int = Field(description="Fuel records in the window with an odometer reading")
    distance_km: Decimal = Field(description="Last minus first reading in the window; 0 below two readings")
    measured_status: Literal["ok", "not_enough_fills", "not_enough_distance", "not_applicable"]
    km_per_unit: Decimal | None = Field(
        description="Measured km per litre (kWh). Null unless measured_status is ok and every fuel "
        "record after the first reading has a quantity"
    )
    fuel_cost_per_km: Decimal | None = Field(description="Null when neither measured nor in the profile")
    fuel_cost_source: Literal["measured", "rider_profile"] | None
    depreciation_per_km: Decimal | None = Field(description="From the rider profile")
    cost_per_km: Decimal | None = Field(
        description="fuel + depreciation (bicycle: depreciation). Null while the fuel cost is unknown. "
        "Fixed monthly costs are not included"
    )
    currency: str
