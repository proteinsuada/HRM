from concurrent.futures import ThreadPoolExecutor
from datetime import date
from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app import main, sales
from test_kpi import setup as org_setup, headers, set_amount
from test_employees import api, record

MONTH='2026-11'


@pytest.fixture
def setup(org_setup,monkeypatch):
    monkeypatch.setattr(sales,'firebase_app',lambda:None)
    monkeypatch.setattr(sales,'today',lambda:date(2026,12,16))
    return org_setup


def add_product(client,code='SKU01',price=100,uid='admin'):
    return client.post('/api/products',headers=headers(uid),json={'code':code,'name':'Sản phẩm '+code,'price':price})


def order_body(product,key='sale-submission-001',quantity=2,**changes):
    return {'submission_key':key,'sold_on':MONTH+'-15','invoice_code':'',
            'lines':[{'product_id':product['id'],'product_version':product['version'],'quantity':quantity}],**changes}


def sell(client,product,uid='employee-1',**kwargs):
    return client.post('/api/sales/orders',headers=headers(uid),json=order_body(product,**kwargs))


def store_view(client,uid='manager-a',month=MONTH,store='q7'):
    return client.get(f'/api/sales/stores/{store}?month={month}',headers=headers(uid))


def confirm(client,uid='manager-a',month=MONTH,store='q7',revision=None):
    if revision is None:
        revision=store_view(client,uid,month,store).json()['period']['revision']
    return client.post(f'/api/sales/stores/{store}/confirm',headers=headers(uid),json={'month':month,'expected_revision':revision})


def test_only_director_manages_catalog_and_versions_prevent_lost_updates(setup):
    client,_=setup
    assert add_product(client,uid='employee-1').status_code==403
    assert add_product(client,uid='manager-a').status_code==403
    response=add_product(client,code=' sku01 ')
    assert response.status_code==201
    p=response.json()['product']
    assert p['code']=='SKU01'
    assert add_product(client).status_code==409
    body={'name':'Tên mới','price':120,'active':True,'version':p['version']}
    assert client.patch('/api/products/'+p['id'],headers=headers('manager-a'),json=body).status_code==403
    assert client.patch('/api/products/'+p['id'],headers=headers('admin'),json=body).status_code==200
    assert client.patch('/api/products/'+p['id'],headers=headers('admin'),json=body).status_code==409


def test_server_calculates_totals_and_old_orders_keep_price_snapshots(setup):
    client,_=setup
    p=add_product(client).json()['product']
    q=add_product(client,code='SKU02',price=300).json()['product']
    body=order_body(p)
    body['lines'].append({'product_id':q['id'],'product_version':1,'quantity':3})
    response=client.post('/api/sales/orders',headers=headers('employee-1'),json=body)
    assert response.status_code==201,response.text
    order_id=response.json()['id']
    detail=client.get('/api/sales/orders/'+order_id,headers=headers('employee-1')).json()
    assert detail['order']['total']==1100 and detail['order']['employee_uid']=='employee-1'
    assert detail['order']['store_id']=='q7' and len(detail['lines'])==2
    assert client.patch('/api/products/'+p['id'],headers=headers('admin'),json={
        'name':'Giá mới','price':999,'active':True,'version':1}).status_code==200
    unchanged=client.get('/api/sales/orders/'+order_id,headers=headers('employee-1')).json()
    assert unchanged['order']['total']==1100 and unchanged['lines'][0]['unit_price']==100
    assert sell(client,p,key='sale-submission-stale').status_code==409


def test_order_retry_and_invoice_duplicates_are_checked_without_double_counting(setup):
    client,_=setup
    p=add_product(client).json()['product']
    first=sell(client,p,invoice_code='INV001')
    assert first.status_code==201
    assert sell(client,p,invoice_code='INV001').json()['id']==first.json()['id']
    assert sell(client,p,quantity=3,invoice_code='INV001').status_code==409
    assert sell(client,p,key='sale-submission-002',invoice_code='INV001').status_code==409
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM sales_orders').fetchone()['n']==1
        assert c.execute('SELECT count(*) AS n FROM sales_order_lines').fetchone()['n']==1


