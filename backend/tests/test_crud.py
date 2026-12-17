import pytest
from firebase_admin import auth, exceptions
from app import main
from test_employees import api, HEADERS, DRAFT, record


def details(**changes):
    return {key: value for key, value in {**DRAFT, **changes}.items() if key != 'password'}


def test_region_edit_preserves_id_and_code_and_delete_rejects_references(api):
    client, _ = api
    result = client.patch('/api/admin/regions/south', headers=HEADERS, json={'code': 'SOUTH', 'name': 'Khu vực phía Nam'})
    assert result.status_code == 200 and result.json()['id'] == 'south'
    assert result.json()['name'] == 'Khu vực phía Nam'
    assert client.delete('/api/admin/regions/south', headers=HEADERS).status_code == 409
    assert client.patch('/api/admin/regions/south', headers=HEADERS, json={'code': 'OTHER', 'name': 'Tên mới'}).status_code == 409
    assert client.delete('/api/admin/stores/q7', headers=HEADERS).status_code == 200
    assert client.delete('/api/admin/regions/south', headers=HEADERS).status_code == 200


def test_manager_assignment_blocks_region_delete_even_with_no_stores(api):
    client, _ = api
    client.post('/api/admin/regions', headers=HEADERS, json={'code': 'NORTH', 'name': 'Miền Bắc'})
    main.org.save_assignment('manager', 'regionalManager', 'north', None)
    assert client.delete('/api/admin/regions/north', headers=HEADERS).status_code == 409


def test_store_edit_moves_employees_without_changing_store_identity(api):
    client, users = api
    claims = main.org.save_assignment('employee-1', 'employee', 'south', 'q7')
    users['employee-1'].custom_claims = {**claims, 'active': True}
    client.post('/api/admin/regions', headers=HEADERS, json={'code': 'NORTH', 'name': 'Miền Bắc'})
    body = {'code': 'Q7', 'name': 'Điểm bán mới', 'address': 'Địa chỉ mới', 'region_id': 'north', 'latitude': 10.729, 'longitude': 106.721}
    result = client.patch('/api/admin/stores/q7', headers=HEADERS, json=body)
    assert result.status_code == 200 and result.json()['id'] == 'q7'
    current = client.get('/api/me', headers={'Authorization': 'Bearer employee-1'}).json()
    assert current['regionId'] == 'north' and current['storeName'] == 'Điểm bán mới'
    assert client.patch('/api/admin/stores/q7', headers=HEADERS, json={**body, 'region_id': None}).status_code == 409
    assert client.delete('/api/admin/stores/q7', headers=HEADERS).status_code == 409


def test_employee_update_preserves_uid_disabled_state_and_password(api):
    client, users = api
    users['employee-1'].disabled = True
    result = client.patch('/api/admin/employees/employee-1', headers=HEADERS,
                          json=details(username='updated_user', name='Tên nhân viên mới'))
    assert result.status_code == 200
    assert result.json()['uid'] == 'employee-1' and result.json()['username'] == 'updated_user'
    assert result.json()['store_id'] == 'q7' and result.json()['enabled'] is False
    assert 'password' not in auth.update_user.call_args.kwargs
    result = client.patch('/api/admin/employees/employee-1', headers=HEADERS,
                          json=details(role='regionalManager', store_id=None))
    assert result.status_code == 200 and result.json()['role'] == 'regionalManager'
    assert users['employee-1'].custom_claims['managedRegionIds'] == ['south']
    with main.org.database() as connection:
        row = connection.execute('SELECT * FROM assignments WHERE uid=%s', ('employee-1',)).fetchone()
        assert row['role'] == 'regionalManager' and row['store_id'] is None


def test_duplicate_username_edit_rolls_back_assignment(api):
    client, _ = api
    auth.update_user.side_effect = auth.EmailAlreadyExistsError('duplicate', None, None)
    assert client.patch('/api/admin/employees/employee-1', headers=HEADERS, json=details()).status_code == 409
    with main.org.database() as connection:
        assert connection.execute('SELECT * FROM assignments WHERE uid=%s', ('employee-1',)).fetchone() is None


def test_failed_firebase_update_restores_profile_and_rolls_back_postgres(api):
    client, users = api
    original_name = users['employee-1'].display_name
    original_claims = dict(users['employee-1'].custom_claims)
    standard_update = auth.update_user.side_effect
    calls = 0
    def fail_once(uid, **kwargs):
        nonlocal calls
        calls += 1
        result = standard_update(uid, **kwargs)
        if calls == 1:
            raise exceptions.UnavailableError('network failed after update')
        return result
    auth.update_user.side_effect = fail_once
    assert client.patch('/api/admin/employees/employee-1', headers=HEADERS, json=details(name='Changed')).status_code == 503
    assert users['employee-1'].display_name == original_name
    assert users['employee-1'].custom_claims == original_claims
    with main.org.database() as connection:
        assert connection.execute('SELECT * FROM assignments WHERE uid=%s', ('employee-1',)).fetchone() is None


def test_delete_employee_removes_firebase_identity_and_assignment(api):
    client, users = api
    main.org.save_assignment('employee-1', 'employee', 'south', 'q7')
    assert client.delete('/api/admin/employees/employee-1', headers=HEADERS).status_code == 200
    assert 'employee-1' not in users
    with main.org.database() as connection:
        assert connection.execute('SELECT * FROM assignments WHERE uid=%s', ('employee-1',)).fetchone() is None
    assert client.delete('/api/admin/stores/q7', headers=HEADERS).status_code == 200


def test_failed_firebase_delete_preserves_existing_assignment(api):
    client, users = api
    main.org.save_assignment('employee-1', 'employee', 'south', 'q7')
    auth.delete_user.side_effect = exceptions.UnavailableError('unavailable')
    assert client.delete('/api/admin/employees/employee-1', headers=HEADERS).status_code == 503
    assert 'employee-1' in users
    with main.org.database() as connection:
        assert connection.execute('SELECT * FROM assignments WHERE uid=%s', ('employee-1',)).fetchone() is not None


@pytest.mark.parametrize('method,path,body', [
    ('PATCH', '/api/admin/regions/south', {'code': 'SOUTH', 'name': 'Tên mới'}),
    ('DELETE', '/api/admin/regions/south', None),
    ('PATCH', '/api/admin/stores/q7', {'code': 'Q7', 'name': 'Điểm bán', 'address': 'Địa chỉ'}),
    ('DELETE', '/api/admin/stores/q7', None),
    ('PATCH', '/api/admin/employees/employee-1', details()),
    ('DELETE', '/api/admin/employees/employee-1', None),
])
def test_every_edit_delete_endpoint_is_admin_only(api, method, path, body):
    client, users = api
    users['manager'] = record('manager', {'active': True, 'role': 'regionalManager'})
    for token in ('employee-1', 'manager'):
        assert client.request(method, path, headers={'Authorization': f'Bearer {token}'}, json=body).status_code == 403
    assert client.request(method, path, json=body).status_code == 401


def test_admin_and_self_cannot_be_edited_or_deleted_through_employee_api(api):
    client, users = api
    users['other-admin'] = record('other-admin', {'active': True, 'admin': True, 'role': 'director'})
    for uid in ('admin', 'other-admin'):
        assert client.patch(f'/api/admin/employees/{uid}', headers=HEADERS, json=details()).status_code == 403
        assert client.delete(f'/api/admin/employees/{uid}', headers=HEADERS).status_code == 403
