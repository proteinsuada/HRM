from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app import main, payroll
from test_payroll import setup, sales_setup, org_setup, api, profile, preview, close, product, sale, configure, course
from test_sales import sell, confirm_one
from test_kpi import headers
from test_employees import record

MONTH='2026-11'


def settings(**changes):
    return {'month':MONTH,'expected_version':0,'tiers':[{'min_months':0,'amount':7000000},{'min_months':12,'amount':10000000}],
        'rate_bps':75,'managers':{'manager-a':{'penalty':200000,'penalty_reason':'Không hoàn thành báo cáo tháng'}},**changes}


def configure_manager(client,**changes):
    result=client.post('/api/payroll/manager-settings',headers=headers('admin'),json=settings(**changes))
    assert result.status_code==200,result.text
    return result.json()['policy']


def manager_preview(client,viewer='admin'):
    return preview(client,uid='manager-a',viewer=viewer)


def test_manager_formula_uses_confirmed_sales_across_region_and_manual_penalty(setup):
    client,_=setup
    configure_manager(client)
    profile(client,uid='manager-a')
    first,p=sale(client)
    second,_=sale(client,p=p,key='manager-region-sale-02',qty=3,uid='employee-2')
    north=sell(client,p,uid='employee-north',key='manager-north-sale-01',quantity=10).json()['id']
    assert confirm_one(client,north,uid='manager-b').status_code==200
    cancelled=sell(client,p,key='manager-cancel-sale-01').json()['id']
    assert client.post('/api/sales/orders/'+cancelled+'/cancel',headers=headers('employee-1'),json={'reason':'Hủy đơn nhập nhầm'}).status_code==200
    course(client)  # Training deductions for sales staff do not become manager penalties.
    data=manager_preview(client)
    assert data['target_role']=='regionalManager' and data['base_salary']==10000000
    assert data['confirmed_revenue']==4000000 and data['commission']==30000
    assert data['manager_penalty']==200000 and data['total']==9830000
    assert data['training_deduction']==0 and data['training_lines']==[]
    assert {r['store_id'] for r in data['commission_lines']}=={'q7','q1'}
    assert {o for r in data['commission_lines'] for o in r['order_ids']}=={first,second}
    assert data['can_close'] and not manager_preview(client,viewer='manager-a')['can_close']


def test_manager_commission_rounds_total_region_revenue_once(setup):
    client,_=setup
    configure_manager(client,rate_bps=1,managers={})
    profile(client,uid='manager-a')
    _,p=sale(client,p=product(client,price=5000))
    sale(client,p=p,key='rounding-region-sale-02',uid='employee-2')
    data=manager_preview(client)
    assert data['confirmed_revenue']==10000 and data['commission']==1
    assert data['manager_penalty']==0 and data['penalty_reason']==''


def test_manager_settings_and_close_are_director_only_including_own_salary(setup):
    client,_=setup
    configure_manager(client)
    profile(client,uid='manager-a')
    for viewer in ('employee-1','manager-a','manager-b'):
        assert client.get('/api/payroll/manager-settings?month='+MONTH,headers=headers(viewer)).status_code==403
        assert client.post('/api/payroll/manager-settings',headers=headers(viewer),json=settings(expected_version=1)).status_code==403
    assert close(client,uid='manager-a',viewer='manager-a').status_code==403
    fingerprint=manager_preview(client)['fingerprint']
    assert client.post('/api/payroll/employees/manager-a/close',headers=headers('employee-1'),json={'month':MONTH,'fingerprint':fingerprint}).status_code==403
    assert close(client,uid='manager-a',viewer='admin').status_code==200


