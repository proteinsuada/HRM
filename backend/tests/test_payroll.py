from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app import main, payroll, training, sales
from test_sales import setup as sales_setup, add_product, sell, confirm_one
from test_kpi import headers, setup as org_setup
from test_employees import record, api

MONTH='2026-11'


def product(client,**kwargs):
    result=add_product(client,**kwargs)
    assert result.status_code==201,result.text
    return result.json()['product']


@pytest.fixture
def setup(sales_setup,monkeypatch):
    monkeypatch.setattr(payroll,'firebase_app',lambda:None)
    monkeypatch.setattr(training,'firebase_app',lambda:None)
    monkeypatch.setattr(payroll,'now',lambda:datetime(2026,12,16,6,tzinfo=timezone.utc))
    return sales_setup


def config(**changes):
    return {'month':MONTH,'expected_version':0,
            'tiers':[{'min_months':0,'amount':5000000},{'min_months':12,'amount':6000000},{'min_months':24,'amount':7000000}],
            'rates':{'A':200,'B':150,'C':100},'store_grades':{'q7':'A','q1':'B','hn':'C'},
            'employees':{'employee-1':{'penalty':200000,'penalty_reason':'Chậm nộp báo cáo tháng'}},**changes}


def configure(client, **changes):
    result=client.post('/api/payroll/settings',headers=headers('admin'),json=config(**changes))
    assert result.status_code==200,result.text
    return result.json()['policy']


def profile(client,uid='employee-1',started='2025-11-01',version=0):
    result=client.patch('/api/payroll/profiles/'+uid,headers=headers('admin'),json={'started_on':started,'expected_version':version})
    assert result.status_code==200,result.text


def preview(client,uid='employee-1',viewer='manager-a',month=MONTH):
    result=client.get('/api/payroll/employees/'+uid+'?month='+month,headers=headers(viewer))
    assert result.status_code==200,result.text
    return result.json()['statement']


def close(client,uid='employee-1',viewer='manager-a',fingerprint=None,month=MONTH):
    fingerprint=fingerprint or preview(client,uid,viewer,month)['fingerprint']
    return client.post('/api/payroll/employees/'+uid+'/close',headers=headers(viewer),json={'month':month,'fingerprint':fingerprint})


def course(client,*,key='course-payroll-0001',ends='2026-11-15T10:00:00+07:00',**changes):
    result=client.post('/api/training',headers=headers('admin'),json={'request_id':key,'title':'Đào tạo bán hàng',
        'description':'Nội dung bắt buộc','scheduled_at':'2026-11-15T09:00:00+07:00','ends_at':ends,**changes})
    assert result.status_code==201,result.text
    return result.json()['id']


def sale(client,*,key='payroll-sale-000001',qty=1,uid='employee-1',p=None):
    p=p or product(client,price=1000000)
    result=sell(client,p,uid=uid,key=key,quantity=qty)
    assert result.status_code==201,result.text
    order_id=result.json()['id']
    assert confirm_one(client,order_id).status_code==200
    return order_id,p


def test_tenure_confirmed_revenue_grade_and_personal_penalty_formula(setup):
    client,_=setup
    configure(client)
    profile(client)
    order_id,_=sale(client)
    course(client)
    data=preview(client)
    assert data['tenure_months']==12 and data['base_salary']==6000000
    assert data['confirmed_revenue']==1000000 and data['commission']==20000
    assert data['employee_penalty']==200000 and data['total']==5820000
    assert data['training_deduction']==0 and data['deduction_mode']=='manual'
    assert data['can_close'] and not data['errors']
    assert data['commission_lines'][0]['order_ids']==[order_id]
    assert data['training_lines']==[]
    assert close(client).status_code==200
    own=preview(client,viewer='employee-1')
    assert own['status']=='closed' and not own['can_close'] and own['closed_by_name']


def test_commission_uses_each_actual_store_grade_and_rounds_half_up(setup):
    client,_=setup
    configure(client,rates={'A':1,'B':3,'C':0})
    profile(client)
    first,p=sale(client,p=product(client,price=5000))
    main.org.save_assignment('employee-1','employee','south','q1')
    second,_=sale(client,p=p,key='payroll-sale-000002')
    data=preview(client)
    assert data['commission']==3  # 0.5 -> 1 VND at A; 1.5 -> 2 VND at B.
    assert {r['grade'] for r in data['commission_lines']}=={'A','B'}
    assert {r['order_ids'][0] for r in data['commission_lines']}=={first,second}


