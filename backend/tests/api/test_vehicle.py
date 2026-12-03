"""Fuel quantity + odometer on /expenses, the odometer order check and GET /vehicle/summary."""

import uuid
from datetime import date, timedelta

import httpx
import pytest
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.timezones import get_zone, today_in
from tests.helpers import auth_headers


@pytest.fixture
async def h(client: httpx.AsyncClient) -> dict[str, str]:
    return await auth_headers(client, "vehicle@example.com")


def day(offset: int) -> str:
    """A local date relative to today in the default time zone (Asia/Bangkok)."""
    return (today_in(get_zone("Asia/Bangkok")) + timedelta(days=offset)).isoformat()


def fuel(on: str, amount: str = "120", **extra: object) -> dict:
    return {"occurred_on": on, "category": "fuel", "amount": amount, **extra}


async def post(client: httpx.AsyncClient, h: dict, body: dict) -> httpx.Response:
    return await client.post("/expenses", json=body, headers=h)


async def summary(client: httpx.AsyncClient, h: dict) -> dict:
    resp = await client.get("/vehicle/summary", headers=h)
    assert resp.status_code == 200, resp.text
    return resp.json()


async def put_profile(client: httpx.AsyncClient, h: dict, **values: object) -> None:
    resp = await client.put("/me/rider-profile", json=values, headers=h)
    assert resp.status_code == 200, resp.text


# ---- fuel fields on /expenses ----


async def test_fuel_fields_are_stored_and_returned(client: httpx.AsyncClient, h: dict) -> None:
    resp = await post(client, h, fuel("2026-11-09", quantity="3.25", odometer_km="12345.6"))
    assert resp.status_code == 201
    created = resp.json()
    assert created["quantity"] == "3.25" and created["odometer_km"] == "12345.6"
    assert (await client.get(f"/expenses/{created['id']}", headers=h)).json() == created

    resp = await client.patch(f"/expenses/{created['id']}", json={"quantity": None}, headers=h)
    assert resp.status_code == 200 and resp.json()["quantity"] is None
    assert resp.json()["odometer_km"] == "12345.6"

    other = await post(client, h, {"occurred_on": "2026-11-09", "category": "other", "amount": 5})
    assert other.json()["quantity"] is None and other.json()["odometer_km"] is None


@pytest.mark.parametrize(
    "extra",
    [
        {"category": "maintenance", "quantity": "1"},
        {"category": "other", "odometer_km": "100"},
        {"quantity": "0"},
        {"quantity": "-1"},
        {"quantity": "1.234"},
        {"quantity": "100000"},
        {"odometer_km": "-0.1"},
        {"odometer_km": "1.25"},
        {"odometer_km": "100000000"},
    ],
    ids=[
        "quantity-not-fuel",
        "odometer-not-fuel",
        "zero-quantity",
        "negative-quantity",
        "quantity-3dp",
        "quantity-too-big",
        "negative-odometer",
        "odometer-2dp",
        "odometer-too-big",
    ],
)
async def test_fuel_field_validation(client: httpx.AsyncClient, h: dict, extra: dict) -> None:
    resp = await post(client, h, {**fuel("2026-11-09"), **extra})
    assert resp.status_code == 422 and resp.json()["error"]["code"] == "validation_error"


async def test_moving_a_fuel_record_to_another_category_must_drop_its_readings(
    client: httpx.AsyncClient, h: dict
) -> None:
    eid = (await post(client, h, fuel("2026-11-09", quantity="3", odometer_km="100"))).json()["id"]
    resp = await client.patch(f"/expenses/{eid}", json={"category": "maintenance"}, headers=h)
    assert resp.status_code == 422 and resp.json()["error"]["code"] == "validation_error"
    assert (await client.get(f"/expenses/{eid}", headers=h)).json()["category"] == "fuel"  # unchanged

    resp = await client.patch(
        f"/expenses/{eid}",
        json={"category": "maintenance", "quantity": None, "odometer_km": None},
        headers=h,
    )
    assert resp.status_code == 200 and resp.json()["category"] == "maintenance"
    resp = await client.patch(f"/expenses/{eid}", json={"odometer_km": "5"}, headers=h)
    assert resp.status_code == 422


