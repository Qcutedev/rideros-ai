"""Fuel records: quantity filled (litres or kWh) and odometer reading (expense_records).

Both are optional and only allowed on `category = 'fuel'`; /vehicle/summary measures the
vehicle's real km per unit and fuel cost per km from them (docs/HANDOFF.md §4.25).

Revision ID: 0008
Revises: 0007
Create Date: 2026-12-03
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0008"
down_revision: str | None = "0007"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_TABLE = "expense_records"


def upgrade() -> None:
    op.add_column(_TABLE, sa.Column("quantity", sa.Numeric(7, 2), nullable=True))
    op.add_column(_TABLE, sa.Column("odometer_km", sa.Numeric(9, 1), nullable=True))
    op.create_check_constraint(
        op.f("ck_expense_records_quantity"), _TABLE, "quantity IS NULL OR quantity > 0"
    )
    op.create_check_constraint(
        op.f("ck_expense_records_odometer_km"), _TABLE, "odometer_km IS NULL OR odometer_km >= 0"
    )
    op.create_check_constraint(
        op.f("ck_expense_records_fuel_fields_only_for_fuel"),
        _TABLE,
        "category = 'fuel' OR (quantity IS NULL AND odometer_km IS NULL)",
    )


def downgrade() -> None:
    for name in ("fuel_fields_only_for_fuel", "odometer_km", "quantity"):
        op.drop_constraint(op.f(f"ck_expense_records_{name}"), _TABLE, type_="check")
    op.drop_column(_TABLE, "odometer_km")
    op.drop_column(_TABLE, "quantity")
