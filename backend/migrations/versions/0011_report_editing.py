"""Editable report drafts reuse immutable photos and retain every submitted version."""
from alembic import op
import sqlalchemy as sa

revision='0011_report_editing'
down_revision='0010_photo_reports'
branch_labels=None
depends_on=None


def upgrade():
    op.add_column('report_drafts',sa.Column('base_submission_id',sa.Text(),sa.ForeignKey('report_submissions.id')))
    op.create_table('report_submission_images',
        sa.Column('submission_id',sa.Text(),sa.ForeignKey('report_submissions.id'),primary_key=True),
        sa.Column('image_id',sa.Text(),sa.ForeignKey('report_images.id'),primary_key=True),
        sa.Column('position',sa.Integer(),nullable=False),
        sa.UniqueConstraint('submission_id','position'),sa.CheckConstraint('position>=0'))
    op.create_index('ix_report_submission_image','report_submission_images',['image_id'])
    op.create_table('report_draft_images',
        sa.Column('report_id',sa.Text(),primary_key=True),sa.Column('employee_uid',sa.Text(),primary_key=True),
        sa.Column('image_id',sa.Text(),sa.ForeignKey('report_images.id'),primary_key=True),
        sa.ForeignKeyConstraint(['report_id','employee_uid'],['report_drafts.report_id','report_drafts.employee_uid']))
    op.execute('''INSERT INTO report_submission_images(submission_id,image_id,position)
        SELECT submission_id,id,row_number() OVER(PARTITION BY submission_id ORDER BY created_at,id)-1
        FROM report_images WHERE submission_id IS NOT NULL''')
    # Preserve revision drafts already in progress before upgrading.
    op.execute('''UPDATE report_drafts d SET base_submission_id=t.last_submission_id FROM report_targets t
        WHERE d.report_id=t.report_id AND d.employee_uid=t.employee_uid AND t.last_submission_id IS NOT NULL
        AND (d.content<>'' OR EXISTS(SELECT 1 FROM report_images i WHERE i.report_id=d.report_id
            AND i.employee_uid=d.employee_uid AND i.submission_id IS NULL))''')


def downgrade():
    if op.get_bind().execute(sa.text('''SELECT 1 FROM report_submission_images s JOIN report_images i ON i.id=s.image_id
        WHERE s.submission_id<>i.submission_id UNION ALL
        SELECT 1 FROM report_drafts WHERE base_submission_id IS NOT NULL LIMIT 1''')).first():
        raise RuntimeError('Edited report history and drafts must be preserved; export before downgrading.')
    op.drop_table('report_draft_images')
    op.drop_table('report_submission_images')
    op.drop_column('report_drafts','base_submission_id')
