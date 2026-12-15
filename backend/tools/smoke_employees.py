"""Live organization/account checks, with cleanup of only newly created test data."""
import json
import os
from pathlib import Path
import secrets
import sys
import time

import requests
from firebase_admin import auth

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from app.firebase import firebase_app
from app import organization as org

os.environ['HRM_USE_FIREBASE_CLI'] = 'true'
root = Path(__file__).resolve().parents[2]
key = json.loads((root / 'mobile/android/app/google-services.json').read_text())['client'][0]['api_key'][0]['current_key']
base = os.getenv('HRM_API_URL', 'http://127.0.0.1:8000')


def login(email, password):
    return requests.post('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword',
                         params={'key': key}, json={'email': email, 'password': password, 'returnSecureToken': True}, timeout=20)


def main():
    response = login('admin@hrm-datn.internal', os.environ['HRM_ADMIN_PASSWORD'])
    response.raise_for_status()
    admin_headers = {'Authorization': 'Bearer ' + response.json()['idToken']}
    tag = f'smoke_{int(time.time())}_{secrets.token_hex(2)}'
    password = secrets.token_urlsafe(18)
    uids, stores, regions = [], [], []
    kpi_month = None

    def call(method, path, body=None, headers=None, status=200):
        result = requests.request(method, base + path, json=body, headers=headers or admin_headers, timeout=45)
        assert result.status_code == status, f'{method} {path}: expected {status}, got {result.status_code}'
        return result.json()

    def store_ids(headers):
        return {s['id'] for s in call('GET', '/api/organization', headers=headers)['stores']}

    def create_account(suffix, role, region_id, store_id=None):
        username = f'{tag}_{suffix}'
        draft = {'username': username, 'password': password, 'name': 'Kiểm thử tạm thời',
                 'role': role, 'region_id': region_id, 'store_id': store_id}
        created = call('POST', '/api/admin/employees', draft, status=201)
        uids.append(created['uid'])
        session = login(f'{username}@hrm-datn.internal', password)
        assert session.status_code == 200, 'New account login failed'
        return created, {'Authorization': 'Bearer ' + session.json()['idToken']}, draft

    try:
        for suffix in ('a', 'b'):
            region = call('POST', '/api/admin/regions', {'code': f'{tag}_{suffix}', 'name': f'Khu vực thử {suffix}'}, status=201)
            regions.append(region['id'])
        store = call('POST', '/api/admin/stores', {'code': f'{tag}_s1', 'name': 'Điểm bán thử 1', 'address': 'Địa chỉ thử'}, status=201)
        stores.append(store['id'])
        assert store['region_id'] is None
        call('PATCH', f'/api/admin/stores/{stores[0]}/region', {'region_id': regions[0]})
        employee, employee_headers, draft = create_account('e', 'employee', regions[0], stores[0])
        _, manager_a, _ = create_account('ma', 'regionalManager', regions[0])
        _, manager_b, _ = create_account('mb', 'regionalManager', regions[1])
        manager_a_uid, manager_b_uid = uids[1], uids[2]
        with org.database() as connection:
            for month in range(12, 0, -1):
                candidate = f'2099-{month:02d}'
                if not connection.execute('SELECT 1 FROM kpi_plans WHERE month=%s', (candidate+'-01',)).fetchone():
                    kpi_month = candidate
                    break
        assert kpi_month is not None, 'No unused test month available'
        def kpi_write(path, amount, actor=None, status=200):
            return call('PATCH', '/api/kpi/'+path, {'month':kpi_month,'amount':amount}, headers=actor, status=status)
        kpi_write('plan', 1000000)
        kpi_write('managers/'+manager_a_uid, 700000)
        kpi_write('managers/'+manager_b_uid, 200000)
        kpi_write('employees/'+employee['uid'], 400000, manager_a)
        assert call('GET', '/api/kpi?month='+kpi_month, headers=employee_headers)['total'] == 400000
        kpi_write('managers/'+manager_b_uid, 400000, status=409)
        kpi_write('managers/'+manager_a_uid, 399999, status=409)
        kpi_write('employees/'+employee['uid'], 100000, manager_b, status=403)
        assert call('GET', '/api/kpi?month='+kpi_month, headers=manager_a)['remaining'] == 300000
        call('DELETE', '/api/admin/employees/'+employee['uid'], status=409)
        kpi_write('employees/'+employee['uid'], 0, manager_a)
        kpi_write('managers/'+manager_a_uid, 0)
        kpi_write('managers/'+manager_b_uid, 0)
        kpi_write('plan', 0)
        assert store_ids(employee_headers) == {stores[0]}
        assert store_ids(manager_a) == {stores[0]} and store_ids(manager_b) == set()
        call('POST', '/api/admin/employees', draft, status=409)
        call('GET', '/api/admin/employees', headers=employee_headers, status=403)
        call('POST', '/api/admin/regions', {'code': 'not_allowed', 'name': 'Không được tạo'}, headers=manager_a, status=403)
        new_store = call('POST', '/api/admin/stores', {'code': f'{tag}_s2', 'name': 'Điểm bán thử 2', 'address': 'Địa chỉ thử', 'region_id': regions[0]}, status=201)
        stores.append(new_store['id'])
        assert store_ids(manager_a) == set(stores)
        assert store_ids(employee_headers) == {stores[0]}
        call('PATCH', f'/api/admin/stores/{stores[0]}/region', {'region_id': None}, status=409)
        call('PATCH', f'/api/admin/stores/{stores[0]}/region', {'region_id': regions[1]})
        assert store_ids(manager_a) == {stores[1]} and store_ids(manager_b) == {stores[0]}
        assert call('GET', '/api/me', headers=employee_headers)['regionId'] == regions[1]
        assert not any(e['uid'] == employee['uid'] for e in call('GET', '/api/employees', headers=manager_a)['employees'])
        assert any(e['uid'] == employee['uid'] for e in call('GET', '/api/employees', headers=manager_b)['employees'])
        call('PATCH', f"/api/admin/employees/{employee['uid']}/status", {'enabled': False})
        assert login(f"{draft['username']}@hrm-datn.internal", password).status_code != 200
        call('PATCH', f"/api/admin/employees/{employee['uid']}/status", {'enabled': True})
        assert login(f"{draft['username']}@hrm-datn.internal", password).status_code == 200
        call('DELETE', f'/api/admin/stores/{stores[0]}', status=409)
        call('DELETE', f'/api/admin/regions/{regions[1]}', status=409)
        call('PATCH', f'/api/admin/regions/{regions[1]}', {'code': regions[1], 'name': 'Khu vực đã sửa'})
        store_update = call('PATCH', f'/api/admin/stores/{stores[0]}', {
            'code': stores[0], 'name': 'Điểm bán đã sửa', 'address': 'Địa chỉ đã sửa', 'region_id': regions[1]})
        assert store_update['name'] == 'Điểm bán đã sửa'
        renamed_username = draft['username'] + '_edited'
        renamed = call('PATCH', f"/api/admin/employees/{employee['uid']}", {
            'username': renamed_username, 'name': 'Nhân viên đã sửa', 'role': 'employee',
            'region_id': regions[1], 'store_id': stores[0]})
        assert renamed['uid'] == employee['uid'] and renamed['name'] == 'Nhân viên đã sửa'
        signed_in = login(f'{renamed_username}@hrm-datn.internal', password)
        assert signed_in.status_code == 200, 'Password changed during profile edit'
        edited_headers = {'Authorization': 'Bearer ' + signed_in.json()['idToken']}
        promoted = call('PATCH', f"/api/admin/employees/{employee['uid']}", {
            'username': renamed_username, 'name': 'Nhân viên đã sửa', 'role': 'regionalManager',
            'region_id': regions[0], 'store_id': None})
        assert promoted['role'] == 'regionalManager'
        assert call('GET', '/api/me', headers=edited_headers)['role'] == 'regionalManager'
        for uid in list(uids):
            call('DELETE', f'/api/admin/employees/{uid}')
            uids.remove(uid)
        assert login(f'{renamed_username}@hrm-datn.internal', password).status_code != 200
        call('GET', '/api/organization', headers=edited_headers, status=401)
        for store_id in list(stores):
            call('DELETE', f'/api/admin/stores/{store_id}')
            stores.remove(store_id)
        for region_id in list(regions):
            call('DELETE', f'/api/admin/regions/{region_id}')
            regions.remove(region_id)
        print('PASS: CRUD, identity/password preservation, scoped access, monthly KPI allocation, budget limits and reference protection.')
    finally:
        with org.database() as connection:
            for uid in uids:
                connection.execute('DELETE FROM kpi_employees WHERE employee_uid=%s OR manager_uid=%s', (uid, uid))
            for uid in uids:
                connection.execute('DELETE FROM kpi_managers WHERE manager_uid=%s', (uid,))
            if kpi_month:
                connection.execute('DELETE FROM kpi_plans WHERE month=%s AND NOT EXISTS (SELECT 1 FROM kpi_managers WHERE month=%s)', (kpi_month+'-01', kpi_month+'-01'))
        for uid in uids:
            try:
                auth.delete_user(uid, app=firebase_app())
            except auth.UserNotFoundError:
                pass
            org.remove_assignment(uid)
        with org.database() as connection:
            for store_id in stores:
                connection.execute('DELETE FROM stores WHERE id = %s', (store_id,))
            for region_id in regions:
                connection.execute('DELETE FROM regions WHERE id = %s', (region_id,))
        print('Temporary test accounts, stores and regions removed.')


if __name__ == '__main__':
    main()