def test_managers_cannot_read_other_managers_even_when_regions_overlap(setup):
    client,users=setup
    claims=main.org.save_assignment('manager-c','regionalManager','south',None)
    users['manager-c']=record('manager-c',{**claims,'active':True})
    configure_manager(client,managers={'manager-a':{'penalty':200000,'penalty_reason':'Báo cáo tháng bị chậm'},'manager-c':{'penalty':100000,'penalty_reason':'Báo cáo thiếu số liệu'}})
    profile(client,uid='manager-a')
    profile(client,uid='manager-c')
    sale(client)
    assert manager_preview(client)['commission']==7500
    other=preview(client,uid='manager-c',viewer='admin')
    assert other['commission']==7500 and other['manager_rate_bps']==75
    assert manager_preview(client)['total']==9807500 and other['total']==9907500
    assert client.get('/api/payroll/employees/manager-c?month='+MONTH,headers=headers('manager-a')).status_code==403
    assert client.get('/api/payroll/employees/manager-a?month='+MONTH,headers=headers('employee-1')).status_code==403
    visible=client.get('/api/payroll?month='+MONTH,headers=headers('manager-a')).json()['statements']
    assert [r['employee_uid'] for r in visible][0]=='manager-a'
    assert {r['employee_uid'] for r in visible}=={'manager-a','employee-1','employee-2'}
    director=client.get('/api/payroll?month='+MONTH,headers=headers('admin')).json()['statements']
    assert {'manager-a','manager-b','manager-c'}.issubset({r['employee_uid'] for r in director})


@pytest.mark.parametrize('change',[
    {'rate_bps':-1}, {'rate_bps':10001}, {'rate_bps':1.5}, {'rate_bps':True},
    {'managers':{'manager-a':{'penalty':-1}}}, {'managers':{'manager-a':{'penalty':True}}},
    {'managers':{'manager-a':{'penalty':100000,'penalty_reason':'   '}}},
    {'managers':{'manager-a':{'penalty':100000,'penalty_reason':'abc'}}},
    {'managers':{'manager-a':{'rate_bps':150}}},
])
def test_invalid_manager_money_rate_and_missing_penalty_reason_rejected(setup,change):
    client,_=setup
    assert client.post('/api/payroll/manager-settings',headers=headers('admin'),json=settings(**change)).status_code==422


def test_manager_configuration_cannot_target_employee_or_reuse_employee_policy(setup):
    client,_=setup
    configure(client)
    profile(client,uid='manager-a')
    data=manager_preview(client)
    assert data['base_salary']==0 and not data['can_close']
    assert any('chưa cấu hình lương quản lý' in e for e in data['errors'])
    assert client.post('/api/payroll/manager-settings',headers=headers('admin'),json=settings(managers={'employee-1':{'penalty':100000,'penalty_reason':'Không đúng vai trò'}})).status_code==422
    configure_manager(client,managers={})
    data=manager_preview(client)
    assert data['base_salary']==10000000 and data['can_close']
    assert data['manager_rate_bps']==75 and data['manager_penalty']==0


def test_policy_versions_and_manager_start_date_are_independent_of_employee_policy(setup):
    client,_=setup
    employee_policy=configure(client)
    first=configure_manager(client)
    profile(client,uid='manager-a')
    assert client.post('/api/payroll/manager-settings',headers=headers('admin'),json=settings()).status_code==409
    second=configure_manager(client,expected_version=1,rate_bps=100,managers={})
    assert second['version']==2 and first['id']!=second['id']
    staff_settings=client.get('/api/payroll/settings?month='+MONTH,headers=headers('admin')).json()
    assert staff_settings['policy']['id']==employee_policy['id']
    assert all(p['uid']!='manager-a' for p in staff_settings['employees'])
    manager_settings=client.get('/api/payroll/manager-settings?month='+MONTH,headers=headers('admin')).json()
    assert next(p for p in manager_settings['managers'] if p['uid']=='manager-a')['started_on']=='2025-11-01'
    with main.org.database() as c:
        assert c.execute('SELECT settings FROM manager_payroll_policies WHERE id=%s',(first['id'],)).fetchone()['settings']['managers']['manager-a']['penalty']==200000


