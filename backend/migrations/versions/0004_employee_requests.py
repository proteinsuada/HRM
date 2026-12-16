"""Persist employee requests and notify their regional approvers."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision = '0004_employee_requests'
down_revision = '0003_training'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('employee_requests',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('submission_key', sa.Text(), nullable=False),
        sa.Column('owner_id', sa.Text(), nullable=False),
        sa.Column('owner_name', sa.Text(), nullable=False),
        sa.Column('owner_role', sa.Text(), nullable=False),
        sa.Column('region_id', sa.Text(), nullable=False),
        sa.Column('region_name', sa.Text(), nullable=False),
        sa.Column('store_id', sa.Text(), nullable=False),
        sa.Column('store_name', sa.Text(), nullable=False),
        sa.Column('kind', sa.Text(), nullable=False),
        sa.Column('draft', JSONB(), nullable=False),
        sa.Column('status', sa.Text(), nullable=False, server_default='pending'),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('reviewed_by_uid', sa.Text()),
        sa.Column('reviewed_by', sa.Text()),
        sa.Column('reviewed_at', sa.DateTime(timezone=True)),
        sa.Column('review_note', sa.Text()),
        sa.UniqueConstraint('owner_id', 'submission_key', name='uq_request_submission'),
        sa.CheckConstraint("status IN ('pending','approved','rejected')", name='ck_request_status'),
        sa.CheckConstraint("kind IN ('shiftRegistration','leave','shiftChange','attendanceCorrection','overtime')", name='ck_request_kind'))
    op.create_index('ix_requests_owner_created', 'employee_requests', ['owner_id','created_at','id'])
    op.create_index('ix_requests_region_status', 'employee_requests', ['region_id','status','created_at'])
    op.alter_column('notifications','course_id',existing_type=sa.Text(),nullable=True)
    op.add_column('notifications',sa.Column('kind',sa.Text(),nullable=False,server_default='training'))
    op.add_column('notifications',sa.Column('request_id',sa.Text(),sa.ForeignKey('employee_requests.id',ondelete='CASCADE')))
    op.create_unique_constraint('uq_notification_request','notifications',['uid','request_id'])
    op.create_check_constraint('ck_notification_target','notifications',
        "(kind='training' AND course_id IS NOT NULL AND request_id IS NULL) OR "
        "(kind='requestApproval' AND request_id IS NOT NULL AND course_id IS NULL)")


def downgrade():
    op.execute("DELETE FROM notifications WHERE kind='requestApproval'")
    op.drop_constraint('ck_notification_target','notifications',type_='check')
    op.drop_constraint('uq_notification_request','notifications',type_='unique')
    op.drop_column('notifications','request_id')
    op.drop_column('notifications','kind')
    op.alter_column('notifications','course_id',existing_type=sa.Text(),nullable=False)
    op.drop_table('employee_requests')
