from concurrent.futures import ThreadPoolExecutor
from datetime import date
import pytest
from fastapi import HTTPException

from app import main, kpi
from test_employees import api, HEADERS, record

MONTH = '2026-12'


@pytest.fixture
def setup(api, monkeypatch):
    client, users = api
    monkeypatch.setattr(kpi, 'firebase_app', lambda: None)
    users['admin'].custom_claims['role'] = 'director'
    with main.org.database() as c:
        c.execute("INSERT INTO regions VALUES('north','NORTH','Miền Bắc')")
        c.execute("INSERT INTO stores VALUES('hn','HN','Hà Nội','Hà Nội','north')")
        c.execute("INSERT INTO stores VALUES('q1','Q1','Quận 1','Quận 1','south')")
    for uid, role, region, store in [('manager-a','regionalManager','south',None),
            ('manager-b','regionalManager','north',None), ('employee-1','employee','south','q7'),
            ('employee-2','employee','south','q1'), ('employee-north','employee','north','hn')]:
        claims = main.org.save_assignment(uid, role, region, store)
        users[uid] = record(uid, {**claims, 'active': True, 'admin': False})
    return client, users


def headers(uid):
    return {'Authorization': f'Bearer {uid}'}


def set_amount(client, path, amount, uid='admin', month=MONTH):
    return client.patch('/api/kpi/' + path, headers=headers(uid), json={'month': month, 'amount': amount})


def test_monthly_director_manager_employee_flow_and_remaining_budget(setup):
    client, _ = setup
    assert set_amount(client, 'plan', 1000).status_code == 200
    assert set_amount(client, 'managers/manager-a', 700).status_code == 200
    assert set_amount(client, 'managers/manager-b', 200).status_code == 200
    assert set_amount(client, 'employees/employee-1', 400, 'manager-a').status_code == 200
    assert set_amount(client, 'employees/employee-2', 200, 'manager-a').status_code == 200
    director = client.get(f'/api/kpi?month={MONTH}', headers=HEADERS).json()
    assert (director['total'], director['allocated'], director['remaining']) == (1000, 900, 100)
    manager = client.get(f'/api/kpi?month={MONTH}', headers=headers('manager-a')).json()
    assert (manager['total'], manager['allocated'], manager['remaining']) == (700, 600, 100)
    assert {p['uid'] for p in manager['recipients']} == {'employee-1','employee-2'}
    assert {p['store_id'] for p in manager['recipients']} == {'q7','q1'}
    employee = client.get(f'/api/kpi?month={MONTH}', headers=headers('employee-1')).json()
    assert employee['total'] == 400 and employee['recipients'] == []
    assert len(employee['sources']) == 1


def test_overallocation_and_parent_reduction_are_atomic(setup):
    client, _ = setup
    set_amount(client, 'plan', 1000)
    set_amount(client, 'managers/manager-a', 700)
    assert set_amount(client, 'managers/manager-b', 301).status_code == 409
    assert set_amount(client, 'plan', 699).status_code == 409
    set_amount(client, 'employees/employee-1', 600, 'manager-a')
    assert set_amount(client, 'employees/employee-2', 101, 'manager-a').status_code == 409
    assert set_amount(client, 'managers/manager-a', 599).status_code == 409
    assert client.get(f'/api/kpi?month={MONTH}', headers=HEADERS).json()['allocated'] == 700


def test_scope_and_roles_are_enforced_server_side(setup):
    client, _ = setup
    set_amount(client, 'plan', 1000)
    set_amount(client, 'managers/manager-a', 700)
    assert set_amount(client, 'plan', 1000, 'manager-a').status_code == 403
    assert set_amount(client, 'managers/manager-b', 100, 'manager-a').status_code == 403
    assert set_amount(client, 'employees/employee-1', 100, 'admin').status_code == 403
    assert set_amount(client, 'employees/employee-north', 100, 'manager-a').status_code == 403
    assert set_amount(client, 'employees/employee-2', 100, 'employee-1').status_code == 403
    assert client.get(f'/api/kpi?month={MONTH}').status_code == 401


def test_months_are_independent_and_zero_recalls_allocation(setup):
    client, _ = setup
    assert set_amount(client, 'managers/manager-a', 100).status_code == 409
    set_amount(client, 'plan', 1000)
    assert set_amount(client, 'employees/employee-1', 100, 'manager-a').status_code == 409
    set_amount(client, 'managers/manager-a', 500)
    set_amount(client, 'employees/employee-1', 300, 'manager-a')
    set_amount(client, 'employees/employee-1', 0, 'manager-a')
    assert set_amount(client, 'managers/manager-a', 0).status_code == 200
    assert set_amount(client, 'plan', 0).status_code == 200
    next_month = client.get('/api/kpi?month=2027-01', headers=HEADERS).json()
    assert next_month['exists'] is False and next_month['total'] == 0


