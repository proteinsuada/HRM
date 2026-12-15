"""Create persistent organization and account assignments in PostgreSQL."""
from alembic import op
import sqlalchemy as sa

revision = '0001_organization'
down_revision = None
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('regions', sa.Column('id', sa.Text(), primary_key=True),
                    sa.Column('code', sa.Text(), nullable=False), sa.Column('name', sa.Text(), nullable=False))
    op.create_index('uq_regions_code_lower', 'regions', [sa.text('lower(code)')], unique=True)
    op.create_table('stores', sa.Column('id', sa.Text(), primary_key=True),
                    sa.Column('code', sa.Text(), nullable=False), sa.Column('name', sa.Text(), nullable=False),
                    sa.Column('address', sa.Text(), nullable=False),
                    sa.Column('region_id', sa.Text(), sa.ForeignKey('regions.id')))
    op.create_index('uq_stores_code_lower', 'stores', [sa.text('lower(code)')], unique=True)
    op.create_index('ix_stores_region_id', 'stores', ['region_id'])
    op.create_table('assignments', sa.Column('uid', sa.Text(), primary_key=True),
                    sa.Column('role', sa.Text(), nullable=False),
                    sa.Column('region_id', sa.Text(), sa.ForeignKey('regions.id')),
                    sa.Column('store_id', sa.Text(), sa.ForeignKey('stores.id')),
                    sa.CheckConstraint("role IN ('employee', 'regionalManager')", name='ck_assignment_role'),
                    sa.CheckConstraint("(role = 'employee' AND store_id IS NOT NULL AND region_id IS NULL) OR (role = 'regionalManager' AND region_id IS NOT NULL AND store_id IS NULL)", name='ck_assignment_scope'))
    op.create_index('ix_assignments_region_id', 'assignments', ['region_id'])
    op.create_index('ix_assignments_store_id', 'assignments', ['store_id'])


def downgrade():
    op.drop_table('assignments')
    op.drop_table('stores')
    op.drop_table('regions')