def test_pending_region_sales_block_manager_salary_and_source_changes_reject_stale_close(setup):
    client,_=setup
    configure_manager(client)
    profile(client,uid='manager-a')
    before=manager_preview(client)['fingerprint']
    p=product(client)
    order=sell(client,p).json()['id']
    data=manager_preview(client)
    assert data['pending_revenue']==200 and data['confirmed_revenue']==0 and not data['can_close']
    assert close(client,uid='manager-a',viewer='admin',fingerprint=before).status_code==409
    assert confirm_one(client,order).status_code==200
    before=manager_preview(client)['fingerprint']
    configure_manager(client,expected_version=1,managers={'manager-a':{'penalty':100000,'penalty_reason':'Chậm nộp báo cáo tổng hợp'}})
    assert close(client,uid='manager-a',viewer='admin',fingerprint=before).status_code==409
    before=manager_preview(client)['fingerprint']
    # Even moving a zero-sales store changes the salary's documented scope.
    with main.org.database() as c:
        c.execute("UPDATE stores SET region_id='north' WHERE id='q1'")
    assert close(client,uid='manager-a',viewer='admin',fingerprint=before).status_code==409


def test_final_manager_salary_preserves_rates_reason_and_sources_until_director_reopens(setup):
    client,_=setup
    configure_manager(client)
    profile(client,uid='manager-a')
    first,p=sale(client)
    assert close(client,uid='manager-a',viewer='admin').status_code==200
    saved=manager_preview(client)
    configure_manager(client,expected_version=1,rate_bps=100,managers={})
    second,_=sale(client,p=p,key='late-confirmed-manager-sale',qty=2,uid='employee-2')
    assert manager_preview(client)['total']==saved['total']
    assert manager_preview(client)['penalty_reason']==saved['penalty_reason']
    body={'month':MONTH,'statement_id':saved['statement_id'],'reason':'Cập nhật doanh thu chốt bổ sung'}
    path='/api/payroll/employees/manager-a/reopen'
    assert client.post(path,headers=headers('manager-a'),json=body).status_code==403
    assert client.post(path,headers=headers('admin'),json=body).status_code==200
    assert close(client,uid='manager-a',viewer='admin').status_code==200
    changed=manager_preview(client,viewer='manager-a')
    assert changed['statement_version']==2 and changed['total']==10030000
    assert {o for r in changed['commission_lines'] for o in r['order_ids']}=={first,second}
    assert not changed['can_close'] and not changed['can_reopen']


def test_manager_scope_tracks_current_assignment_and_salary_requires_completed_month(setup):
    client,_=setup
    configure_manager(client)
    profile(client,uid='manager-a')
    _,p=sale(client)
    north=sell(client,p,uid='employee-north',key='north-current-scope-sale',quantity=3).json()['id']
    assert confirm_one(client,north,uid='manager-b').status_code==200
    main.org.save_assignment('manager-a','regionalManager','north',None)
    data=manager_preview(client)
    assert data['confirmed_revenue']==3000000 and data['managed_region_ids']==['north']
    assert data['managed_store_ids']==['hn']
    configure_manager(client,month='2026-12')
    current=preview(client,uid='manager-a',viewer='admin',month='2026-12')
    assert not current['can_close'] and any('tháng kết thúc' in e for e in current['errors'])


def test_two_directors_cannot_finalize_one_manager_twice(setup):
    client,users=setup
    configure_manager(client)
    profile(client,uid='manager-a')
    users['director-2']=record('director-2',{'role':'director','active':True})
    fingerprint=manager_preview(client)['fingerprint']
    def action(uid):
        try:
            payroll.close(SimpleNamespace(uid=uid),'manager-a',payroll.CloseInput(month=MONTH,fingerprint=fingerprint))
            return 200
        except HTTPException as e:
            return e.status_code
    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(action,['admin','director-2']))==[200,409]
    with main.org.database() as c:
        assert c.execute("SELECT count(*) AS n FROM payroll_statements WHERE employee_uid='manager-a'").fetchone()['n']==1
