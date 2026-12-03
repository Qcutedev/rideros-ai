"""Why net profit changed against the week before (`GET /profit/weekly-change`). Pure: no I/O.

1. Weeks are ISO weeks (Monday–Sunday) in the rider's time zone, with the same totals as
   `/profit/summary`. While a week is still running it is compared up to today with the same days
   of the week before (Monday–Wednesday against Monday–Wednesday), never with a whole week.
2. The change in net profit is split into amounts of money that add up to it exactly:
     revenue change = hours effect + revenue-per-hour effect
       hours effect            = (H1 - H0) × (r0 + r1) / 2
       revenue-per-hour effect = (r1 - r0) × (H0 + H1) / 2
     expense effect of a category = -(E1 - E0)
   H = working hours, r = revenue / H. Revenue per hour, not net profit per hour, because the
   expenses already have their own lines; net profit per hour would count them twice. A week with
   neither revenue nor hours (expenses only) takes the other week's revenue per hour, so its whole
   revenue change is hours. A week with revenue but no hours has no revenue per hour: the revenue
   change is then one line and `reason` says why.
3. Both weeks need at least one record; otherwise nothing is explained (`insufficient_data`).
4. Gaps that make the figures wrong are listed whatever the status:
   - a work session without income: none linked to it and none unlinked on its local start date
     (its hours lower revenue per hour; most often the income was never recorded);
   - unlinked income without `working_hours` on a date without any work session or any income
     with `working_hours` (revenue without hours raises revenue per hour).
"""

import uuid
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal
from typing import Literal
from zoneinfo import ZoneInfo

from app.modules.profit import calculator as calc
from app.modules.profit.heatmap import UnlinkedDay
from app.modules.profit.models import EXPENSE_CATEGORIES

MAX_LISTED_SESSIONS = 20

type Kind = Literal["hours", "revenue_per_hour", "revenue", "expense"]
type Missing = Literal["previous", "current", "both"]

_CENT = Decimal("0.01")
_KIND_ORDER: dict[str, int] = {"hours": 0, "revenue_per_hour": 1, "revenue": 2, "expense": 3}


@dataclass(frozen=True, slots=True)
class Ranges:
    current_first: date
    current_last: date  # inclusive
    previous_first: date
    previous_last: date  # inclusive
    partial: bool  # the current week is still running: both ranges end on its weekday of today

    @property
    def days(self) -> frozenset[date]:
        n = (self.current_last - self.current_first).days + 1
        return frozenset(
            d + timedelta(days=i) for d in (self.current_first, self.previous_first) for i in range(n)
        )


def ranges(on: date, today: date) -> Ranges:
    """The week of `on` and the same days of the week before."""
    first, last = calc.bucket_range(on, "week")
    partial = first <= today <= last
    if partial:
        last = today
    previous_first = first - timedelta(days=7)
    return Ranges(first, last, previous_first, last - timedelta(days=7), partial)


@dataclass(frozen=True, slots=True)
class Component:
    kind: Kind
    category: str | None
    previous: Decimal | None  # hours for `hours`, money otherwise; None = no revenue per hour
    current: Decimal | None
    effect: Decimal  # on net profit, 0.01


@dataclass(frozen=True, slots=True)
class Explanation:
    status: Literal["ok", "insufficient_data"]
    missing: Missing | None
    reason: Literal["no_working_hours"] | None
    net_profit_change: Decimal
    components: tuple[Component, ...]  # largest effect first; none with a zero effect


def _round(value: Decimal) -> Decimal:
    return value.quantize(_CENT, rounding=ROUND_HALF_UP)


def _has_records(t: calc.Totals) -> bool:
    return t.income_count + t.expense_count + t.work_session_count > 0