def test_sales_scopes_and_ownership_are_enforced_for_orders_and_store_details(setup):
    client,_=setup
    p=add_product(client).json()['product']
    order_id=sell(client,p).json()['id']
    assert sell(client,p,uid='manager-a').status_code==403
    assert client.get('/api/products').status_code==401
    assert store_view(client,uid='employee-1').status_code==403
    assert store_view(client,uid='manager-b').status_code==403
    for uid in ['employee-2','manager-b']:
        assert client.get('/api/sales/orders/'+order_id,headers=headers(uid)).status_code==403
        assert client.post('/api/sales/orders/'+order_id+'/cancel',headers=headers(uid),json={'reason':'Nhập sai số lượng'}).status_code==403
    assert client.get('/api/sales/orders?month='+MONTH,headers=headers('manager-b')).json()['orders']==[]
    assert client.get('/api/sales/orders?month='+MONTH,headers=headers('employee-2')).json()['orders']==[]
    assert client.get('/api/sales/orders/'+order_id,headers=headers('admin')).status_code==200


def test_cancellation_changes_live_revenue_and_allows_corrected_invoice(setup):
    client,_=setup
    p=add_product(client).json()['product']
    order_id=sell(client,p,invoice_code='INV001').json()['id']
    assert client.post('/api/sales/orders/'+order_id+'/cancel',headers=headers('employee-1'),json={'reason':'Nhập sai số lượng'}).status_code==200
    assert store_view(client).json()['revenue']==0
    assert sell(client,p,key='sale-submission-corrected',invoice_code='INV001',quantity=4).status_code==201
    assert store_view(client).json()['revenue']==400


def test_kpi_tracks_role_revenue_and_company_totals_do_not_sum_duplicate_managers(setup):
    client,users=setup
    claims=main.org.save_assignment('manager-c','regionalManager','south',None)
    users['manager-c']=record('manager-c',{**claims,'active':True})
    p=add_product(client).json()['product']
    sell(client,p,quantity=8)
    sell(client,p,uid='employee-north',quantity=4)
    for path,amount in [('plan',3000),('managers/manager-a',1200),('managers/manager-c',1000),('managers/manager-b',800)]:
        assert set_amount(client,path,amount,month=MONTH).status_code==200
    assert set_amount(client,'employees/employee-1',1000,uid='manager-a',month=MONTH).status_code==200
    def kpi(uid):
        return client.get('/api/kpi?month='+MONTH,headers=headers(uid)).json()
    assert kpi('employee-1')['revenue']==800 and kpi('employee-1')['completion_percent']==80
    assert kpi('manager-a')['revenue']==800 and kpi('manager-a')['completion_percent']==66.67
    assert kpi('admin')['revenue']==1200 and kpi('admin')['completion_percent']==40
    assert kpi('admin')['confirmed_revenue']==0
    assert confirm(client).status_code==200
    assert kpi('employee-1')['confirmed_revenue']==800 and kpi('admin')['confirmed_revenue']==800


def test_only_regional_manager_confirms_orders_without_blocking_new_sales(setup):
    client,_=setup
    p=add_product(client).json()['product']
    order_id=sell(client,p).json()['id']
    for uid in ['admin','employee-1','manager-b']:
        assert confirm(client,uid=uid,revision=1).status_code==403
    assert confirm(client,month='2026-12',revision=0).status_code==409
    assert confirm(client).status_code==200
    data=store_view(client).json()
    assert data['period']['status']=='confirmed' and data['closure']['total']==200
    assert data['closure']['confirmed_by']=='manager-a'
    assert sell(client,p,key='sale-submission-after-close').status_code==201
    assert client.post('/api/sales/orders/'+order_id+'/cancel',headers=headers('employee-1'),json={'reason':'Nhập sai số lượng'}).status_code==409
    assert store_view(client).json()['confirmed_revenue']==200
    assert confirm(client).status_code==200
    assert store_view(client).json()['confirmed_revenue']==400
    assert confirm(client).status_code==409


