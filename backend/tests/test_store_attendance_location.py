from pathlib import Path

import psycopg
import pytest
from alembic import command
from alembic.config import Config
from firebase_admin import auth

from app import main
from test_employees import api, HEADERS, DRAFT, record


STORE = {'code': 'HN01', 'name': 'Điểm bán Hà Nội', 'address': 'Cầu Giấy',
         'region_id': 'south', 'latitude': 21.028511, 'longitude': 105.804817}


def test_store_gps_persists_and_employee_automatically_inherits_current_store(api):
    client, users = api
    response = client.post('/api/admin/stores', headers=HEADERS, json=STORE)
    assert response.status_code == 201
    assert response.json()['attendance_radius_meters'] == 100
    with main.org.database() as connection:
        saved = main.org.store(connection, 'hn01')
        assert saved['latitude'] == STORE['latitude']
        assert saved['longitude'] == STORE['longitude']

    created = client.post('/api/admin/employees', headers=HEADERS,
                          json={**DRAFT, 'store_id': 'hn01'})
    assert created.status_code == 201
    assert 'latitude' not in auth.set_custom_user_claims.call_args.args[1]
    employee = {'Authorization': 'Bearer new-user'}
    expected = {'storeId': 'hn01', 'latitude': STORE['latitude'],
                'longitude': STORE['longitude'], 'radiusMeters': 100}
    assert client.get('/api/me', headers=employee).json()['attendanceLocation'] == expected
    directory = client.get('/api/organization', headers=employee).json()
    assert [s['id'] for s in directory['stores']] == ['hn01']
    assert directory['stores'][0]['latitude'] == STORE['latitude']

    # Existing employee accounts follow a store edit without re-provisioning.
    changed = {**STORE, 'latitude': 21.035, 'longitude': 105.81,
               'attendance_radius_meters': 150}
    assert client.patch('/api/admin/stores/hn01', headers=HEADERS, json=changed).status_code == 200
    expected.update(latitude=21.035, longitude=105.81, radiusMeters=150)
    assert client.get('/api/me', headers=employee).json()['attendanceLocation'] == expected

    second = {**STORE, 'code': 'HN02', 'latitude': 20.9, 'longitude': 105.7}
    assert client.post('/api/admin/stores', headers=HEADERS, json=second).status_code == 201
    main.org.save_assignment('new-user', 'employee', 'south', 'hn02')
    assert client.get('/api/me', headers=employee).json()['attendanceLocation'] == {
        'storeId': 'hn02', 'latitude': 20.9, 'longitude': 105.7, 'radiusMeters': 100}
    # Managers cover a region; they do not inherit an arbitrary employee's GPS.
    claims = main.org.save_assignment('manager', 'regionalManager', 'south', None)
    users['manager'] = record('manager', {**claims, 'active': True})
    assert client.get('/api/me', headers={'Authorization': 'Bearer manager'}).json()['attendanceLocation'] is None


@pytest.mark.parametrize('changes', [
    {'latitude': None}, {'longitude': None}, {'latitude': 90.001},
    {'latitude': -90.001}, {'longitude': 180.001}, {'longitude': -180.001},
    {'latitude': True}, {'longitude': 'NaN'}, {'latitude': 'Infinity'},
    {'attendance_radius_meters': 0}, {'attendance_radius_meters': 1001},
    {'attendance_radius_meters': 1.5}, {'attendance_radius_meters': True},
])
def test_invalid_gps_is_rejected_without_creating_or_modifying_a_store(api, changes):
    client, _ = api
    assert client.post('/api/admin/stores', headers=HEADERS,
                       json={**STORE, **changes}).status_code == 422
    assert client.post('/api/admin/stores', headers=HEADERS, json=STORE).status_code == 201
    assert client.patch('/api/admin/stores/hn01', headers=HEADERS,
                        json={**STORE, **changes}).status_code == 422
    with main.org.database() as connection:
        assert main.org.store(connection, 'hn01')['latitude'] == STORE['latitude']


def test_new_store_requires_both_coordinates_and_gps_writes_are_admin_only(api):
    client, _ = api
    for missing in ('latitude', 'longitude'):
        assert client.post('/api/admin/stores', headers=HEADERS,
                           json={k: v for k, v in STORE.items() if k != missing}).status_code == 422
    assert client.post('/api/admin/stores', json=STORE).status_code == 401
    employee = {'Authorization': 'Bearer employee-1'}
    assert client.post('/api/admin/stores', headers=employee, json=STORE).status_code == 403
    assert client.patch('/api/admin/stores/q7', headers=employee,
                        json={**STORE, 'code': 'Q7'}).status_code == 403


def test_legacy_store_without_gps_remains_usable_and_never_inherits_fake_coordinates(api):
    client, _ = api
    created = client.post('/api/admin/employees', headers=HEADERS, json=DRAFT)
    assert created.status_code == 201
    employee = {'Authorization': 'Bearer new-user'}
    assert client.get('/api/me', headers=employee).json()['attendanceLocation'] is None
    store = client.get('/api/organization', headers=employee).json()['stores'][0]
    assert store['latitude'] is None and store['longitude'] is None
    assert store['attendance_radius_meters'] == 100


def test_location_migration_preserves_existing_store_and_assignment():
    config = Config(str(Path(__file__).resolve().parents[1] / 'alembic.ini'))
    command.downgrade(config, '0012_employee_identifiers')
    with main.org.database() as connection:
        connection.execute("INSERT INTO regions VALUES('south','SOUTH','Miền Nam')")
        connection.execute("INSERT INTO stores VALUES('q7','Q7','Điểm bán cũ','Địa chỉ','south')")
        connection.execute("INSERT INTO assignments VALUES('existing','employee',NULL,'q7')")
    command.upgrade(config, 'head')
    with main.org.database() as connection:
        store = main.org.store(connection, 'q7')
        assert (store['id'], store['code'], store['name'], store['address'], store['region_id']) == (
            'q7', 'Q7', 'Điểm bán cũ', 'Địa chỉ', 'south')
        assert store['latitude'] is None and store['longitude'] is None
        assert store['attendance_radius_meters'] == 100
        assert connection.execute('SELECT store_id FROM assignments WHERE uid=%s',
                                  ('existing',)).fetchone()['store_id'] == 'q7'
    for query in (
        "UPDATE stores SET latitude=21 WHERE id='q7'",
        "UPDATE stores SET latitude='NaN',longitude=105 WHERE id='q7'",
        "UPDATE stores SET latitude=91,longitude=105 WHERE id='q7'",
        "UPDATE stores SET latitude=21,longitude=181 WHERE id='q7'",
        "UPDATE stores SET attendance_radius_meters=0 WHERE id='q7'",
    ):
        with pytest.raises(psycopg.errors.CheckViolation):
            with main.org.database() as connection:
                connection.execute(query)
