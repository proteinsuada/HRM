"""Independent, versioned salary settings for regional managers."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision = '0009_manager_payroll'
down_revision = '0008_payroll'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('manager_payroll_policies',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('month', sa.Date(), nullable=False),
        sa.Column('version', sa.Integer(), nullable=False),
        sa.Column('settings', JSONB(), nullable=False),
        sa.Column('created_by', sa.Text(), nullable=False),
        sa.Column('created_by_name', sa.Text(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint('month', 'version'),
        sa.CheckConstraint('EXTRACT(DAY FROM month)=1 AND version>0'))


def downgrade():
    if op.get_bind().execute(sa.text('SELECT 1 FROM manager_payroll_policies LIMIT 1')).first():
        raise RuntimeError('Manager salary policies must be preserved; downgrade would discard financial configuration.')
    op.drop_table('manager_payroll_policies')
