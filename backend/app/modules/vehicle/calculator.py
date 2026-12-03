"""Vehicle running cost per km. Pure functions: no I/O.

Measured values come from the rider's own fuel records (expense category `fuel`) over the last
WINDOW_DAYS local days:

- distance = last odometer reading - first reading in the window;
- fuel used over that distance = every fuel record after the first reading, up to and including
  the last one. Fills logged without a reading still count, so skipping the odometer once does
  not make the vehicle look cheaper than it is;
- fuel cost per km = money of those records / distance; km per unit = distance / their quantity
  (only when every one of them has a quantity).

A full tank is not needed: the difference in tank level at the two ends is one partial fill, and
its share shrinks as fills add up. Below MIN_FILLS readings or MIN_DISTANCE_KM nothing is
measured and the rider profile's km per litre x price is used instead.
"""

from collections.abc import Sequence
from dataclasses import dataclass
from datetime import date
from decimal import ROUND_HALF_UP, Decimal
from typing import Literal, NamedTuple

WINDOW_DAYS = 90
MIN_FILLS = 4
MIN_DISTANCE_KM = 200

type MeasuredStatus = Literal["ok", "not_enough_fills", "not_enough_distance", "not_applicable"]
type FuelUnit = Literal["liter", "kwh"]
type FuelCostSource = Literal["measured", "rider_profile"]

_CENT = Decimal("0.01")
_ZERO = Decimal(0)


class FuelRow(NamedTuple):
    """One fuel record, in the order the fills happened (date, then the order they were logged)."""

    occurred_on: date
    amount: Decimal
    quantity: Decimal | None
    odometer_km: Decimal | None


@dataclass(frozen=True, slots=True)
class Measured:
    status: MeasuredStatus
    fill_count: int  # records with an odometer reading
    distance_km: Decimal
    km_per_unit: Decimal | None  # rounded to 0.01
    fuel_cost_per_km: Decimal | None  # not rounded


@dataclass(frozen=True, slots=True)
class RunningCost:
    fuel_unit: FuelUnit | None
    measured: Measured
    fuel_cost_per_km: Decimal | None
    fuel_cost_source: FuelCostSource | None
    depreciation_per_km: Decimal | None
    cost_per_km: Decimal | None


def _round(value: Decimal) -> Decimal:
    return value.quantize(_CENT, rounding=ROUND_HALF_UP)


def fuel_unit(vehicle_type: str | None) -> FuelUnit | None:
    """None for a bicycle: nothing is filled, its cost is depreciation only."""
    if vehicle_type == "bicycle":
        return None
    return "kwh" if vehicle_type == "ev_motorcycle" else "liter"


def measure(rows: Sequence[FuelRow]) -> Measured:
    readings = [i for i, r in enumerate(rows) if r.odometer_km is not None]
    fill_count = len(readings)
    distance = _ZERO
    if fill_count >= 2:
        first, last = rows[readings[0]].odometer_km, rows[readings[-1]].odometer_km
        distance = max(last - first, _ZERO)  # type: ignore[operator]  # both have a reading
    if fill_count < MIN_FILLS:
        return Measured("not_enough_fills", fill_count, distance, None, None)
    if distance < MIN_DISTANCE_KM:
        return Measured("not_enough_distance", fill_count, distance, None, None)
    span = rows[readings[0] + 1 : readings[-1] + 1]
    money = sum((r.amount for r in span), _ZERO)
    quantities = [r.quantity for r in span]
    km_per_unit = None
    if all(q is not None for q in quantities):
        km_per_unit = _round(distance / sum(quantities, _ZERO))  # type: ignore[arg-type]
    return Measured("ok", fill_count, distance, km_per_unit, money / distance)


def running_cost(
    vehicle_type: str | None,
    rows: Sequence[FuelRow],
    *,
    profile_km_per_liter: Decimal | None,
    profile_fuel_price: Decimal | None,
    profile_depreciation_per_km: Decimal | None,
) -> RunningCost:
    """Cost of driving one more km: fuel + depreciation. Fixed monthly costs are not part of it.

    `cost_per_km` is null while the fuel cost is unknown, so a missing part never makes the
    vehicle look cheaper; a missing depreciation is left out (the app says so).
    """
    unit = fuel_unit(vehicle_type)
    depreciation = None if profile_depreciation_per_km is None else _round(profile_depreciation_per_km)
    if unit is None:
        measured = Measured("not_applicable", 0, _ZERO, None, None)
        return RunningCost(None, measured, None, None, depreciation, depreciation)
    measured = measure(rows)
    fuel: Decimal | None = None
    source: FuelCostSource | None = None
    if measured.fuel_cost_per_km is not None:
        fuel, source = _round(measured.fuel_cost_per_km), "measured"
    elif profile_km_per_liter is not None and profile_fuel_price is not None:
        fuel, source = _round(profile_fuel_price / profile_km_per_liter), "rider_profile"
    # The parts are rounded first so the app's "fuel + depreciation = total" adds up.
    total = None if fuel is None else fuel + (depreciation or _ZERO)
    return RunningCost(unit, measured, fuel, source, depreciation, total)