@pytest.mark.parametrize('value', [-1, 1.5, True, '1000', kpi.MAX_AMOUNT+1])
def test_amounts_are_nonnegative_whole_vnd(setup, value):
    client, _ = setup
    assert set_amount(client, 'plan', value).status_code == 422


def test_month_validation(setup):
    client, _ = setup
    assert client.get('/api/kpi?month=2026-13', headers=HEADERS).status_code == 422
    assert set_amount(client, 'plan', 100, month='2026-12-15').status_code == 422


def test_current_kpi_prevents_assignment_changes_and_store_transfer(setup):
    client, _ = setup
    month = kpi.current_month().strftime('%Y-%m')
    set_amount(client, 'plan', 1000, month=month)
    set_amount(client, 'managers/manager-a', 500, month=month)
    set_amount(client, 'employees/employee-1', 200, 'manager-a', month=month)
    assert client.delete('/api/admin/employees/employee-1', headers=HEADERS).status_code == 409
    assert client.delete('/api/admin/employees/manager-a', headers=HEADERS).status_code == 409
    assert client.patch('/api/admin/stores/q7/region', headers=HEADERS, json={'region_id':'north'}).status_code == 409
    body = {'username':'nv001','name':'Tên mới','role':'employee','region_id':'south','store_id':'q1'}
    assert client.patch('/api/admin/employees/employee-1', headers=HEADERS, json=body).status_code == 409
    body['store_id']='q7'
    assert client.patch('/api/admin/employees/employee-1', headers=HEADERS, json=body).status_code == 200


def test_concurrent_allocations_cannot_overdraw_company_budget(setup):
    client, users = setup
    set_amount(client, 'plan', 100)
    actor = main.SimpleNamespace(uid='admin', claims=users['admin'].custom_claims)
    def assign(uid):
        try:
            kpi.set_manager(actor, uid, date(2026,12,1), 80)
            return 200
        except HTTPException as error:
            return error.status_code
    with ThreadPoolExecutor(max_workers=2) as executor:
        statuses = list(executor.map(assign, ['manager-a','manager-b']))
    assert sorted(statuses) == [200,409]
    assert client.get(f'/api/kpi?month={MONTH}', headers=HEADERS).json()['allocated'] == 80


def test_multiple_managers_contribute_to_employee_total_without_sharing_their_budgets(setup):
    client, users = setup
    claims = main.org.save_assignment('manager-c', 'regionalManager', 'south', None)
    users['manager-c'] = record('manager-c', {**claims, 'active': True})
    set_amount(client, 'plan', 1000)
    set_amount(client, 'managers/manager-a', 500)
    set_amount(client, 'managers/manager-c', 300)
    set_amount(client, 'employees/employee-1', 200, 'manager-a')
    set_amount(client, 'employees/employee-1', 100, 'manager-c')
    employee = client.get(f'/api/kpi?month={MONTH}', headers=headers('employee-1')).json()
    assert employee['total'] == 300 and len(employee['sources']) == 2
    own = client.get(f'/api/kpi?month={MONTH}', headers=headers('manager-a')).json()
    assert own['allocated'] == 200 and own['remaining'] == 300


def test_inactive_recipient_can_have_existing_allocation_recalled_without_increasing_it(setup):
    client, users = setup
    set_amount(client, 'plan', 1000)
    set_amount(client, 'managers/manager-a', 500)
    set_amount(client, 'employees/employee-1', 200, 'manager-a')
    users['employee-1'].disabled = True
    assert set_amount(client, 'employees/employee-1', 300, 'manager-a').status_code == 403
    assert set_amount(client, 'employees/employee-1', 100, 'manager-a').status_code == 200
    assert set_amount(client, 'employees/employee-1', 0, 'manager-a').status_code == 200
    users['manager-a'].disabled = True
    assert set_amount(client, 'managers/manager-a', 0).status_code == 200


def test_historical_target_keeps_original_store_after_employee_moves(setup):
    client, _ = setup
    month = '2020-01'
    set_amount(client, 'plan', 1000, month=month)
    set_amount(client, 'managers/manager-a', 500, month=month)
    set_amount(client, 'employees/employee-1', 200, 'manager-a', month=month)
    main.org.save_assignment('employee-1', 'employee', 'south', 'q1')
    view = client.get('/api/kpi?month='+month, headers=headers('manager-a')).json()
    entry = next(r for r in view['recipients'] if r['uid'] == 'employee-1')
    assert entry['store_id'] == 'q7' and entry['available'] is False
    assert set_amount(client, 'employees/employee-1', 300, 'manager-a', month=month).status_code == 409
    assert set_amount(client, 'employees/employee-1', 0, 'manager-a', month=month).status_code == 200
