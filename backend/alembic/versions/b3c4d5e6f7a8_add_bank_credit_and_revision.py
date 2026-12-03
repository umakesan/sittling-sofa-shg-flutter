"""Store monthly bank credits and entry revisions."""

import sqlalchemy as sa
from alembic import op

revision = "b3c4d5e6f7a8"
down_revision = "a2b3c4d5e6f7"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "month_entries",
        sa.Column("bank_interest_received", sa.Numeric(12, 2), server_default="0", nullable=False),
    )
    op.add_column(
        "month_entries",
        sa.Column("revision", sa.Integer(), server_default="1", nullable=False),
    )


def downgrade():
    op.drop_column("month_entries", "revision")
    op.drop_column("month_entries", "bank_interest_received")
