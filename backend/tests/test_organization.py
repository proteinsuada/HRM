from app import main
from test_employees import api, HEADERS, DRAFT, record
from firebase_admin import auth
import json


def test_admin_creates_regions_stores_and_assigns_existing_store(api):
    client, _ = api
    response = client.post('/api/admin/regions', headers=HEADERS, json={'code': 'NORTH', 'name': 'Miền Bắc'})
    assert response.status_code == 201
    assert response.json()['id'] == 'north'
    assert client.post('/api/admin/regions', headers=HEADERS, json={'code': 'north', 'name': 'Trùng mã'}).status_code == 409
    response = client.post('/api/admin/stores', headers=HEADERS, json={'code': 'HN01', 'name': 'Hà Nội 1', 'address': 'Cầu Giấy', 'latitude': 21.03, 'longitude': 105.8})
    assert response.status_code == 201 and response.json()['region_id'] is None
    response = client.patch('/api/admin/stores/hn01/region', headers=HEADERS, json={'region_id': 'north'})
    assert response.status_code == 200 and response.json()['region_name'] == 'Miền Bắc'
    result = client.get('/api/organization', headers=HEADERS).json()
    assert len(result['regions']) == 2 and len(result['stores']) == 2
    # A new connection observes committed data, without depending on process memory.
    with main.org.database() as connection:
        assert main.org.store(connection, 'hn01')['region_id'] == 'north'


def test_organization_writes_are_admin_only(api):
    client, _ = api
    employee = {'Authorization': 'Bearer employee-1'}
    for path, body in [('/api/admin/regions', {'code': 'NORTH', 'name': 'Bắc'}),
                       ('/api/admin/stores', {'code': 'ABC', 'name': 'Cửa hàng', 'address': 'Địa chỉ'})]:
        assert client.post(path, headers=employee, json=body).status_code == 403
        assert client.post(path, json=body).status_code == 401
    assert client.patch('/api/admin/stores/q7/region', headers=employee, json={'region_id': None}).status_code == 403


def test_invalid_store_region_and_missing_employee_store_rejected_before_firebase(api):
    client, _ = api
    assert client.post('/api/admin/employees', headers=HEADERS, json={**DRAFT, 'store_id': None}).status_code == 422
    assert client.post('/api/admin/employees', headers=HEADERS, json={**DRAFT, 'region_id': 'missing'}).status_code == 404
    client.post('/api/admin/regions', headers=HEADERS, json={'code': 'NORTH', 'name': 'Miền Bắc'})
    assert client.post('/api/admin/employees', headers=HEADERS, json={**DRAFT, 'region_id': 'north'}).status_code == 422
    assert client.post('/api/admin/employees', headers=HEADERS, json={**DRAFT, 'role': 'regionalManager'}).status_code == 422
    auth.create_user.assert_not_called()


def test_manager_creation_assigns_entire_region_not_one_store(api):
    client, _ = api
    response = client.post('/api/admin/employees', headers=HEADERS, json={**DRAFT, 'role': 'regionalManager', 'store_id': None})
    assert response.status_code == 201
    claims = auth.set_custom_user_claims.call_args.args[1]
    assert claims['role'] == 'regionalManager' and claims['managedRegionIds'] == ['south']
    assert claims['storeId'] == '' and claims['admin'] is False


def test_manager_and_employee_scopes_follow_store_region_changes(api):
    client, users = api
    client.post('/api/admin/regions', headers=HEADERS, json={'code': 'NORTH', 'name': 'Miền Bắc'})
    for uid, role, region, store in [('employee-1', 'employee', 'south', 'q7'),
                                     ('manager-south', 'regionalManager', 'south', None),
                                     ('manager-north', 'regionalManager', 'north', None)]:
        claims = main.org.save_assignment(uid, role, region, store)
        users[uid] = record(uid, {**claims, 'active': True, 'admin': False})
    south = {'Authorization': 'Bearer manager-south'}
    north = {'Authorization': 'Bearer manager-north'}
    employee = {'Authorization': 'Bearer employee-1'}
    assert [s['id'] for s in client.get('/api/organization', headers=south).json()['stores']] == ['q7']
    assert client.get('/api/organization', headers=north).json()['stores'] == []
    assert [s['id'] for s in client.get('/api/organization', headers=employee).json()['stores']] == ['q7']
    assert client.patch('/api/admin/stores/q7/region', headers=HEADERS, json={'region_id': None}).status_code == 409
    assert client.patch('/api/admin/stores/q7/region', headers=HEADERS, json={'region_id': 'north'}).status_code == 200
    assert client.get('/api/organization', headers=south).json()['stores'] == []
    assert [s['id'] for s in client.get('/api/organization', headers=north).json()['stores']] == ['q7']
    assert client.get('/api/me', headers=employee).json()['regionId'] == 'north'
    assert client.get('/api/me', headers=employee).json()['storeId'] == 'q7'
    assert not any(e['uid'] == 'employee-1' for e in client.get('/api/employees', headers=south).json()['employees'])
    assert any(e['uid'] == 'employee-1' for e in client.get('/api/employees', headers=north).json()['employees'])
    assert client.get('/api/employees', headers=employee).status_code == 403


def test_new_stores_in_region_are_automatically_visible_to_manager(api):
    client, users = api
    claims = main.org.save_assignment('manager', 'regionalManager', 'south', None)
    users['manager'] = record('manager', {**claims, 'active': True})
    headers = {'Authorization': 'Bearer manager'}
    assert client.post('/api/admin/stores', headers=HEADERS, json={'code': 'Q1', 'name': 'Quận 1', 'address': 'Quận 1', 'region_id': 'south', 'latitude': 10.77, 'longitude': 106.7}).status_code == 201
    assert {s['id'] for s in client.get('/api/organization', headers=headers).json()['stores']} == {'q7', 'q1'}


def test_long_unicode_names_do_not_exceed_firebase_custom_claim_limit(api):
    client, _ = api
    with main.org.database() as connection:
        connection.execute('UPDATE regions SET name=%s WHERE id=%s', ('ắ' * 80, 'south'))
        connection.execute('UPDATE stores SET name=%s WHERE id=%s', ('ế' * 80, 'q7'))
    response = client.post('/api/admin/employees', headers=HEADERS, json=DRAFT)
    assert response.status_code == 201
    assert response.json()['region_name'] == 'ắ' * 80
    assert len(json.dumps(auth.set_custom_user_claims.call_args.args[1]).encode('utf-8')) < 1000
