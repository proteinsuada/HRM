"""Training attendance, persistent notifications and push delivery outbox."""
from alembic import op
import sqlalchemy as sa

revision = '0003_training'
down_revision = '0002_monthly_kpi'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('training_courses',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('request_id', sa.Text(), nullable=False),
        sa.Column('title', sa.Text(), nullable=False),
        sa.Column('description', sa.Text(), nullable=False),
        sa.Column('scheduled_at', sa.DateTime(timezone=True)),
        sa.Column('location', sa.Text(), nullable=False),
        sa.Column('trainer', sa.Text(), nullable=False),
        sa.Column('created_by', sa.Text(), nullable=False),
        sa.Column('created_by_name', sa.Text(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.UniqueConstraint('created_by', 'request_id'))
    op.create_index('ix_training_created', 'training_courses', ['created_at', 'id'])
    op.create_table('training_attendance',
        sa.Column('course_id', sa.Text(), sa.ForeignKey('training_courses.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('employee_uid', sa.Text(), primary_key=True),
        # Snapshots deliberately have no organization FK: history survives staff/store deletion.
        sa.Column('employee_name', sa.Text(), nullable=False),
        sa.Column('region_id', sa.Text(), nullable=False),
        sa.Column('region_name', sa.Text(), nullable=False),
        sa.Column('store_id', sa.Text(), nullable=False),
        sa.Column('store_name', sa.Text(), nullable=False),
        sa.Column('attended', sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column('confirmed_by', sa.Text()),
        sa.Column('confirmed_by_name', sa.Text()),
        sa.Column('confirmed_at', sa.DateTime(timezone=True)))
    op.create_table('training_attendance_events',
        sa.Column('id', sa.BigInteger(), primary_key=True, autoincrement=True),
        sa.Column('course_id', sa.Text(), sa.ForeignKey('training_courses.id', ondelete='CASCADE'), nullable=False),
        sa.Column('employee_uid', sa.Text(), nullable=False),
        sa.Column('attended', sa.Boolean(), nullable=False),
        sa.Column('actor_uid', sa.Text(), nullable=False),
        sa.Column('actor_name', sa.Text(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()))
    op.create_table('notifications',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('uid', sa.Text(), nullable=False),
        sa.Column('course_id', sa.Text(), sa.ForeignKey('training_courses.id', ondelete='CASCADE'), nullable=False),
        sa.Column('title', sa.Text(), nullable=False),
        sa.Column('body', sa.Text(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('read_at', sa.DateTime(timezone=True)),
        sa.UniqueConstraint('uid', 'course_id'))
    op.create_index('ix_notifications_uid_created', 'notifications', ['uid', 'created_at', 'id'])
    op.create_table('push_devices',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('uid', sa.Text(), nullable=False),
        sa.Column('token', sa.Text(), nullable=False),
        sa.Column('platform', sa.Text(), nullable=False),
        sa.Column('updated_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()))
    op.create_index('ix_push_devices_uid', 'push_devices', ['uid'])
    op.create_table('push_deliveries',
        sa.Column('notification_id', sa.Text(), sa.ForeignKey('notifications.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('device_id', sa.Text(), sa.ForeignKey('push_devices.id', ondelete='CASCADE'), primary_key=True),
        sa.Column('attempts', sa.Integer(), nullable=False, server_default='0'),
        sa.Column('next_attempt_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('delivered_at', sa.DateTime(timezone=True)),
        sa.Column('finished', sa.Boolean(), nullable=False, server_default=sa.false()))
    op.create_index('ix_push_pending', 'push_deliveries', ['finished', 'next_attempt_at'])


def downgrade():
    for table in ('push_deliveries', 'push_devices', 'notifications', 'training_attendance_events',
                  'training_attendance', 'training_courses'):
        op.drop_table(table)
