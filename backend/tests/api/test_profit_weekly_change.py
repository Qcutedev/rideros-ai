"""GET /profit/weekly-change: net profit of a week against the week before, split by reason."""

import uuid
from datetime import date, datetime, timedelta
from decimal import Decimal
from zoneinfo import ZoneInfo

import httpx
from sqlalchemy.ext.asyncio import AsyncSession

from app.modules.profit.models import WorkSession
from tests.helpers import auth_headers

BKK = ZoneInfo("Asia/Bangkok")
WEEK_A = date(2026, 11, 9)  # Monday; the week before WEEK_B
WEEK_B = date(2026, 11, 16)


async def post(client: httpx.AsyncClient, h: dict, path: str, body: dict) -> dict:
    resp = await client.post(path, json=body, headers=h)
    assert resp.status_code == 201, resp.text
    return resp.json()


async def add_session(client: httpx.AsyncClient, h: dict, day: date, hour: int, hours: int) -> str:
    start = datetime(day.year, day.month, day.day, hour, tzinfo=BKK)
    body = {"started_at": start.isoformat(), "ended_at": (start + timedelta(hours=hours)).isoformat()}
    return (await post(client, h, "/work-sessions", body))["id"]


async def add_income(client: httpx.AsyncClient, h: dict, day: date, amount: str, **extra: object) -> None:
    await post(client, h, "/income", {"occurred_on": day.isoformat(), "amount": amount, **extra})


async def add_expense(client: httpx.AsyncClient, h: dict, day: date, category: str, amount: str) -> None:
    await post(
        client, h, "/expenses", {"occurred_on": day.isoformat(), "category": category, "amount": amount}
    )


async def weekly(client: httpx.AsyncClient, h: dict, day: date | None = None) -> dict:
    query = "" if day is None else f"?date={day.isoformat()}"
    resp = await client.get(f"/profit/weekly-change{query}", headers=h)
    assert resp.status_code == 200, resp.text
    return resp.json()


async def seed_two_weeks(client: httpx.AsyncClient, h: dict) -> None:
    """Week A: 30 h, 3,600, fuel 500. Week B: 24 h, 3,000, fuel 700 (see the unit test)."""
    for i, (day, hours, amount) in enumerate(
        [
            (WEEK_A, 10, "1200"),
            (WEEK_A + timedelta(days=2), 10, "1200"),
            (WEEK_A + timedelta(days=4), 10, "1200"),
        ]
    ):
        sid = await add_session(client, h, day, 8, hours)
        await add_income(client, h, day, amount, work_session_id=sid, source_label=f"A{i}")
    await add_expense(client, h, WEEK_A, "fuel", "500")
    for day in (WEEK_B, WEEK_B + timedelta(days=3)):
        sid = await add_session(client, h, day, 9, 12)
        await add_income(client, h, day, "1500", work_session_id=sid)
    await add_expense(client, h, WEEK_B + timedelta(days=1), "fuel", "300")
    await add_expense(client, h, WEEK_B + timedelta(days=6), "fuel", "400")


async def test_requires_auth(client: httpx.AsyncClient) -> None:
    assert (await client.get("/profit/weekly-change")).status_code == 401


async def test_splits_the_change_and_matches_the_summary(client: httpx.AsyncClient) -> None:
    h = await auth_headers(client, "weekly.split@example.com")
    await seed_two_weeks(client, h)
    body = await weekly(client, h, WEEK_B + timedelta(days=4))  # any day of the week
    assert (body["status"], body["missing"], body["reason"], body["partial_week"]) == (
        "ok",
        None,
        None,
        False,
    )
    assert (body["current"]["start_date"], body["current"]["end_date"]) == ("2026-11-16", "2026-11-22")
    assert (body["previous"]["start_date"], body["previous"]["end_date"]) == ("2026-11-09", "2026-11-15")
    assert body["net_profit_change"] == "-800.00"
    assert body["components"] == [
        {"kind": "hours", "category": None, "previous": "30.00", "current": "24.00", "effect": "-735.00"},
        {
            "kind": "expense",
            "category": "fuel",
            "previous": "500.00",
            "current": "700.00",
            "effect": "-200.00",
        },
        {
            "kind": "revenue_per_hour",
            "category": None,
            "previous": "120.00",
            "current": "125.00",
            "effect": "135.00",
        },
    ]
    summary = (await client.get(f"/profit/summary?period=week&date={WEEK_B}", headers=h)).json()
    for key in ("total_revenue", "total_expenses", "net_profit", "working_hours", "net_profit_per_hour"):
        assert body["current"][key] == summary[key]
    assert body["sessions_without_income_count"] == 0 and body["sessions_without_income"] == []
    assert (body["income_without_hours_count"], body["income_without_hours_dates"]) == (0, [])
    assert (body["timezone"], body["currency"]) == ("Asia/Bangkok", "THB")