def test_training_changes_do_not_affect_personal_penalty_or_salary_preview(setup):
    client,_=setup
    configure(client)
    profile(client)
    before=preview(client)
    attended=course(client)
    assert client.patch(f'/api/training/{attended}/attendance/employee-1',headers=headers('manager-a'),json={'attended':True}).status_code==200
    course(client,key='unfinished-course-0001',ends=None)
    course(client,key='next-month-course-0001',ends='2026-11-30T18:00:00Z')  # December in VN.
    course(client,key='old-training-course-01',ends='2025-10-15T10:00:00+07:00',scheduled_at='2025-10-15T09:00:00+07:00')
    missing=course(client,key='missing-training-0001')
    data=preview(client)
    assert data['training_lines']==[] and data['training_deduction']==0
    assert data['employee_penalty']==200000 and data['fingerprint']==before['fingerprint']
    with main.org.database() as c:
        c.execute('DELETE FROM training_attendance WHERE course_id=%s AND employee_uid=%s',(missing,'employee-1'))
    assert preview(client)['fingerprint']==before['fingerprint']
    profile(client,uid='employee-2')
    assert preview(client,uid='employee-2')['employee_penalty']==0


def test_missing_policy_tenure_and_grade_block_finalization_without_fake_defaults(setup):
    client,_=setup
    data=preview(client)
    assert data['base_salary']==0 and len(data['errors'])==2 and not data['can_close']
    configure(client,store_grades={})
    profile(client)
    assert any('phân cấp' in message for message in preview(client)['errors'])
    assert close(client).status_code==409


def test_pending_sales_and_current_month_are_visible_but_cannot_be_finalized(setup):
    client,_=setup
    configure(client)
    profile(client)
    p=product(client)
    sell(client,p)
    data=preview(client)
    assert data['pending_revenue']==200 and data['commission']==0 and not data['can_close']
    assert close(client).status_code==409
    configure(client,month='2026-12')
    data=preview(client,month='2026-12')
    assert data['base_salary']==6000000 and not data['can_close']
    assert close(client,month='2026-12').status_code==409


@pytest.mark.parametrize('change',[
    {'tiers':[{'min_months':1,'amount':1}]},
    {'tiers':[{'min_months':0,'amount':1},{'min_months':0,'amount':2}]},
    {'rates':{'A':-1,'B':0,'C':0}},
    {'rates':{'A':1.5,'B':0,'C':0}},
    {'employees':{'employee-1':{'penalty':True}}},
    {'employees':{'employee-1':{'penalty':-1}}},
    {'employees':{'employee-1':{'penalty':100000,'penalty_reason':'  '}}},
    {'training_penalty':0},
    {'store_grades':{'q7':'D'}},
])
def test_malformed_financial_settings_rejected(setup,change):
    client,_=setup
    assert client.post('/api/payroll/settings',headers=headers('admin'),json=config(**change)).status_code==422


def test_policy_profiles_are_director_only_and_optimistically_versioned(setup):
    client,_=setup
    for uid in ('manager-a','employee-1'):
        assert client.get('/api/payroll/settings?month='+MONTH,headers=headers(uid)).status_code==403
        assert client.post('/api/payroll/settings',headers=headers(uid),json=config()).status_code==403
        assert client.patch('/api/payroll/profiles/employee-1',headers=headers(uid),json={'started_on':'2025-01-01','expected_version':0}).status_code==403
    first=configure(client)
    assert client.post('/api/payroll/settings',headers=headers('admin'),json=config()).status_code==409
    second=configure(client,expected_version=1,employees={'employee-1':{'penalty':100000,'penalty_reason':'Lý do điều chỉnh tháng'}})
    assert first['id']!=second['id'] and second['version']==2
    profile(client)
    assert client.patch('/api/payroll/profiles/employee-1',headers=headers('admin'),json={'started_on':'2025-01-01','expected_version':0}).status_code==409


