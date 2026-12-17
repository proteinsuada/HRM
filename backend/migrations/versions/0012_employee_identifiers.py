"""Permanent employee identifiers, generated independently of login and placement."""
from alembic import op
import sqlalchemy as sa

revision='0012_employee_identifiers'
down_revision='0011_report_editing'
branch_labels=None
depends_on=None


def upgrade():
    op.create_table('employee_identifiers',
        sa.Column('uid',sa.Text(),primary_key=True),
        sa.Column('employee_number',sa.BigInteger(),sa.Identity(always=True),nullable=False,unique=True),
        sa.Column('code',sa.Text(),sa.Computed("'NV' || CASE WHEN employee_number<1000000 THEN lpad(employee_number::text,6,'0') ELSE employee_number::text END",persisted=True),nullable=False,unique=True),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.CheckConstraint('employee_number>0'))
    op.execute("INSERT INTO employee_identifiers(uid) SELECT uid FROM assignments WHERE role IN ('employee','regionalManager') ORDER BY uid")


def downgrade():
    op.drop_table('employee_identifiers')
