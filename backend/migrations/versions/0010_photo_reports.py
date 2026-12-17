"""Assigned photo reports, server drafts, immutable submissions and private inbox links."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision='0010_photo_reports'
down_revision='0009_manager_payroll'
branch_labels=None
depends_on=None


def upgrade():
    op.create_table('report_requests',
        sa.Column('id',sa.Text(),primary_key=True),
        sa.Column('request_key',sa.Text(),nullable=False),
        sa.Column('input',JSONB(),nullable=False),
        sa.Column('title',sa.Text(),nullable=False),
        sa.Column('instructions',sa.Text(),nullable=False),
        sa.Column('due_at',sa.DateTime(timezone=True),nullable=False),
        sa.Column('min_images',sa.Integer(),nullable=False),
        sa.Column('max_images',sa.Integer(),nullable=False),
        sa.Column('created_by',sa.Text(),nullable=False),
        sa.Column('created_by_name',sa.Text(),nullable=False),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.UniqueConstraint('created_by','request_key'),
        sa.CheckConstraint('min_images>=1 AND max_images<=5 AND min_images<=max_images'))
    op.create_index('ix_reports_due','report_requests',['due_at','id'])
    op.create_table('report_targets',
        sa.Column('report_id',sa.Text(),sa.ForeignKey('report_requests.id'),primary_key=True),
        sa.Column('employee_uid',sa.Text(),primary_key=True),
        sa.Column('employee_name',sa.Text(),nullable=False),
        sa.Column('store_id',sa.Text(),nullable=False),
        sa.Column('store_name',sa.Text(),nullable=False),
        sa.Column('region_id',sa.Text(),nullable=False),
        sa.Column('region_name',sa.Text(),nullable=False),
        sa.Column('last_submission_id',sa.Text()))
    op.create_index('ix_reports_employee','report_targets',['employee_uid','report_id'])
    op.create_table('report_drafts',
        sa.Column('report_id',sa.Text(),primary_key=True),sa.Column('employee_uid',sa.Text(),primary_key=True),
        sa.Column('content',sa.Text(),nullable=False,server_default=''),
        sa.Column('revision',sa.Integer(),nullable=False,server_default='0'),
        sa.Column('updated_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.ForeignKeyConstraint(['report_id','employee_uid'],['report_targets.report_id','report_targets.employee_uid']))
    op.create_table('report_submissions',
        sa.Column('id',sa.Text(),primary_key=True),sa.Column('report_id',sa.Text(),nullable=False),
        sa.Column('employee_uid',sa.Text(),nullable=False),sa.Column('employee_name',sa.Text(),nullable=False),
        sa.Column('store_id',sa.Text(),nullable=False),sa.Column('store_name',sa.Text(),nullable=False),
        sa.Column('region_id',sa.Text(),nullable=False),sa.Column('region_name',sa.Text(),nullable=False),
        sa.Column('request_key',sa.Text(),nullable=False),sa.Column('input',JSONB(),nullable=False),
        sa.Column('version',sa.Integer(),nullable=False),sa.Column('content',sa.Text(),nullable=False),
        sa.Column('status',sa.Text(),nullable=False,server_default='submitted'),
        sa.Column('submitted_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.ForeignKeyConstraint(['report_id','employee_uid'],['report_targets.report_id','report_targets.employee_uid']),
        sa.UniqueConstraint('report_id','employee_uid','version'),sa.UniqueConstraint('report_id','employee_uid','request_key'),
        sa.CheckConstraint("status IN ('submitted','needs_revision','accepted') AND version>0"))
    op.create_foreign_key('fk_report_last_submission','report_targets','report_submissions',['last_submission_id'],['id'])
    op.create_table('report_images',
        sa.Column('id',sa.Text(),primary_key=True),sa.Column('report_id',sa.Text(),nullable=False),
        sa.Column('employee_uid',sa.Text(),nullable=False),sa.Column('upload_key',sa.Text(),nullable=False),
        sa.Column('input_hash',sa.Text(),nullable=False),sa.Column('storage_key',sa.Text(),nullable=False,unique=True),
        sa.Column('submission_id',sa.Text(),sa.ForeignKey('report_submissions.id')),
        sa.Column('byte_size',sa.Integer(),nullable=False),sa.Column('width',sa.Integer(),nullable=False),sa.Column('height',sa.Integer(),nullable=False),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.ForeignKeyConstraint(['report_id','employee_uid'],['report_targets.report_id','report_targets.employee_uid']),
        sa.UniqueConstraint('report_id','employee_uid','upload_key'),
        sa.CheckConstraint('byte_size>0 AND byte_size<=5242880 AND width>0 AND height>0'))
    op.create_index('ix_report_images_owner','report_images',['report_id','employee_uid','submission_id'])
    op.create_table('report_reviews',
        sa.Column('id',sa.Text(),primary_key=True),sa.Column('submission_id',sa.Text(),sa.ForeignKey('report_submissions.id'),nullable=False),
        sa.Column('review_key',sa.Text(),nullable=False),sa.Column('actor_uid',sa.Text(),nullable=False),sa.Column('actor_name',sa.Text(),nullable=False),
        sa.Column('action',sa.Text(),nullable=False),sa.Column('note',sa.Text(),nullable=False),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.UniqueConstraint('submission_id','actor_uid','review_key'),
        sa.CheckConstraint("action IN ('accept','revise','comment')"))
    op.add_column('notifications',sa.Column('report_id',sa.Text(),sa.ForeignKey('report_requests.id',ondelete='CASCADE')))
    op.add_column('notifications',sa.Column('report_employee_uid',sa.Text()))
    op.drop_constraint('ck_notification_target','notifications',type_='check')
    op.create_check_constraint('ck_notification_target','notifications',
        "(kind='training' AND course_id IS NOT NULL AND request_id IS NULL AND report_id IS NULL AND report_employee_uid IS NULL) OR "
        "(kind='requestApproval' AND request_id IS NOT NULL AND course_id IS NULL AND report_id IS NULL AND report_employee_uid IS NULL) OR "
        "(kind IN ('reportAssigned','reportSubmitted','reportFeedback') AND report_id IS NOT NULL AND report_employee_uid IS NOT NULL AND course_id IS NULL AND request_id IS NULL)")


def downgrade():
    if op.get_bind().execute(sa.text('SELECT 1 FROM report_requests LIMIT 1')).first():
        raise RuntimeError('Report history and private image references must be preserved; export before downgrading.')
    op.drop_constraint('ck_notification_target','notifications',type_='check')
    op.drop_column('notifications','report_employee_uid')
    op.drop_column('notifications','report_id')
    op.create_check_constraint('ck_notification_target','notifications',
        "(kind='training' AND course_id IS NOT NULL AND request_id IS NULL) OR (kind='requestApproval' AND request_id IS NOT NULL AND course_id IS NULL)")
    op.drop_constraint('fk_report_last_submission','report_targets',type_='foreignkey')
    for table in ('report_reviews','report_images','report_submissions','report_drafts','report_targets','report_requests'):
        op.drop_table(table)
