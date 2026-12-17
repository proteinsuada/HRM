"""Encrypted face enrollment and durable, server-verified shift attendance."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision = '0014_gps_face_attendance'
down_revision = '0013_store_attendance_location'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('face_enrollments',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('uid', sa.Text(), nullable=False),
        sa.Column('name', sa.Text(), nullable=False),
        sa.Column('status', sa.Text(), nullable=False, server_default='pending'),
        sa.Column('features', sa.LargeBinary(), nullable=False),
        sa.Column('portrait', sa.LargeBinary(), nullable=False),
        sa.Column('model', sa.Text(), nullable=False),
        sa.Column('consent_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('reviewed_at', sa.DateTime(timezone=True)),
        sa.Column('reviewed_by', sa.Text()),
        sa.Column('review_note', sa.Text(), nullable=False, server_default=''),
        sa.CheckConstraint("status IN ('pending','approved','rejected','revoked')", name='ck_face_status'))
    op.create_index('uq_face_pending', 'face_enrollments', ['uid'], unique=True,
                    postgresql_where=sa.text("status='pending'"))
    op.create_index('uq_face_approved', 'face_enrollments', ['uid'], unique=True,
                    postgresql_where=sa.text("status='approved'"))
    op.create_table('face_capture_hashes', sa.Column('hash', sa.Text(), primary_key=True),
        sa.Column('uid', sa.Text(), nullable=False),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()))
    op.create_table('attendance_records',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('uid', sa.Text(), nullable=False),
        sa.Column('employee_name', sa.Text(), nullable=False),
        sa.Column('work_date', sa.Date(), nullable=False),
        sa.Column('store_id', sa.Text(), nullable=False),
        sa.Column('store_name', sa.Text(), nullable=False),
        sa.Column('region_id', sa.Text(), nullable=False),
        sa.Column('region_name', sa.Text(), nullable=False),
        sa.Column('shift_key', sa.Text(), nullable=False),
        sa.Column('shift_label', sa.Text(), nullable=False),
        sa.Column('starts_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('ends_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('source_request_id', sa.Text(), nullable=False),
        sa.Column('check_in', sa.DateTime(timezone=True)),
        sa.Column('check_out', sa.DateTime(timezone=True)),
        sa.UniqueConstraint('uid','work_date', name='uq_attendance_day'),
        sa.CheckConstraint('ends_at>starts_at', name='ck_attendance_shift'),
        sa.CheckConstraint('check_out IS NULL OR (check_in IS NOT NULL AND check_out>=check_in)', name='ck_attendance_order'))
    op.create_index('ix_attendance_region_date', 'attendance_records', ['region_id','work_date'])
    op.create_table('attendance_challenges',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('uid', sa.Text(), nullable=False),
        sa.Column('purpose', sa.Text(), nullable=False),
        sa.Column('poses', JSONB(), nullable=False),
        sa.Column('context', JSONB(), nullable=False),
        sa.Column('issued_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('used_at', sa.DateTime(timezone=True)),
        sa.Column('result', JSONB()),
        sa.Column('attempts', sa.Integer(), nullable=False, server_default='0'),
        sa.CheckConstraint("purpose IN ('enroll','in','out')", name='ck_attendance_challenge_purpose'))
    op.create_index('ix_challenge_owner_issued', 'attendance_challenges', ['uid','issued_at'])
    op.create_table('attendance_events',
        sa.Column('id', sa.Text(), primary_key=True),
        sa.Column('record_id', sa.Text(), sa.ForeignKey('attendance_records.id'), nullable=False),
        sa.Column('challenge_id', sa.Text(), sa.ForeignKey('attendance_challenges.id'), unique=True, nullable=False),
        sa.Column('action', sa.Text(), nullable=False),
        sa.Column('recorded_at', sa.DateTime(timezone=True), nullable=False, server_default=sa.func.now()),
        sa.Column('evidence', JSONB(), nullable=False),
        sa.CheckConstraint("action IN ('in','out')", name='ck_attendance_action'))


def downgrade():
    for table in ('attendance_events','attendance_challenges','attendance_records','face_capture_hashes','face_enrollments'):
        op.drop_table(table)
