"""Weekly change (app/modules/profit/weekly_change.py): ranges, the split of the change, gaps."""

import uuid
from datetime import date, datetime, timedelta
from decimal import Decimal
from zoneinfo import ZoneInfo

from app.modules.profit.calculator import Totals
from app.modules.profit.heatmap import UnlinkedDay
from app.modules.profit.weekly_change import Component, SessionFlag, explain, find_gaps, ranges

BKK = ZoneInfo("Asia/Bangkok")
US_PER_HOUR = 3_600_000_000


def week(
    revenue: str = "0", hours: float = 0, expenses: str = "0", incomes: int = 1, unlinked_hours: str = "0"
) -> Totals:
    return Totals(
        revenue=Decimal(revenue),
        expenses=Decimal(expenses),
        session_microseconds=int(hours * US_PER_HOUR),
        unlinked_hours=Decimal(unlinked_hours),
        income_count=incomes,
        expense_count=1 if Decimal(expenses) else 0,
        work_session_count=1 if hours else 0,
    )


def effects(components: tuple[Component, ...]) -> dict[str, Decimal]:
    return {c.category or c.kind: c.effect for c in components}


# ---- ranges ----


def test_ranges_of_a_finished_week_are_whole_weeks() -> None:
    r = ranges(date(2026, 11, 25), today=date(2026, 12, 3))  # Wed of the week before
    assert (r.current_first, r.current_last) == (date(2026, 11, 23), date(2026, 11, 29))
    assert (r.previous_first, r.previous_last) == (date(2026, 11, 16), date(2026, 11, 22))
    assert not r.partial and len(r.days) == 14


def test_ranges_of_the_running_week_stop_at_today_in_both_weeks() -> None:
    r = ranges(date(2026, 12, 3), today=date(2026, 12, 3))  # Thursday
    assert (r.current_first, r.current_last) == (date(2026, 11, 30), date(2026, 12, 3))
    assert (r.previous_first, r.previous_last) == (date(2026, 11, 23), date(2026, 11, 26))
    assert r.partial and len(r.days) == 8
    assert date(2026, 11, 27) not in r.days  # Friday of the week before is left out


def test_ranges_on_monday_and_sunday() -> None:
    monday = ranges(date(2026, 11, 30), today=date(2026, 11, 30))
    assert (monday.current_last, monday.previous_last, monday.partial) == (
        date(2026, 11, 30),
        date(2026, 11, 23),
        True,
    )
    sunday = ranges(date(2026, 11, 29), today=date(2026, 11, 29))
    assert sunday.partial and sunday.current_last == date(2026, 11, 29)  # Sunday is not over yet


# ---- explain ----


def test_split_adds_up_to_the_change_exactly() -> None:
    # 30 h × 120 = 3,600 → 24 h × 125 = 3,000; fuel 500 → 700
    previous, current = week("3600", 30, "500"), week("3000", 24, "700")
    result = explain(previous, current, {"fuel": Decimal(500)}, {"fuel": Decimal(700)})
    assert (result.status, result.missing, result.reason) == ("ok", None, None)
    assert result.net_profit_change == Decimal("-800.00")
    assert [c.kind for c in result.components] == ["hours", "expense", "revenue_per_hour"]  # by size
    assert effects(result.components) == {
        "hours": Decimal("-735.00"),  # -6 h × (120 + 125) / 2
        "fuel": Decimal("-200.00"),
        "revenue_per_hour": Decimal("135.00"),  # +5 × (30 + 24) / 2
    }
    hours, fuel, rate = result.components
    assert (hours.previous, hours.current) == (Decimal("30.00"), Decimal("24.00"))
    assert (rate.previous, rate.current) == (Decimal("120.00"), Decimal("125.00"))
    assert (fuel.category, fuel.previous, fuel.current) == ("fuel", Decimal("500.00"), Decimal("700.00"))


def test_rounding_goes_to_revenue_per_hour_so_the_sum_still_matches() -> None:
    previous, current = week("1000", 7), week("1001", 3, unlinked_hours="0.33")
    result = explain(previous, current, {}, {})
    assert sum(c.effect for c in result.components) == result.net_profit_change == Decimal("1.00")
    assert all(c.effect == c.effect.quantize(Decimal("0.01")) for c in result.components)


def test_zero_effects_are_left_out_and_categories_keep_their_order_on_ties() -> None:
    same = week("1000", 10, "300")
    result = explain(
        same,
        week("1000", 10, "300"),
        {"fuel": Decimal(100), "maintenance": Decimal(100), "other": Decimal(100)},
        {"fuel": Decimal(150), "maintenance": Decimal(50), "other": Decimal(100)},
    )
    assert [(c.category, c.effect) for c in result.components] == [
        ("fuel", Decimal("-50.00")),
        ("maintenance", Decimal("50.00")),
    ]
    assert result.net_profit_change == 0


