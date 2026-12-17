"""Office grants, versioned manager schedules and separate punch locations."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision = '0015_manager_attendance'
down_revision = '0014_gps_face_attendance'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('attendance_offices',
        sa.Column('id',sa.Text(),primary_key=True),
        sa.Column('code',sa.Text(),nullable=False,unique=True),
        sa.Column('name',sa.Text(),nullable=False),
        sa.Column('address',sa.Text(),nullable=False),
        sa.Column('latitude',sa.Double(),nullable=False),
        sa.Column('longitude',sa.Double(),nullable=False),
        sa.Column('attendance_radius_meters',sa.Integer(),nullable=False,server_default='100'),
        sa.Column('enabled',sa.Boolean(),nullable=False,server_default=sa.true()),
        sa.Column('revision',sa.Integer(),nullable=False,server_default='1'),
        sa.Column('updated_by',sa.Text(),nullable=False),
        sa.Column('updated_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.CheckConstraint('latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180',name='ck_office_coordinates'),
        sa.CheckConstraint('attendance_radius_meters BETWEEN 1 AND 1000',name='ck_office_radius'))
    op.create_table('attendance_office_grants',
        sa.Column('office_id',sa.Text(),sa.ForeignKey('attendance_offices.id',ondelete='CASCADE'),primary_key=True),
        sa.Column('uid',sa.Text(),sa.ForeignKey('assignments.uid',ondelete='CASCADE'),primary_key=True))
    op.create_table('manager_work_schedules',
        sa.Column('id',sa.Text(),primary_key=True),
        sa.Column('uid',sa.Text(),nullable=False),
        sa.Column('effective_from',sa.Date(),nullable=False),
        sa.Column('weekdays',JSONB(),nullable=False),
        sa.Column('start_minutes',sa.Integer(),nullable=False),
        sa.Column('end_minutes',sa.Integer(),nullable=False),
        sa.Column('label',sa.Text(),nullable=False),
        sa.Column('created_by',sa.Text(),nullable=False),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.CheckConstraint('start_minutes BETWEEN 0 AND 1439 AND end_minutes BETWEEN 0 AND 1439 AND start_minutes<>end_minutes',name='ck_manager_schedule_hours'))
    op.create_index('ix_manager_schedule_date','manager_work_schedules',['uid','effective_from','created_at'])
    op.create_table('manager_day_shifts',
        sa.Column('id',sa.Text(),primary_key=True),
        sa.Column('uid',sa.Text(),nullable=False),
        sa.Column('work_date',sa.Date(),nullable=False),
        sa.Column('is_day_off',sa.Boolean(),nullable=False),
        sa.Column('start_minutes',sa.Integer()),
        sa.Column('end_minutes',sa.Integer()),
        sa.Column('label',sa.Text(),nullable=False),
        sa.Column('revision',sa.Integer(),nullable=False,server_default='1'),
        sa.Column('updated_by',sa.Text(),nullable=False),
        sa.Column('updated_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.UniqueConstraint('uid','work_date',name='uq_manager_day_shift'),
        sa.CheckConstraint('(is_day_off AND start_minutes IS NULL AND end_minutes IS NULL) OR '
            '(NOT is_day_off AND start_minutes IS NOT NULL AND end_minutes IS NOT NULL AND '
            'start_minutes BETWEEN 0 AND 1439 AND end_minutes BETWEEN 0 AND 1439 AND start_minutes<>end_minutes)',name='ck_manager_day_hours'))
    op.add_column('attendance_records',sa.Column('subject_role',sa.Text(),nullable=False,server_default='employee'))
    op.add_column('attendance_records',sa.Column('check_in_location',JSONB()))
    op.add_column('attendance_records',sa.Column('check_out_location',JSONB()))
    op.create_check_constraint('ck_attendance_subject_role','attendance_records',"subject_role IN ('employee','regionalManager')")
    # Historical names/coordinates come from saved evidence, not today's store.
    op.execute('''UPDATE attendance_records r SET check_in_location=jsonb_build_object(
        'key','store:'||r.store_id,'id',r.store_id,'kind','store','name',r.store_name,
        'latitude',e.evidence->'store_latitude','longitude',e.evidence->'store_longitude',
        'attendance_radius_meters',e.evidence->'radius_meters')
        FROM attendance_events e WHERE e.record_id=r.id AND e.action='in' ''')
    op.execute('''UPDATE attendance_records r SET check_out_location=jsonb_build_object(
        'key','store:'||r.store_id,'id',r.store_id,'kind','store','name',r.store_name,
        'latitude',e.evidence->'store_latitude','longitude',e.evidence->'store_longitude',
        'attendance_radius_meters',e.evidence->'radius_meters')
        FROM attendance_events e WHERE e.record_id=r.id AND e.action='out' ''')


def downgrade():
    op.drop_constraint('ck_attendance_subject_role','attendance_records',type_='check')
    for column in ('check_out_location','check_in_location','subject_role'):
        op.drop_column('attendance_records',column)
    for table in ('manager_day_shifts','manager_work_schedules','attendance_office_grants','attendance_offices'):
        op.drop_table(table)
