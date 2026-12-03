"""Vehicle data access: the rider's fuel records. Every query is scoped by `user_id`."""

import uuid
from datetime import date
from decimal import Decimal

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.modules.profit.models import ExpenseRecord
from app.modules.vehicle.calculator import FuelRow

_FUEL = ExpenseRecord.category == "fuel"


async def fuel_rows(session: AsyncSession, user_id: uuid.UUID, first: date, last: date) -> list[FuelRow]:
    """Fuel records dated [first, last] in the order they happened: date, then the order logged."""
    stmt = (
        select(
            ExpenseRecord.occurred_on, ExpenseRecord.amount, ExpenseRecord.quantity, ExpenseRecord.odometer_km
        )
        .where(ExpenseRecord.user_id == user_id, _FUEL, ExpenseRecord.occurred_on.between(first, last))
        .order_by(ExpenseRecord.occurred_on, ExpenseRecord.created_at, ExpenseRecord.id)
    )
    return [FuelRow(d, a, q, o) for d, a, q, o in await session.execute(stmt)]


async def latest_odometer(session: AsyncSession, user_id: uuid.UUID) -> tuple[date, Decimal] | None:
    stmt = (
        select(ExpenseRecord.occurred_on, ExpenseRecord.odometer_km)
        .where(ExpenseRecord.user_id == user_id, ExpenseRecord.odometer_km.is_not(None))
        .order_by(ExpenseRecord.occurred_on.desc(), ExpenseRecord.odometer_km.desc())
        .limit(1)
    )
    row = (await session.execute(stmt)).one_or_none()
    return None if row is None else (row[0], row[1])