def test_stale_confirmation_does_not_freeze_new_sales(setup):
    client,_=setup
    p=add_product(client).json()['product']
    sell(client,p)
    revision=store_view(client).json()['period']['revision']
    sell(client,p,key='sale-submission-002')
    assert confirm(client,revision=revision).status_code==409
    assert store_view(client).json()['period']['status']=='open'
    assert confirm(client).status_code==200
    assert store_view(client).json()['closure']['total']==400


def test_reopening_with_reason_preserves_old_snapshot_and_removes_unconfirmed_payroll_input(setup):
    client,_=setup
    p=add_product(client).json()['product']
    sell(client,p)
    confirm(client)
    old=store_view(client).json()
    body={'month':MONTH,'expected_revision':old['period']['revision'],'reason':'Cần bổ sung đơn bị thiếu'}
    assert client.post('/api/sales/stores/q7/reopen',headers=headers('manager-a'),json=body).status_code==403
    assert client.post('/api/sales/stores/q7/reopen',headers=headers('admin'),json=body).status_code==200
    assert client.get('/api/sales/payroll-input?month='+MONTH,headers=headers('employee-1')).json()['entries']==[]
    sell(client,p,key='sale-submission-extra',quantity=3)
    assert confirm(client).status_code==200
    data=client.get('/api/sales/payroll-input?month='+MONTH,headers=headers('employee-1')).json()
    assert data['total']==500 and data['entries'][0]['version']==2
    with main.org.database() as c:
        assert c.execute('SELECT total FROM revenue_closures WHERE id=%s',(old['closure']['id'],)).fetchone()['total']==200
        assert c.execute('SELECT count(*) AS n FROM revenue_closures').fetchone()['n']==2


def test_confirmed_revenue_input_is_private_and_includes_only_confirmed_sales(setup):
    client,_=setup
    p=add_product(client).json()['product']
    sell(client,p)
    assert confirm(client).status_code==200
    sell(client,p,uid='employee-2',quantity=3)
    assert confirm(client,store='q1').status_code==200
    assert confirm(client,uid='manager-b',store='hn').status_code==409
    mine=client.get('/api/sales/payroll-input?month='+MONTH,headers=headers('employee-1')).json()
    assert {r['employee_uid'] for r in mine['entries']}=={'employee-1'} and mine['total']==200
    south=client.get('/api/sales/payroll-input?month='+MONTH,headers=headers('manager-a')).json()
    assert {r['employee_uid'] for r in south['entries']}=={'employee-1','employee-2'}
    assert all(r['total']==300 for r in south['entries'] if r['employee_uid']=='employee-2')


@pytest.mark.parametrize('change',[{'quantity':True},{'quantity':0},{'quantity':1.5},{'quantity':100001},{'unit_price':1}])
def test_invalid_quantities_and_client_prices_are_rejected(setup,change):
    client,_=setup
    p=add_product(client).json()['product']
    body=order_body(p)
    body['lines'][0].update(change)
    assert client.post('/api/sales/orders',headers=headers('employee-1'),json=body).status_code==422


def test_deactivated_products_and_invalid_dates_do_not_create_sales(setup):
    client,_=setup
    p=add_product(client).json()['product']
    assert sell(client,p,sold_on='2026-12-17').status_code==422
    assert client.patch('/api/products/'+p['id'],headers=headers('admin'),json={
        'name':p['name'],'price':p['price'],'active':False,'version':1}).status_code==200
    assert sell(client,p).status_code==409
    assert client.get('/api/products?include_inactive=true',headers=headers('employee-1')).json()['products']==[]
    assert len(client.get('/api/products?include_inactive=true',headers=headers('admin')).json()['products'])==1


def test_concurrent_sale_and_confirmation_cannot_modify_a_confirmed_snapshot(setup):
    client,users=setup
    p=add_product(client).json()['product']
    sell(client,p)
    revision=store_view(client).json()['period']['revision']
    def action(kind):
        try:
            if kind=='confirm':
                sales.confirm_month(SimpleNamespace(uid='manager-a',claims=users['manager-a'].custom_claims),'q7',
                    sales.Confirmation(month=MONTH,expected_revision=revision))
            else:
                sales.create_order(SimpleNamespace(uid='employee-1',claims=users['employee-1'].custom_claims),
                    sales.NewSale(**order_body(p,key='sale-submission-race')))
            return True
        except HTTPException as e:
            assert e.status_code==409
            return False
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(action,['confirm','sale']))
    assert results[1] is True
    data=store_view(client).json()
    assert data['revenue']==400
    if data['closure']:
        assert data['closure']['total']==data['confirmed_revenue']==200
        assert data['pending_revenue']==200
    else:
        assert data['revenue']==400 and data['period']['status']=='open'


