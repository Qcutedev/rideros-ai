"""Vehicle running cost per km (no database)."""

from datetime import date, timedelta
from decimal import Decimal

import pytest

from app.modules.vehicle import calculator as calc
from app.modules.vehicle.calculator import FuelRow

D0 = date(2026, 11, 1)


def fill(day: int, amount: str, quantity: str | None = None, odometer: str | None = None) -> FuelRow:
    return FuelRow(
        D0 + timedelta(days=day),
        Decimal(amount),
        None if quantity is None else Decimal(quantity),
        None if odometer is None else Decimal(odometer),
    )


# 4 readings over 300 km; the fuel after the first reading: 3 fills of 3 L for 120 THB.
FOUR_FILLS = [
    fill(0, "120", "3", "10000"),
    fill(5, "120", "3", "10100"),
    fill(10, "120", "3", "10200"),
    fill(15, "120", "3", "10300"),
]


def cost(rows: list[FuelRow], vehicle: str | None = "motorcycle", **profile: str | None) -> calc.RunningCost:
    values = {k: None if v is None else Decimal(v) for k, v in profile.items()}
    return calc.running_cost(
        vehicle,
        rows,
        profile_km_per_liter=values.get("km_per_liter"),
        profile_fuel_price=values.get("price"),
        profile_depreciation_per_km=values.get("depreciation"),
    )


def test_measures_from_the_fuel_after_the_first_reading() -> None:
    m = calc.measure(FOUR_FILLS)
    assert m.status == "ok" and m.fill_count == 4 and m.distance_km == Decimal("300.0")
    assert m.km_per_unit == Decimal("33.33")  # 300 km / 9 L; the first fill was used before it
    assert m.fuel_cost_per_km == Decimal(360) / Decimal(300)


def test_a_fill_logged_without_a_reading_still_counts() -> None:
    rows = [*FOUR_FILLS[:2], fill(7, "60", "1.5"), *FOUR_FILLS[2:]]
    m = calc.measure(rows)
    assert m.fill_count == 4 and m.distance_km == Decimal("300.0")
    assert m.km_per_unit == Decimal("28.57")  # 300 / 10.5
    assert m.fuel_cost_per_km == Decimal(420) / Decimal(300)


def test_fills_before_the_first_or_after_the_last_reading_are_left_out() -> None:
    rows = [fill(0, "999", "20"), *FOUR_FILLS, fill(20, "999", "20")]
    m = calc.measure(rows)
    assert m.km_per_unit == Decimal("33.33") and m.fuel_cost_per_km == Decimal("1.2")


def test_a_fill_without_quantity_hides_km_per_unit_but_keeps_the_cost() -> None:
    rows = [*FOUR_FILLS[:2], fill(7, "60"), *FOUR_FILLS[2:]]
    m = calc.measure(rows)
    assert m.status == "ok" and m.km_per_unit is None
    assert m.fuel_cost_per_km == Decimal(420) / Decimal(300)


def test_readings_without_quantity_still_measure_the_cost() -> None:
    rows = [fill(i * 5, "100", odometer=str(10_000 + i * 100)) for i in range(4)]
    m = calc.measure(rows)
    assert m.status == "ok" and m.km_per_unit is None and m.fuel_cost_per_km == Decimal(1)


@pytest.mark.parametrize(
    ("rows", "status", "fills", "distance"),
    [
        ([], "not_enough_fills", 0, "0"),
        ([fill(0, "100", "3")], "not_enough_fills", 0, "0"),  # no reading at all
        (FOUR_FILLS[:1], "not_enough_fills", 1, "0"),
        (FOUR_FILLS[:3], "not_enough_fills", 3, "200.0"),
        (
            [fill(i, "50", "1", str(10_000 + i * 66)) for i in range(4)],
            "not_enough_distance",
            4,
            "198",
        ),
        ([fill(i, "50", "1", "10000") for i in range(4)], "not_enough_distance", 4, "0"),
    ],
    ids=["none", "no-readings", "one", "three", "198-km", "zero-km"],
)
def test_too_little_data_measures_nothing(rows: list, status: str, fills: int, distance: str) -> None:
    m = calc.measure(rows)
    assert (m.status, m.fill_count, m.distance_km) == (status, fills, Decimal(distance))
    assert m.km_per_unit is None and m.fuel_cost_per_km is None


def test_exactly_min_distance_is_enough() -> None:
    rows = [fill(i, "50", "1", odometer) for i, odometer in enumerate(("10000", "10050", "10100", "10200"))]
    m = calc.measure(rows)
    assert m.status == "ok" and m.distance_km == calc.MIN_DISTANCE_KM


def test_readings_logged_out_of_order_on_one_day_never_give_a_negative_distance() -> None:
    rows = [fill(0, "50", "1", "10300"), fill(0, "50", "1", "10000")]
    assert calc.measure(rows).distance_km == 0


# ---- running cost ----


def test_measured_fuel_cost_wins_over_the_profile() -> None:
    c = cost(FOUR_FILLS, km_per_liter="40", price="35", depreciation="0.3550")
    assert c.fuel_unit == "liter" and c.fuel_cost_source == "measured"
    assert c.fuel_cost_per_km == Decimal("1.20") and c.depreciation_per_km == Decimal("0.36")
    assert c.cost_per_km == Decimal("1.56")  # the rounded parts add up


def test_profile_fuel_cost_until_enough_fills() -> None:
    c = cost(FOUR_FILLS[:2], km_per_liter="40", price="35", depreciation="0.5")
    assert c.measured.status == "not_enough_fills"
    assert c.fuel_cost_source == "rider_profile" and c.fuel_cost_per_km == Decimal("0.88")  # 35 / 40
    assert c.cost_per_km == Decimal("1.38")


@pytest.mark.parametrize("profile", [{}, {"km_per_liter": "40"}, {"price": "35"}])
def test_unknown_fuel_cost_gives_no_total(profile: dict) -> None:
    c = cost([], depreciation="0.5", **profile)
    assert c.fuel_cost_per_km is None and c.fuel_cost_source is None
    assert c.depreciation_per_km == Decimal("0.50") and c.cost_per_km is None


def test_missing_depreciation_is_left_out_of_the_total() -> None:
    c = cost(FOUR_FILLS)
    assert c.depreciation_per_km is None and c.cost_per_km == Decimal("1.20")


def test_ev_counts_kwh() -> None:
    c = cost(FOUR_FILLS, vehicle="ev_motorcycle")
    assert c.fuel_unit == "kwh" and c.measured.km_per_unit == Decimal("33.33")


@pytest.mark.parametrize("vehicle", [None, "motorcycle", "car", "other"])
def test_other_vehicles_count_litres(vehicle: str | None) -> None:
    assert calc.fuel_unit(vehicle) == "liter"


def test_bicycle_costs_depreciation_only() -> None:
    c = cost(FOUR_FILLS, vehicle="bicycle", km_per_liter="40", price="35", depreciation="0.1")
    assert c.fuel_unit is None and c.measured.status == "not_applicable"
    assert c.fuel_cost_per_km is None and c.cost_per_km == Decimal("0.10")
    assert cost([], vehicle="bicycle").cost_per_km is None