def test_a_week_with_expenses_only_puts_the_revenue_change_on_hours() -> None:
    previous = week("0", 0, "200", incomes=0)  # no work, paid for a repair
    result = explain(previous, week("1500", 10), {"maintenance": Decimal(200)}, {})
    assert effects(result.components) == {"hours": Decimal("1500.00"), "maintenance": Decimal("200.00")}
    assert result.reason is None
    hours = result.components[0]
    assert (hours.previous, hours.current) == (Decimal("0.00"), Decimal("10.00"))


def test_revenue_without_hours_is_one_line_with_a_reason() -> None:
    previous, current = week("2000", 0), week("2600", 20)  # last week: income recorded without hours
    result = explain(previous, current, {}, {})
    assert result.reason == "no_working_hours"
    (line,) = result.components
    assert (line.kind, line.previous, line.current, line.effect) == (
        "revenue",
        Decimal("2000.00"),
        Decimal("2600.00"),
        Decimal("600.00"),
    )


def test_revenue_without_hours_and_no_change_still_gives_the_reason() -> None:
    result = explain(week("500", 0), week("500", 0), {}, {})
    assert (result.status, result.reason, result.components) == ("ok", "no_working_hours", ())


def test_expenses_only_in_both_weeks() -> None:
    result = explain(
        week("0", 0, "100", incomes=0),
        week("0", 0, "40", incomes=0),
        {"other": Decimal(100)},
        {"other": Decimal(40)},
    )
    assert (result.reason, effects(result.components)) == (None, {"other": Decimal("60.00")})


def test_a_week_without_records_explains_nothing() -> None:
    empty = Totals()
    assert explain(empty, week("900", 9), {}, {}).missing == "previous"
    assert explain(week("900", 9), empty, {}, {}).missing == "current"
    both = explain(empty, empty, {}, {})
    assert (both.status, both.missing, both.components, both.net_profit_change) == (
        "insufficient_data",
        "both",
        (),
        Decimal("0.00"),
    )
    last = explain(week("900", 9), empty, {}, {})
    assert last.status == "insufficient_data" and last.net_profit_change == Decimal("-900.00")


# ---- gaps ----


def flag(day: int, hour: int, linked: bool = False) -> SessionFlag:
    start = datetime(2026, 11, 23, tzinfo=BKK) + timedelta(days=day, hours=hour)
    return SessionFlag(uuid.uuid4(), start, start + timedelta(hours=2), linked)


def test_sessions_without_income_newest_first() -> None:
    r = ranges(date(2026, 12, 3), today=date(2026, 12, 3))  # 23–26 Nov and 30 Nov – 3 Dec
    late_night = flag(9, 23)  # Wed 2 Dec 23:00 Bangkok = 16:00 UTC, still Wednesday locally
    sessions = [
        flag(0, 10),  # Mon 23 Nov: no income
        flag(1, 10, linked=True),  # Tue: linked income
        flag(2, 10),  # Wed 25 Nov: unlinked income that day
        flag(4, 10),  # Fri 27 Nov: outside the compared days
        late_night,
    ]
    unlinked = {date(2026, 11, 25): UnlinkedDay(revenue=Decimal(300), income_count=1)}
    gaps = find_gaps(sessions, unlinked, r.days, BKK)
    assert gaps.sessions_without_income == (late_night, sessions[0])


def test_income_with_own_hours_also_counts_as_income_for_a_session() -> None:
    days = ranges(date(2026, 11, 23), today=date(2026, 12, 3)).days
    unlinked = {date(2026, 11, 23): UnlinkedDay(hours_income_count=1)}
    assert find_gaps([flag(0, 10)], unlinked, days, BKK).sessions_without_income == ()


def test_income_without_hours_only_on_days_without_any_hours() -> None:
    days = ranges(date(2026, 11, 23), today=date(2026, 12, 3)).days  # 16–29 Nov
    unlinked = {
        date(2026, 11, 23): UnlinkedDay(revenue=Decimal(500), income_count=2),  # session that day
        date(2026, 11, 24): UnlinkedDay(revenue=Decimal(400), income_count=1, hours_income_count=1),
        date(2026, 11, 26): UnlinkedDay(revenue=Decimal(300), income_count=1),  # counted
        date(2026, 11, 17): UnlinkedDay(revenue=Decimal(200), income_count=2),  # counted
        date(2026, 11, 30): UnlinkedDay(revenue=Decimal(100), income_count=1),  # outside
        date(2026, 11, 28): UnlinkedDay(expenses=Decimal(50), expense_count=1),  # expense only
    }
    gaps = find_gaps([flag(0, 10, linked=True)], unlinked, days, BKK)
    assert gaps.income_without_hours_count == 3
    assert gaps.income_without_hours_dates == (date(2026, 11, 17), date(2026, 11, 26))