def _revenue_components(
    previous: calc.Totals, current: calc.Totals, m0: calc.Metrics, m1: calc.Metrics
) -> tuple[list[Component], bool]:
    """(hours / revenue-per-hour or one revenue line, whether revenue could not be split)."""
    r0_raw, r1_raw = previous.revenue, current.revenue
    change = r1_raw - r0_raw
    h0, h1 = calc.exact_hours(previous), calc.exact_hours(current)
    unsplittable = (h0 == 0 and r0_raw != 0) or (h1 == 0 and r1_raw != 0) or (h0 == 0 and h1 == 0)
    if unsplittable:
        if change == 0:
            return [], r0_raw != 0 or r1_raw != 0
        line = Component("revenue", None, m0.total_revenue, m1.total_revenue, _round(change))
        return [line], True
    rate0 = r0_raw / h0 if h0 > 0 else None
    rate1 = r1_raw / h1 if h1 > 0 else None
    rate0 = rate1 if rate0 is None else rate0
    rate1 = rate0 if rate1 is None else rate1
    assert rate0 is not None and rate1 is not None  # at least one week has hours
    hours_effect = _round((h1 - h0) * (rate0 + rate1) / 2)
    rate_effect = change - hours_effect  # takes the rounding: the lines add up to the change exactly
    return [
        Component("hours", None, m0.working_hours, m1.working_hours, hours_effect),
        Component("revenue_per_hour", None, m0.revenue_per_hour, m1.revenue_per_hour, rate_effect),
    ], False


def explain(
    previous: calc.Totals,
    current: calc.Totals,
    previous_expenses: dict[str, Decimal],
    current_expenses: dict[str, Decimal],
) -> Explanation:
    """`*_expenses`: amount per expense category of the week (missing = 0)."""
    m0, m1 = calc.compute_metrics(previous), calc.compute_metrics(current)
    net_change = m1.net_profit - m0.net_profit
    has0, has1 = _has_records(previous), _has_records(current)
    if not (has0 and has1):
        missing: Missing = "both" if not (has0 or has1) else "previous" if not has0 else "current"
        return Explanation("insufficient_data", missing, None, net_change, ())

    lines, unsplit = _revenue_components(previous, current, m0, m1)
    for category in EXPENSE_CATEGORIES:
        e0, e1 = previous_expenses.get(category, Decimal(0)), current_expenses.get(category, Decimal(0))
        lines.append(Component("expense", category, _round(e0), _round(e1), _round(e0 - e1)))
    kept = sorted(
        (c for c in lines if c.effect != 0),
        key=lambda c: (
            -abs(c.effect),
            _KIND_ORDER[c.kind],
            EXPENSE_CATEGORIES.index(c.category) if c.category else 0,
        ),
    )
    return Explanation("ok", None, "no_working_hours" if unsplit else None, net_change, tuple(kept))


# ---- gaps in the records ----


@dataclass(frozen=True, slots=True)
class SessionFlag:
    id: uuid.UUID
    started_at: datetime
    ended_at: datetime
    has_linked_income: bool


@dataclass(frozen=True, slots=True)
class Gaps:
    sessions_without_income: tuple[SessionFlag, ...]  # newest first, all of them
    income_without_hours_count: int
    income_without_hours_dates: tuple[date, ...]  # ascending


def find_gaps(
    sessions: Iterable[SessionFlag], unlinked: dict[date, UnlinkedDay], days: frozenset[date], zone: ZoneInfo
) -> Gaps:
    """Gaps on `days` (local dates). `unlinked`: income and expenses linked to no session, per date."""
    in_days = [(s, s.started_at.astimezone(zone).date()) for s in sessions]
    in_days = [(s, d) for s, d in in_days if d in days]
    session_days = {d for _, d in in_days}
    paid_days = {d for d, u in unlinked.items() if u.income_count + u.hours_income_count > 0}
    unpaid = sorted(
        (s for s, d in in_days if not s.has_linked_income and d not in paid_days),
        key=lambda s: (s.started_at, s.id),
        reverse=True,
    )
    untimed = sorted(
        (d, u.income_count)
        for d, u in unlinked.items()
        if d in days and u.income_count > 0 and u.hours_income_count == 0 and d not in session_days
    )
    return Gaps(
        sessions_without_income=tuple(unpaid),
        income_without_hours_count=sum(n for _, n in untimed),
        income_without_hours_dates=tuple(d for d, _ in untimed),
    )
