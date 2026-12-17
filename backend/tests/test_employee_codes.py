from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest
from alembic import command
from alembic.config import Config
from firebase_admin import auth, exceptions

from app import main
from test_employees import api, HEADERS, DRAFT, record
from test_crud import details


def test_creation_assigns_server_code_and_profile_returns_it(api):
    client,_=api
    result=client.post('/api/admin/employees',headers=HEADERS,json=DRAFT)
    assert result.status_code==201
    assert result.json()['employee_code']=='NV000001'
    uid=result.json()['uid']
    assert client.get('/api/me',headers={'Authorization':'Bearer '+uid}).json()['employeeCode']=='NV000001'
    assert client.get('/api/employees',headers=HEADERS).json()['employees'][-1]['employee_code']=='NV000001'
    assert 'employeeCode' not in auth.set_custom_user_claims.call_args.args[1]
    with main.org.database() as c:
        assert c.execute('SELECT code FROM employee_identifiers WHERE uid=%s',(uid,)).fetchone()['code']=='NV000001'


@pytest.mark.parametrize('field',['employee_code','employeeCode','employee_number'])
def test_code_cannot_be_selected_by_the_client(api,field):
    client,_=api
    result=client.post('/api/admin/employees',headers=HEADERS,json={**DRAFT,field:'NV999999'})
    assert result.status_code==422
    auth.create_user.assert_not_called()


def test_code_stays_the_same_after_rename_promotion_lock_and_store_changes(api):
    client,users=api
    claims=main.org.save_assignment('employee-1','employee','south','q7')
    users['employee-1'].custom_claims={**claims,'active':True}
    code=main.org.employee_code('employee-1')
    changed=client.patch('/api/admin/employees/employee-1',headers=HEADERS,json=details(username='renamed',name='Tên mới'))
    assert changed.status_code==200 and changed.json()['employee_code']==code
    promoted=client.patch('/api/admin/employees/employee-1',headers=HEADERS,json=details(username='renamed',role='regionalManager',store_id=None))
    assert promoted.status_code==200 and promoted.json()['employee_code']==code
    for enabled in [False,True]:
        result=client.patch('/api/admin/employees/employee-1/status',headers=HEADERS,json={'enabled':enabled})
        assert result.status_code==200 and result.json()['employee_code']==code


def test_deleted_codes_are_retained_and_never_reassigned(api):
    client,_=api
    main.org.save_assignment('employee-1','employee','south','q7')
    old=main.org.employee_code('employee-1')
    assert client.delete('/api/admin/employees/employee-1',headers=HEADERS).status_code==200
    assert main.org.employee_code('employee-1')==old
    result=client.post('/api/admin/employees',headers=HEADERS,json=DRAFT)
    assert result.status_code==201 and result.json()['employee_code']!=old


def test_failed_provisioning_rolls_back_assignment_and_code_but_does_not_reuse_number(api):
    client,_=api
    auth.set_custom_user_claims.side_effect=exceptions.UnavailableError('test failure')
    assert client.post('/api/admin/employees',headers=HEADERS,json=DRAFT).status_code==503
    with main.org.database() as c:
        assert c.execute('SELECT 1 FROM employee_identifiers').fetchone() is None
        assert c.execute('SELECT 1 FROM assignments').fetchone() is None
    auth.set_custom_user_claims.side_effect=None
    assert client.post('/api/admin/employees',headers=HEADERS,json=DRAFT).json()['employee_code']=='NV000002'


def test_parallel_allocations_are_unique_and_repeated_allocations_are_stable():
    def allocate(uid):
        with main.org.database() as c:
            return main.org.ensure_employee_code(c,uid)
    uids=[f'worker-{i}' for i in range(16)]
    with ThreadPoolExecutor(max_workers=8) as pool:
        codes=list(pool.map(allocate,uids))
        same=list(pool.map(allocate,['one-person']*8))
    assert len(set(codes))==len(uids)
    assert len(set(same))==1
    assert codes==[allocate(uid) for uid in uids]


def test_codes_do_not_truncate_after_six_digits():
    with main.org.database() as c:
        c.execute("SELECT setval(pg_get_serial_sequence('employee_identifiers','employee_number'),999999)")
        assert main.org.ensure_employee_code(c,'millionth')=='NV1000000'
        assert main.org.ensure_employee_code(c,'next')=='NV1000001'


def test_migration_backfills_existing_staff_without_changing_assignments(api):
    main.org.save_assignment('employee-1','employee','south','q7')
    main.org.save_assignment('manager-1','regionalManager','south',None)
    config=Config(str(Path(__file__).resolve().parents[1]/'alembic.ini'))
    command.downgrade(config,'0011_report_editing')
    with main.org.database() as c:
        before=c.execute('SELECT * FROM assignments ORDER BY uid').fetchall()
    command.upgrade(config,'head')
    with main.org.database() as c:
        after=c.execute('SELECT * FROM assignments ORDER BY uid').fetchall()
        rows=c.execute('SELECT uid,code FROM employee_identifiers ORDER BY uid').fetchall()
    assert before==after
    assert [r['uid'] for r in rows]==['employee-1','manager-1']
    assert [r['code'] for r in rows]==['NV000001','NV000002']
