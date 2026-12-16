"""Versioned monthly salary policies, employee tenure and immutable salary statements."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision = '0008_payroll'
down_revision = '0007_order_confirmations'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('training_courses', sa.Column('ends_at', sa.DateTime(timezone=True)))
    op.create_check_constraint('ck_training_end', 'training_courses', 'ends_at IS NULL OR scheduled_at IS NULL OR ends_at >= scheduled_at')
    op.create_table('payroll_profiles',
        sa.Column('uid', sa.Text(), primary_key=True),
        sa.Column('started_on', sa.Date(), nullable=False),
        sa.Column('version', sa.Integer(), nullable=False),
        sa.Column('updated_by', sa.Text(), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()))
    op.create_table('payroll_policies',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('month', sa.Date(), nullable=False),
        sa.Column('version', sa.Integer(), nullable=False),
        sa.Column('settings', JSONB(), nullable=False),
        sa.Column('created_by', sa.Text(), nullable=False),
        sa.Column('created_by_name', sa.Text(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint('month', 'version'),
        sa.CheckConstraint('EXTRACT(DAY FROM month)=1 AND version>0'))
    op.create_table('payroll_statements',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('month', sa.Date(), nullable=False),
        sa.Column('employee_uid', sa.Text(), nullable=False),
        sa.Column('version', sa.Integer(), nullable=False),
        sa.Column('snapshot', JSONB(), nullable=False),
        sa.Column('closed_by', sa.Text(), nullable=False),
        sa.Column('closed_by_name', sa.Text(), nullable=False),
        sa.Column('closed_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('revoked_by', sa.Text()),
        sa.Column('revoked_at', sa.DateTime(timezone=True)),
        sa.Column('revoke_reason', sa.Text()),
        sa.UniqueConstraint('month', 'employee_uid', 'version'))
    op.create_index('uq_payroll_current', 'payroll_statements', ['month','employee_uid'], unique=True,
                    postgresql_where=sa.text('revoked_at IS NULL'))
    op.create_table('payroll_events',
        sa.Column('id', sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column('event', sa.Text(), nullable=False),
        sa.Column('actor_uid', sa.Text(), nullable=False),
        sa.Column('details', JSONB(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()))


def downgrade():
    for table in ('payroll_events','payroll_statements','payroll_policies','payroll_profiles'):
        op.drop_table(table)
    op.drop_constraint('ck_training_end','training_courses',type_='check')
    op.drop_column('training_courses','ends_at')
