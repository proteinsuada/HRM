"""Confirm individual orders or an employee's pending orders without closing a month."""
from alembic import op
import sqlalchemy as sa

revision = '0007_order_confirmations'
down_revision = '0006_sales_revenue'
branch_labels = None
depends_on = None


def upgrade():
    op.add_column('sales_orders',sa.Column('confirmation_id',sa.Text()))
    op.create_foreign_key('fk_sale_confirmation','sales_orders','revenue_closures',['confirmation_id'],['id'])
    op.add_column('revenue_closures',sa.Column('kind',sa.Text(),nullable=False,server_default='legacy'))
    op.add_column('revenue_closures',sa.Column('subject_employee_uid',sa.Text()))
    op.create_check_constraint('ck_revenue_confirmation_kind','revenue_closures',"kind IN ('legacy','order','employee','store')")
    op.create_table('revenue_confirmation_orders',
        sa.Column('closure_id',sa.Text(),sa.ForeignKey('revenue_closures.id'),primary_key=True),
        sa.Column('order_id',sa.Text(),sa.ForeignKey('sales_orders.id'),primary_key=True),
        sa.Column('amount',sa.BigInteger(),nullable=False))
    op.create_index('ix_sales_store_month','sales_orders',['store_id','month','status'])
    op.create_index('ix_sale_confirmation','sales_orders',['confirmation_id'])
    # Preserve exactly the orders covered by each previously valid monthly close.
    op.execute("""UPDATE sales_orders o SET confirmation_id=p.current_close_id FROM sales_periods p
        WHERE o.month=p.month AND o.store_id=p.store_id AND o.status='active' AND p.status='confirmed'""")
    op.execute("""INSERT INTO revenue_confirmation_orders(closure_id,order_id,amount)
        SELECT confirmation_id,id,total FROM sales_orders WHERE confirmation_id IS NOT NULL""")


def downgrade():
    bind=op.get_bind()
    if bind.execute(sa.text("""SELECT 1 FROM revenue_closures WHERE kind<>'legacy'
        UNION ALL SELECT 1 FROM sales_orders o JOIN sales_periods p ON p.month=o.month AND p.store_id=o.store_id
        WHERE p.status='confirmed' AND o.status='active' AND o.confirmation_id IS NULL LIMIT 1""")).first():
        raise RuntimeError('Partial revenue confirmations cannot be represented by the old monthly-close model.')
    op.drop_index('ix_sale_confirmation','sales_orders')
    op.drop_index('ix_sales_store_month','sales_orders')
    op.drop_table('revenue_confirmation_orders')
    op.drop_constraint('fk_sale_confirmation','sales_orders',type_='foreignkey')
    op.drop_column('sales_orders','confirmation_id')
    op.drop_constraint('ck_revenue_confirmation_kind','revenue_closures',type_='check')
    op.drop_column('revenue_closures','subject_employee_uid')
    op.drop_column('revenue_closures','kind')