async def test_lists_gaps_in_both_weeks(client: httpx.AsyncClient) -> None:
    h = await auth_headers(client, "weekly.gaps@example.com")
    await seed_two_weeks(client, h)
    unpaid_a = await add_session(client, h, WEEK_A + timedelta(days=1), 18, 2)  # Tue A: nothing
    await add_session(client, h, WEEK_B + timedelta(days=2), 18, 2)  # Wed B: unlinked income that day
    await add_income(client, h, WEEK_B + timedelta(days=2), "250")
    unpaid_b = await add_session(client, h, WEEK_B + timedelta(days=5), 18, 3)  # Sat B: nothing
    await add_income(client, h, WEEK_B + timedelta(days=6), "400")  # Sun B: no session, no hours
    await add_income(client, h, WEEK_A + timedelta(days=6), "100", working_hours="2")  # has hours
    body = await weekly(client, h, WEEK_B)
    assert body["sessions_without_income_count"] == 2
    assert [s["id"] for s in body["sessions_without_income"]] == [unpaid_b, unpaid_a]  # newest first
    assert body["sessions_without_income"][0]["started_at"].startswith("2026-11-21T11:00:00")  # UTC
    assert (body["income_without_hours_count"], body["income_without_hours_dates"]) == (1, ["2026-11-22"])


async def test_running_week_compares_the_same_days(client: httpx.AsyncClient) -> None:
    h = await auth_headers(client, "weekly.now@example.com")
    today = datetime.now(BKK).date()
    monday = today - timedelta(days=today.weekday())
    await add_income(client, h, monday - timedelta(days=7), "800", working_hours="8")
    await add_income(client, h, monday, "900", working_hours="6")
    body = await weekly(client, h)
    assert body["partial_week"] is True and body["status"] == "ok"
    assert (body["current"]["start_date"], body["current"]["end_date"]) == (
        monday.isoformat(),
        today.isoformat(),
    )
    assert body["previous"]["end_date"] == (today - timedelta(days=7)).isoformat()
    assert body["net_profit_change"] == "100.00"
    if today.weekday() < 6:  # last week's Sunday is left out until today is Sunday
        await add_income(client, h, monday - timedelta(days=1), "5000", working_hours="10")
        assert (await weekly(client, h))["net_profit_change"] == "100.00"


async def test_a_week_without_records_is_not_explained(client: httpx.AsyncClient) -> None:
    h = await auth_headers(client, "weekly.empty@example.com")
    await add_income(client, h, WEEK_B, "1000", working_hours="5")
    body = await weekly(client, h, WEEK_B)
    assert (body["status"], body["missing"], body["components"]) == ("insufficient_data", "previous", [])
    assert body["net_profit_change"] == "1000.00"
    assert (await weekly(client, h, WEEK_B + timedelta(days=7)))["missing"] == "current"
    assert (await weekly(client, h, WEEK_A))["missing"] == "both"


async def test_income_without_hours_is_one_revenue_line(client: httpx.AsyncClient) -> None:
    h = await auth_headers(client, "weekly.nohours@example.com")
    await add_income(client, h, WEEK_A, "2000")
    sid = await add_session(client, h, WEEK_B, 9, 10)
    await add_income(client, h, WEEK_B, "2600", work_session_id=sid)
    body = await weekly(client, h, WEEK_B)
    assert body["reason"] == "no_working_hours"
    assert body["components"] == [
        {"kind": "revenue", "category": None, "previous": "2000.00", "current": "2600.00", "effect": "600.00"}
    ]
    assert (body["income_without_hours_count"], body["income_without_hours_dates"]) == (1, ["2026-11-09"])


async def test_lists_at_most_twenty_sessions(client: httpx.AsyncClient, db: AsyncSession) -> None:
    h = await auth_headers(client, "weekly.many@example.com")
    uid = uuid.UUID((await client.get("/me", headers=h)).json()["id"])
    start = datetime(2026, 11, 16, 6, tzinfo=BKK)
    for day in range(7):
        for slot in range(3):
            begin = start + timedelta(days=day, hours=4 * slot)
            db.add(WorkSession(user_id=uid, started_at=begin, ended_at=begin + timedelta(hours=1)))
    await db.commit()
    body = await weekly(client, h, WEEK_B)
    assert body["sessions_without_income_count"] == 21 and len(body["sessions_without_income"]) == 20
    assert body["status"] == "insufficient_data" and body["current"]["working_hours"] == "21.00"


async def test_only_own_records(client: httpx.AsyncClient) -> None:
    alice = await auth_headers(client, "alice.weekly@example.com")
    bob = await auth_headers(client, "bob.weekly@example.com")
    await seed_two_weeks(client, alice)
    await add_session(client, alice, WEEK_B + timedelta(days=5), 18, 2)
    body = await weekly(client, bob, WEEK_B)
    assert (body["missing"], body["sessions_without_income_count"]) == ("both", 0)
    assert body["current"]["total_revenue"] == "0.00"


async def test_date_validation(client: httpx.AsyncClient) -> None:
    h = await auth_headers(client, "weekly.dates@example.com")
    for bad in ("1999-12-31", "2101-01-01", "2026-13-01"):
        assert (await client.get(f"/profit/weekly-change?date={bad}", headers=h)).status_code == 422
    body = await weekly(client, h, date(2000, 1, 1))
    assert body["previous"]["start_date"] == "1999-12-20"
    assert Decimal(body["net_profit_change"]) == 0
