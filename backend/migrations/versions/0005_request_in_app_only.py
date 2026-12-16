"""Cancel pending request pushes while preserving inbox notifications and training pushes."""
from alembic import op

revision = '0005_request_in_app_only'
down_revision = '0004_employee_requests'
branch_labels = None
depends_on = None


def upgrade():
    op.execute("""UPDATE push_deliveries d SET finished=true FROM notifications n
        WHERE d.notification_id=n.id AND n.kind='requestApproval' AND NOT d.finished""")


def downgrade():
    # Cancelled notifications must not be re-sent by a rollback.
    pass