def confirm_one(client,order_id,uid='manager-a'):
    return client.post('/api/sales/orders/'+order_id+'/confirm',headers=headers(uid),json={})


def confirm_staff(client,employee='employee-1',uid='manager-a',month='2026-12',revision=None):
    if revision is None:
        revision=store_view(client,uid=uid,month=month).json()['period']['revision']
    return client.post('/api/sales/stores/q7/employees/'+employee+'/confirm',headers=headers(uid),
        json={'month':month,'expected_revision':revision})


def test_manager_confirms_one_order_in_current_month_and_can_confirm_later_sales(setup):
    client,_=setup
    p=add_product(client).json()['product']
    first=sell(client,p,sold_on='2026-12-16').json()['id']
    second=sell(client,p,key='sale-current-second',quantity=3,sold_on='2026-12-16').json()['id']
    assert confirm_one(client,first).status_code==200
    data=store_view(client,month='2026-12').json()
    assert (data['revenue'],data['confirmed_revenue'],data['pending_revenue'])==(500,200,300)
    assert data['period']['status']=='partial'
    assert confirm_one(client,first).status_code==409
    detail=client.get('/api/sales/orders/'+first,headers=headers('employee-1')).json()
    assert not detail['can_cancel'] and detail['order']['confirmed_by_name']
    assert client.get('/api/sales/orders/'+second,headers=headers('employee-1')).json()['can_cancel']
    assert sell(client,p,key='sale-current-third',sold_on='2026-12-16').status_code==201
    assert confirm_staff(client).status_code==200
    assert store_view(client,month='2026-12').json()['confirmed_revenue']==700
    assert confirm_staff(client).status_code==409
    data=client.get('/api/sales/payroll-input?month=2026-12',headers=headers('employee-1')).json()
    assert data['total']==700 and len(data['entries'])==1 and len(data['entries'][0]['order_ids'])==3


def test_employee_batch_confirms_only_that_employees_pending_orders(setup):
    client,users=setup
    claims=main.org.save_assignment('employee-other','employee','south','q7')
    users['employee-other']=record('employee-other',{**claims,'active':True})
    p=add_product(client).json()['product']
    old=sell(client,p,sold_on='2026-12-16').json()['id']
    confirm_one(client,old)
    sell(client,p,key='sale-employee-next',quantity=3,sold_on='2026-12-16')
    other=sell(client,p,uid='employee-other',quantity=5,sold_on='2026-12-16').json()['id']
    result=confirm_staff(client)
    assert result.status_code==200 and result.json()['confirmed_total']==300
    data=store_view(client,month='2026-12').json()
    assert data['confirmed_revenue']==500 and data['pending_revenue']==500
    assert not client.get('/api/sales/orders/'+other,headers=headers('employee-other')).json()['order']['confirmation_id']
    employee=client.get('/api/sales/payroll-input?month=2026-12',headers=headers('employee-1')).json()
    assert employee['total']==500


def test_confirming_orders_checks_roles_region_cancellation_and_stale_employee_total(setup):
    client,_=setup
    p=add_product(client).json()['product']
    order_id=sell(client,p,sold_on='2026-12-16').json()['id']
    for uid in ['employee-1','admin','manager-b']:
        assert confirm_one(client,order_id,uid).status_code==403
        assert confirm_staff(client,uid=uid,revision=1).status_code==403
    revision=store_view(client,month='2026-12').json()['period']['revision']
    sell(client,p,key='sale-after-reviewed-total',sold_on='2026-12-16')
    assert confirm_staff(client,revision=revision).status_code==409
    assert client.post('/api/sales/orders/'+order_id+'/cancel',headers=headers('employee-1'),json={'reason':'Sai số lượng hàng bán'}).status_code==200
    assert confirm_one(client,order_id).status_code==409
    assert confirm_staff(client).status_code==200
    assert store_view(client,month='2026-12').json()['confirmed_revenue']==200