def test_salary_privacy_and_managers_current_reporting_scope(setup):
    client,_=setup
    assert client.get('/api/payroll?month='+MONTH).status_code==401
    own=client.get('/api/payroll?month='+MONTH,headers=headers('employee-1')).json()['statements']
    assert [r['employee_uid'] for r in own]==['employee-1']
    assert client.get('/api/payroll/employees/employee-2?month='+MONTH,headers=headers('employee-1')).status_code==403
    assert client.get('/api/payroll/employees/employee-north?month='+MONTH,headers=headers('manager-a')).status_code==403
    assert {r['employee_uid'] for r in client.get('/api/payroll?month='+MONTH,headers=headers('manager-a')).json()['statements']}=={'manager-a','employee-1','employee-2'}
    assert close(client,viewer='employee-1').status_code==403
    main.org.save_assignment('employee-1','employee','north','hn')
    assert client.get('/api/payroll/employees/employee-1?month='+MONTH,headers=headers('manager-a')).status_code==403


def test_stale_preview_checks_salary_inputs_while_training_updates_are_independent(setup):
    client,_=setup
    configure(client)
    profile(client)
    stale=preview(client)['fingerprint']
    configure(client,expected_version=1,rates={'A':300,'B':200,'C':100})
    assert close(client,fingerprint=stale).status_code==409
    stale=preview(client)['fingerprint']
    profile(client,started='2024-01-01',version=1)
    assert close(client,fingerprint=stale).status_code==409
    stale=preview(client)['fingerprint']
    sale(client)
    assert close(client,fingerprint=stale).status_code==409
    stale=preview(client)['fingerprint']
    course(client)
    assert close(client,fingerprint=stale).status_code==200


def test_final_salary_keeps_evidence_after_policy_training_and_revenue_changes(setup):
    client,_=setup
    configure(client)
    profile(client)
    order_id,_=sale(client)
    training_id=course(client)
    assert close(client).status_code==200
    saved=preview(client,viewer='admin')
    assert close(client).status_code==409
    configure(client,expected_version=1,employees={},rates={'A':500,'B':300,'C':100})
    profile(client,started='2020-01-01',version=1)
    client.patch(f'/api/training/{training_id}/attendance/employee-1',headers=headers('manager-a'),json={'attended':True})
    client.post(f'/api/sales/orders/{order_id}/reopen',headers=headers('admin'),json={'reason':'Kiểm tra lại chứng từ'})
    frozen=preview(client,viewer='admin')
    assert frozen['total']==saved['total'] and frozen['commission_lines']==saved['commission_lines']
    body={'month':MONTH,'statement_id':saved['statement_id'],'reason':'Điều chỉnh dữ liệu tháng'}
    assert client.post('/api/payroll/employees/employee-1/reopen',headers=headers('manager-a'),json=body).status_code==403
    assert client.post('/api/payroll/employees/employee-1/reopen',headers=headers('admin'),json={**body,'reason':'x'}).status_code==422
    assert client.post('/api/payroll/employees/employee-1/reopen',headers=headers('admin'),json=body).status_code==200
    assert confirm_one(client,order_id).status_code==200
    assert close(client).status_code==200
    updated=preview(client)
    assert updated['statement_version']==2 and updated['total']==7050000
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM payroll_statements').fetchone()['n']==2


def test_two_managers_cannot_finalize_the_same_employee_twice(setup):
    client,users=setup
    configure(client)
    profile(client)
    claims=main.org.save_assignment('manager-c','regionalManager','south',None)
    users['manager-c']=record('manager-c',{**claims,'active':True})
    fingerprint=preview(client)['fingerprint']
    def action(uid):
        try:
            payroll.close(SimpleNamespace(uid=uid), 'employee-1',payroll.CloseInput(month=MONTH,fingerprint=fingerprint))
            return 200
        except HTTPException as e:
            return e.status_code
    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(action,['manager-a','manager-c']))==[200,409]


def test_training_finish_is_director_only_validated_and_idempotent(setup):
    client,_=setup
    training_id=course(client,ends=None)
    body={'ends_at':'2026-11-15T10:00:00+07:00'}
    path=f'/api/training/{training_id}/finish'
    assert client.post(path,headers=headers('manager-a'),json=body).status_code==403
    assert client.post(path,headers=headers('admin'),json={'ends_at':'2026-11-14T10:00:00+07:00'}).status_code==422
    assert client.post(path,headers=headers('admin'),json={'ends_at':'2099-01-01T10:00:00+07:00'}).status_code==422
    assert client.post(path,headers=headers('admin'),json=body).status_code==200
    assert client.post(path,headers=headers('admin'),json=body).status_code==200
    assert client.post(path,headers=headers('admin'),json={'ends_at':'2026-11-15T11:00:00+07:00'}).status_code==409
