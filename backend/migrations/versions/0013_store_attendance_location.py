"""Store attendance coordinates without inventing locations for existing stores."""
from alembic import op
import sqlalchemy as sa

revision = '0013_store_attendance_location'
down_revision = '0012_employee_identifiers'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('stores', sa.Column('latitude', sa.Double(), nullable=True))
    op.add_column('stores', sa.Column('longitude', sa.Double(), nullable=True))
    op.add_column('stores', sa.Column('attendance_radius_meters', sa.Integer(),
                                    nullable=False, server_default='100'))
    op.create_check_constraint('ck_store_coordinates_pair', 'stores',
        '(latitude IS NULL AND longitude IS NULL) OR '
        '(latitude IS NOT NULL AND longitude IS NOT NULL)')
    op.create_check_constraint('ck_store_latitude', 'stores', 'latitude BETWEEN -90 AND 90')
    op.create_check_constraint('ck_store_longitude', 'stores', 'longitude BETWEEN -180 AND 180')
    op.create_check_constraint('ck_store_attendance_radius', 'stores',
                               'attendance_radius_meters BETWEEN 1 AND 1000')


def downgrade():
    for constraint in ('ck_store_attendance_radius', 'ck_store_longitude',
                       'ck_store_latitude', 'ck_store_coordinates_pair'):
        op.drop_constraint(constraint, 'stores', type_='check')
    for column in ('attendance_radius_meters', 'longitude', 'latitude'):
        op.drop_column('stores', column)
