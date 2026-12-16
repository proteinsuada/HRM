"""Product catalog, sales ledger and immutable monthly revenue confirmations."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.postgresql import JSONB

revision = '0006_sales_revenue'
down_revision = '0005_request_in_app_only'
branch_labels = None
depends_on = None


def upgrade():
    op.create_table('products',
        sa.Column('id',sa.Text(),primary_key=True),
        sa.Column('code',sa.Text(),nullable=False,unique=True),
        sa.Column('name',sa.Text(),nullable=False),
        sa.Column('price',sa.BigInteger(),nullable=False),
        sa.Column('active',sa.Boolean(),nullable=False,server_default=sa.true()),
        sa.Column('version',sa.Integer(),nullable=False,server_default='1'),
        sa.Column('updated_by',sa.Text(),nullable=False),
        sa.Column('updated_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.CheckConstraint('price > 0 AND price <= 1000000000000000',name='ck_product_price'))
    op.create_table('sales_periods',
        sa.Column('month',sa.Date(),primary_key=True),
        sa.Column('store_id',sa.Text(),sa.ForeignKey('stores.id'),primary_key=True),
        sa.Column('status',sa.Text(),nullable=False,server_default='open'),
        sa.Column('revision',sa.Integer(),nullable=False,server_default='0'),
        sa.Column('close_version',sa.Integer(),nullable=False,server_default='0'),
        sa.Column('current_close_id',sa.Text()),
        sa.CheckConstraint("status IN ('open','confirmed')",name='ck_sales_period_status'),
        sa.CheckConstraint("extract(day from month)=1",name='ck_sales_period_month'),
        sa.CheckConstraint("(status='open' AND current_close_id IS NULL) OR (status='confirmed' AND current_close_id IS NOT NULL)",name='ck_sales_period_confirmation'))
    op.create_table('sales_orders',
        sa.Column('id',sa.Text(),primary_key=True),
        sa.Column('code',sa.Text(),nullable=False,unique=True),
        sa.Column('submission_key',sa.Text(),nullable=False),
        sa.Column('input',JSONB(),nullable=False),
        sa.Column('invoice_code',sa.Text(),nullable=False),
        sa.Column('sold_on',sa.Date(),nullable=False),
        sa.Column('month',sa.Date(),nullable=False),
        sa.Column('store_id',sa.Text(),nullable=False),
        sa.Column('store_name',sa.Text(),nullable=False),
        sa.Column('region_id',sa.Text(),sa.ForeignKey('regions.id'),nullable=False),
        sa.Column('region_name',sa.Text(),nullable=False),
        sa.Column('employee_uid',sa.Text(),nullable=False),
        sa.Column('employee_name',sa.Text(),nullable=False),
        sa.Column('total',sa.BigInteger(),nullable=False),
        sa.Column('status',sa.Text(),nullable=False,server_default='active'),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.Column('cancelled_by',sa.Text()),sa.Column('cancelled_at',sa.DateTime(timezone=True)),
        sa.Column('cancel_reason',sa.Text()),
        sa.UniqueConstraint('employee_uid','submission_key',name='uq_sale_submission'),
        sa.ForeignKeyConstraint(['month','store_id'],['sales_periods.month','sales_periods.store_id']),
        sa.CheckConstraint("status IN ('active','cancelled')",name='ck_sale_status'),
        sa.CheckConstraint('total > 0 AND total <= 1000000000000000',name='ck_sale_total'),
        sa.CheckConstraint("month=date_trunc('month',sold_on)::date",name='ck_sale_month'))
    op.create_index('ix_sale_invoice','sales_orders',['store_id','invoice_code'],unique=True,
                    postgresql_where=sa.text("invoice_code<>'' AND status='active'"))
    op.create_index('ix_sales_employee_month','sales_orders',['employee_uid','month'])
    op.create_index('ix_sales_region_month','sales_orders',['region_id','month'])
    op.create_table('sales_order_lines',
        sa.Column('order_id',sa.Text(),sa.ForeignKey('sales_orders.id'),primary_key=True),
        sa.Column('product_id',sa.Text(),sa.ForeignKey('products.id'),primary_key=True),
        sa.Column('product_code',sa.Text(),nullable=False),sa.Column('product_name',sa.Text(),nullable=False),
        sa.Column('product_version',sa.Integer(),nullable=False),
        sa.Column('unit_price',sa.BigInteger(),nullable=False),sa.Column('quantity',sa.Integer(),nullable=False),
        sa.Column('total',sa.BigInteger(),nullable=False),
        sa.CheckConstraint('quantity > 0 AND quantity <= 100000 AND unit_price > 0 AND total=unit_price*quantity',name='ck_sale_line'))
    op.create_table('revenue_closures',
        sa.Column('id',sa.Text(),primary_key=True),sa.Column('month',sa.Date(),nullable=False),
        sa.Column('store_id',sa.Text(),nullable=False),sa.Column('store_name',sa.Text(),nullable=False),
        sa.Column('version',sa.Integer(),nullable=False),sa.Column('total',sa.BigInteger(),nullable=False),
        sa.Column('confirmed_by',sa.Text(),nullable=False),sa.Column('confirmed_by_name',sa.Text(),nullable=False),
        sa.Column('confirmed_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()),
        sa.Column('note',sa.Text(),nullable=False),
        sa.UniqueConstraint('month','store_id','version',name='uq_revenue_close_version'),
        sa.ForeignKeyConstraint(['month','store_id'],['sales_periods.month','sales_periods.store_id']))
    op.create_foreign_key('fk_sales_current_close','sales_periods','revenue_closures',['current_close_id'],['id'])
    op.create_table('revenue_closure_lines',
        sa.Column('closure_id',sa.Text(),sa.ForeignKey('revenue_closures.id'),primary_key=True),
        sa.Column('employee_uid',sa.Text(),primary_key=True),sa.Column('employee_name',sa.Text(),nullable=False),
        sa.Column('total',sa.BigInteger(),nullable=False),sa.Column('order_count',sa.Integer(),nullable=False),
        sa.Column('quantity',sa.BigInteger(),nullable=False))
    op.create_table('sales_audit_events',
        sa.Column('id',sa.BigInteger(),primary_key=True,autoincrement=True),
        sa.Column('event',sa.Text(),nullable=False),sa.Column('entity_id',sa.Text(),nullable=False),
        sa.Column('actor_uid',sa.Text(),nullable=False),sa.Column('actor_name',sa.Text(),nullable=False),
        sa.Column('details',JSONB(),nullable=False),
        sa.Column('created_at',sa.DateTime(timezone=True),nullable=False,server_default=sa.func.now()))


def downgrade():
    op.drop_table('sales_audit_events')
    op.drop_table('revenue_closure_lines')
    op.drop_constraint('fk_sales_current_close','sales_periods',type_='foreignkey')
    for table in ('revenue_closures','sales_order_lines','sales_orders','sales_periods','products'):
        op.drop_table(table)