async def test_database_keeps_readings_on_fuel_records_only(db: AsyncSession, h: dict) -> None:
    with pytest.raises(IntegrityError, match="ck_expense_records_fuel_fields_only_for_fuel"):
        await db.execute(
            text(
                "INSERT INTO expense_records (user_id, occurred_on, category, amount, odometer_km) "
                "SELECT id, '2026-11-09', 'other', 1, 10 FROM users LIMIT 1"
            )
        )
    await db.rollback()


# ---- odometer order ----


async def test_odometer_must_follow_the_dates(client: httpx.AsyncClient, h: dict) -> None:
    assert (await post(client, h, fuel("2026-11-10", odometer_km="1000"))).status_code == 201
    assert (await post(client, h, fuel("2026-11-20", odometer_km="1500"))).status_code == 201

    resp = await post(client, h, fuel("2026-11-15", odometer_km="999.9"))
    assert resp.status_code == 422
    err = resp.json()["error"]
    assert err["code"] == "odometer_out_of_order"
    assert err["details"][0]["loc"] == ["body", "odometer_km"]
    assert (err["details"][0]["min"], err["details"][0]["max"]) == ("1000.0", "1500.0")

    resp = await post(client, h, fuel("2026-11-15", odometer_km="1500.1"))
    assert resp.status_code == 422 and resp.json()["error"]["code"] == "odometer_out_of_order"
    resp = await post(client, h, fuel("2026-11-25", odometer_km="1400"))
    assert resp.status_code == 422 and resp.json()["error"]["details"][0]["max"] is None

    # Equal readings are fine (no riding in between); the same day is never compared.
    assert (await post(client, h, fuel("2026-11-15", odometer_km="1000"))).status_code == 201
    assert (await post(client, h, fuel("2026-11-15", odometer_km="1500"))).status_code == 201
    assert (await post(client, h, fuel("2026-11-20", odometer_km="1600"))).status_code == 201
    assert (await post(client, h, fuel("2026-11-05", odometer_km="0"))).status_code == 201
    # A fill without a reading is never checked.
    assert (await post(client, h, fuel("2026-11-12", quantity="3"))).status_code == 201


async def test_odometer_order_on_update(client: httpx.AsyncClient, h: dict) -> None:
    first = (await post(client, h, fuel("2026-11-10", odometer_km="1000"))).json()["id"]
    second = (await post(client, h, fuel("2026-11-20", odometer_km="1500"))).json()["id"]

    # The record itself is not a bound: raising the last reading is fine.
    resp = await client.patch(f"/expenses/{second}", json={"odometer_km": "1700"}, headers=h)
    assert resp.status_code == 200
    resp = await client.patch(f"/expenses/{first}", json={"odometer_km": "1800"}, headers=h)
    assert resp.status_code == 422 and resp.json()["error"]["code"] == "odometer_out_of_order"
    resp = await client.patch(f"/expenses/{first}", json={"occurred_on": "2026-11-25"}, headers=h)
    assert resp.status_code == 422  # 1000 after a day that read 1700
    resp = await client.patch(
        f"/expenses/{first}", json={"occurred_on": "2026-11-25", "odometer_km": "1800"}, headers=h
    )
    assert resp.status_code == 200
    # Changes that touch neither the date nor the reading are not checked.
    resp = await client.patch(f"/expenses/{second}", json={"amount": "100"}, headers=h)
    assert resp.status_code == 200


async def test_odometer_order_ignores_other_users(client: httpx.AsyncClient, h: dict) -> None:
    other = await auth_headers(client, "other.vehicle@example.com")
    assert (await post(client, other, fuel("2026-11-10", odometer_km="50000"))).status_code == 201
    assert (await post(client, h, fuel("2026-11-20", odometer_km="100"))).status_code == 201


async def test_resent_fuel_record_is_not_checked_against_itself(client: httpx.AsyncClient, h: dict) -> None:
    body = fuel("2026-11-10", odometer_km="1000", id=str(uuid.uuid4()))
    assert (await post(client, h, body)).status_code == 201
    assert (await post(client, h, fuel("2026-11-20", odometer_km="900"))).status_code == 422
    assert (await post(client, h, fuel("2026-11-05", odometer_km="1200"))).status_code == 422
    resp = await post(client, h, body)
    assert resp.status_code == 200 and resp.json()["id"] == body["id"]


