"""Monthly sales KPI budgets and hierarchical allocations."""
from alembic import op
import sqlalchemy as sa

revision = '0002_monthly_kpi'
down_revision = '0001_organization'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('kpi_plans',
        sa.Column('month', sa.Date(), primary_key=True),
        sa.Column('total', sa.BigInteger(), nullable=False),
        sa.Column('updated_by', sa.Text(), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint('total >= 0 AND total <= 1000000000000000', name='ck_kpi_total'),
        sa.CheckConstraint("extract(day from month) = 1", name='ck_kpi_month'))
    op.create_table('kpi_managers',
        sa.Column('month', sa.Date(), sa.ForeignKey('kpi_plans.month'), primary_key=True),
        sa.Column('manager_uid', sa.Text(), primary_key=True),
        sa.Column('manager_name', sa.Text(), nullable=False),
        sa.Column('region_id', sa.Text(), sa.ForeignKey('regions.id'), nullable=False),
        sa.Column('region_name', sa.Text(), nullable=False),
        sa.Column('amount', sa.BigInteger(), nullable=False),
        sa.Column('updated_by', sa.Text(), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.CheckConstraint('amount > 0 AND amount <= 1000000000000000', name='ck_kpi_manager_amount'))
    op.create_index('ix_kpi_managers_region', 'kpi_managers', ['region_id'])
    op.create_table('kpi_employees',
        sa.Column('month', sa.Date(), primary_key=True),
        sa.Column('manager_uid', sa.Text(), primary_key=True),
        sa.Column('employee_uid', sa.Text(), primary_key=True),
        sa.Column('employee_name', sa.Text(), nullable=False),
        sa.Column('store_id', sa.Text(), sa.ForeignKey('stores.id'), nullable=False),
        sa.Column('store_name', sa.Text(), nullable=False),
        sa.Column('amount', sa.BigInteger(), nullable=False),
        sa.Column('updated_by', sa.Text(), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.ForeignKeyConstraint(['month', 'manager_uid'], ['kpi_managers.month', 'kpi_managers.manager_uid']),
        sa.CheckConstraint('amount > 0 AND amount <= 1000000000000000', name='ck_kpi_employee_amount'))
    op.create_index('ix_kpi_employees_uid_month', 'kpi_employees', ['employee_uid', 'month'])
    op.create_index('ix_kpi_employees_store', 'kpi_employees', ['store_id'])


def downgrade():
    op.drop_table('kpi_employees')
    op.drop_table('kpi_managers')
    op.drop_table('kpi_plans')
