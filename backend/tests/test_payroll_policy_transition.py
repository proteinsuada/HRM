import pytest
from psycopg.types.json import Jsonb

from app import main
from test_payroll import setup, sales_setup, org_setup, api, configure, config, profile, preview, close, course
from test_manager_payroll import configure_manager, settings, manager_preview
from test_kpi import headers

MONTH='2026-11'


def test_employee_penalties_are_individual_and_default_to_zero_for_other_staff(setup):
    client,_=setup
    configure(client,employees={
        'employee-1':{'penalty':100000,'penalty_reason':'Chậm báo cáo tháng'},
        'employee-2':{'penalty':50000,'penalty_reason':'Báo cáo thiếu nội dung'}})
    profile(client)
    profile(client,uid='employee-2')
    first=preview(client)
    second=preview(client,uid='employee-2')
    assert first['total']==5900000 and second['total']==5950000
    assert first['penalty_reason']=='Chậm báo cáo tháng' and second['penalty_reason']=='Báo cáo thiếu nội dung'
    assert preview(client,uid='employee-north',viewer='admin')['employee_penalty']==0
    rejected=client.post('/api/payroll/settings',headers=headers('admin'),json=config(expected_version=1,
        employees={'manager-a':{'penalty':100000,'penalty_reason':'Sai loại tài khoản'}}))
    assert rejected.status_code==422
    configure(client,month='2026-12',employees={})
    assert preview(client,month='2026-12')['employee_penalty']==0


def test_personal_penalty_change_invalidates_preview_and_finalized_reason_stays_frozen(setup):
    client,_=setup
    configure(client)
    profile(client)
    fingerprint=preview(client)['fingerprint']
    configure(client,expected_version=1,employees={'employee-1':{'penalty':150000,'penalty_reason':'Điều chỉnh phạt tháng'}})
    assert close(client,fingerprint=fingerprint).status_code==409
    assert close(client).status_code==200
    saved=preview(client)
    configure(client,expected_version=2,employees={})
    frozen=preview(client)
    assert frozen['employee_penalty']==150000 and frozen['penalty_reason']=='Điều chỉnh phạt tháng'
    assert frozen['total']==saved['total'] and frozen['statement_id']==saved['statement_id']


@pytest.mark.parametrize('second_rate,expected',[(75,75),(150,None)])
def test_legacy_manager_rates_require_review_without_guessing_a_conflicting_shared_rate(setup,second_rate,expected):
    client,_=setup
    legacy={'tiers':settings()['tiers'],'managers':{
        'manager-a':{'rate_bps':75,'penalty':100000,'penalty_reason':'Khoản phạt cũ'},
        'manager-b':{'rate_bps':second_rate,'penalty':0,'penalty_reason':''}}}
    with main.org.database() as c:
        c.execute('''INSERT INTO manager_payroll_policies(id,month,version,settings,created_by,created_by_name)
            VALUES('legacy-manager',%s,1,%s,'admin','Director')''',(MONTH+'-01',Jsonb(legacy)))
    profile(client,uid='manager-a')
    response=client.get('/api/payroll/manager-settings?month='+MONTH,headers=headers('admin')).json()['policy']
    assert response['requires_review'] and response['settings']['rate_bps']==expected
    assert 'rate_bps' not in response['settings']['managers']['manager-a']
    assert not manager_preview(client)['can_close']
    with main.org.database() as c:
        assert c.execute("SELECT settings FROM manager_payroll_policies WHERE id='legacy-manager'").fetchone()['settings']==legacy
    configure_manager(client,expected_version=1,rate_bps=100,managers={'manager-a':{'penalty':100000,'penalty_reason':'Khoản phạt cũ'}})
    assert manager_preview(client)['can_close']
    assert manager_preview(client)['manager_rate_bps']==100


def test_legacy_employee_policy_keeps_history_but_needs_resave_for_personal_penalties(setup):
    client,_=setup
    legacy={key:value for key,value in config().items() if key not in ('month','expected_version','employees')}
    legacy['training_penalty']=400000
    with main.org.database() as c:
        c.execute('''INSERT INTO payroll_policies(id,month,version,settings,created_by,created_by_name)
            VALUES('legacy-staff',%s,1,%s,'admin','Director')''',(MONTH+'-01',Jsonb(legacy)))
    profile(client)
    course(client)
    draft=preview(client)
    assert not draft['can_close'] and draft['employee_penalty']==0 and draft['training_deduction']==0
    response=client.get('/api/payroll/settings?month='+MONTH,headers=headers('admin')).json()['policy']
    assert response['requires_review'] and response['settings']['employees']=={}
    configure(client,expected_version=1,employees={'employee-1':{'penalty':150000,'penalty_reason':'Khoản phạt cá nhân'}})
    assert preview(client)['total']==5850000 and preview(client)['can_close']
    snapshot={'month':MONTH,'employee_uid':'employee-1','employee_name':'Archived employee','store_name':'Quận 7',
        'policy_id':'legacy-staff','policy_version':1,'base_salary':6000000,'commission':0,'training_deduction':400000,
        'total':5600000,'training_lines':[],'commission_lines':[],'errors':[]}
    with main.org.database() as c:
        assert c.execute("SELECT settings FROM payroll_policies WHERE id='legacy-staff'").fetchone()['settings']==legacy
        c.execute('''INSERT INTO payroll_statements(id,month,employee_uid,version,snapshot,closed_by,closed_by_name)
            VALUES('old-training-salary',%s,'employee-1',1,%s,'admin','Director')''',(MONTH+'-01',Jsonb(snapshot)))
    archived=preview(client,viewer='employee-1')
    assert archived['total']==5600000 and archived['training_deduction']==400000
    assert archived.get('deduction_mode') is None and archived['status']=='closed'