# ---- GET /vehicle/summary ----


async def test_summary_without_data(client: httpx.AsyncClient, h: dict) -> None:
    s = await summary(client, h)
    assert s["vehicle_type"] is None and s["fuel_unit"] == "liter"
    assert s["latest_odometer_km"] is None and s["latest_odometer_on"] is None
    assert (s["window_days"], s["min_fills"], s["min_distance_km"]) == (90, 4, 200)
    assert date.fromisoformat(s["end_date"]) - date.fromisoformat(s["start_date"]) == timedelta(days=89)
    assert s["end_date"] == day(0)
    assert (s["fill_count"], s["distance_km"], s["measured_status"]) == (0, "0", "not_enough_fills")
    for key in ("km_per_unit", "fuel_cost_per_km", "fuel_cost_source", "depreciation_per_km", "cost_per_km"):
        assert s[key] is None
    assert s["currency"] == "THB"


async def test_summary_falls_back_to_the_profile(client: httpx.AsyncClient, h: dict) -> None:
    await put_profile(
        client,
        h,
        vehicle_type="motorcycle",
        fuel_km_per_liter="40",
        fuel_price_per_liter="35",
        depreciation_per_km="0.5",
    )
    await post(client, h, fuel(day(-3), quantity="3", odometer_km="10000"))
    s = await summary(client, h)
    assert s["latest_odometer_km"] == "10000.0" and s["latest_odometer_on"] == day(-3)
    assert s["fill_count"] == 1 and s["measured_status"] == "not_enough_fills"
    assert (s["fuel_cost_per_km"], s["fuel_cost_source"]) == ("0.88", "rider_profile")
    assert (s["depreciation_per_km"], s["cost_per_km"]) == ("0.50", "1.38")


async def test_summary_measures_the_real_cost(client: httpx.AsyncClient, h: dict) -> None:
    await put_profile(client, h, vehicle_type="motorcycle", fuel_km_per_liter="40", fuel_price_per_liter="35")
    # Older than the window: counts for the latest reading only if newest, never for the measurement.
    await post(client, h, fuel(day(-100), amount="999", quantity="30", odometer_km="9000"))
    for i, odometer in enumerate(("10000", "10100", "10200", "10300")):
        await post(client, h, fuel(day(-20 + i * 5), quantity="3", odometer_km=odometer))
    s = await summary(client, h)
    assert (s["fill_count"], s["distance_km"], s["measured_status"]) == (4, "300.0", "ok")
    assert s["km_per_unit"] == "33.33"
    assert (s["fuel_cost_per_km"], s["fuel_cost_source"]) == ("1.20", "measured")
    assert (s["depreciation_per_km"], s["cost_per_km"]) == (None, "1.20")
    assert s["latest_odometer_km"] == "10300.0" and s["latest_odometer_on"] == day(-5)


async def test_summary_not_enough_distance(client: httpx.AsyncClient, h: dict) -> None:
    for i in range(4):
        await post(client, h, fuel(day(-10 + i), quantity="1", odometer_km=str(5000 + i * 10)))
    s = await summary(client, h)
    assert (s["fill_count"], s["distance_km"], s["measured_status"]) == (4, "30.0", "not_enough_distance")
    assert s["fuel_cost_per_km"] is None and s["cost_per_km"] is None


async def test_summary_ev_and_bicycle(client: httpx.AsyncClient, h: dict) -> None:
    await put_profile(client, h, vehicle_type="ev_motorcycle")
    assert (await summary(client, h))["fuel_unit"] == "kwh"
    await put_profile(client, h, vehicle_type="bicycle", depreciation_per_km="0.1")
    s = await summary(client, h)
    assert s["fuel_unit"] is None and s["measured_status"] == "not_applicable"
    assert s["fuel_cost_per_km"] is None and s["cost_per_km"] == "0.10"


async def test_summary_is_per_user(client: httpx.AsyncClient, h: dict) -> None:
    for i, odometer in enumerate(("10000", "10100", "10200", "10300")):
        await post(client, h, fuel(day(-20 + i * 5), quantity="3", odometer_km=odometer))
    other = await auth_headers(client, "other.vehicle@example.com")
    s = await summary(client, other)
    assert s["fill_count"] == 0 and s["latest_odometer_km"] is None and s["cost_per_km"] is None