def test_director_revokes_one_confirmation_without_affecting_other_confirmed_orders(setup):
    client,_=setup
    p=add_product(client).json()['product']
    first=sell(client,p,sold_on='2026-12-16').json()['id']
    sell(client,p,key='sale-second-to-keep',quantity=3,sold_on='2026-12-16')
    batch=confirm_staff(client).json()['confirmation_id']
    path='/api/sales/orders/'+first+'/reopen'
    for uid in ['manager-a','employee-1','manager-b']:
        assert client.post(path,headers=headers(uid),json={'reason':'Điều chỉnh một đơn'}).status_code==403
    assert client.post(path,headers=headers('admin'),json={'reason':'x'}).status_code==422
    assert client.post(path,headers=headers('admin'),json={'reason':'Điều chỉnh một đơn'}).status_code==200
    data=client.get('/api/sales/payroll-input?month=2026-12',headers=headers('employee-1')).json()
    assert data['total']==300 and len(data['entries'][0]['order_ids'])==1
    with main.org.database() as c:
        assert c.execute('SELECT total FROM revenue_closures WHERE id=%s',(batch,)).fetchone()['total']==500
        assert c.execute('SELECT count(*) AS n FROM revenue_confirmation_orders WHERE closure_id=%s',(batch,)).fetchone()['n']==2
    assert confirm_one(client,first).status_code==200
    assert client.get('/api/sales/payroll-input?month=2026-12',headers=headers('employee-1')).json()['total']==500


def test_two_managers_cannot_confirm_one_order_twice(setup):
    client,users=setup
    claims=main.org.save_assignment('manager-c','regionalManager','south',None)
    users['manager-c']=record('manager-c',{**claims,'active':True})
    p=add_product(client).json()['product']
    order_id=sell(client,p,sold_on='2026-12-16').json()['id']
    def action(uid):
        try:
            sales.confirm_order(SimpleNamespace(uid=uid,claims=users[uid].custom_claims),order_id,sales.OrderConfirmation())
            return 200
        except HTTPException as e:
            return e.status_code
    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(action,['manager-a','manager-c']))==[200,409]
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM revenue_confirmation_orders').fetchone()['n']==1


def test_migration_preserves_existing_monthly_confirmations_and_allows_new_pending_orders(setup):
    from pathlib import Path
    from uuid import uuid4
    from alembic import command
    from alembic.config import Config
    client,_=setup
    config=Config(str(Path(__file__).resolve().parents[1]/'alembic.ini'))
    command.downgrade(config,'0006_sales_revenue')
    p=add_product(client).json()['product']
    order_id=sell(client,p).json()['id']
    closure=str(uuid4())
    with main.org.database() as c:
        c.execute('''INSERT INTO revenue_closures(id,month,store_id,store_name,version,total,confirmed_by,confirmed_by_name,note)
            VALUES(%s,%s,'q7','Quận 7',1,200,'manager-a','Quản lý','')''',(closure,MONTH+'-01'))
        c.execute("INSERT INTO revenue_closure_lines VALUES(%s,'employee-1','Nhân viên',200,1,2)",(closure,))
        c.execute("INSERT INTO revenue_closure_lines VALUES(%s,'employee-2','Nhân viên cũ',0,0,0)",(closure,))
        c.execute("UPDATE sales_periods SET status='confirmed',current_close_id=%s,close_version=1 WHERE month=%s AND store_id='q7'",(closure,MONTH+'-01'))
    command.upgrade(config,'head')
    detail=client.get('/api/sales/orders/'+order_id,headers=headers('employee-1')).json()
    assert detail['order']['confirmation_id']==closure and not detail['can_cancel']
    assert sell(client,p,key='new-order-after-migration').status_code==201
    assert store_view(client).json()['confirmed_revenue']==200
    assert store_view(client).json()['pending_revenue']==200
    legacy_zero=client.get('/api/sales/payroll-input?month='+MONTH,headers=headers('employee-2')).json()
    assert legacy_zero['total']==0 and len(legacy_zero['entries'])==1
