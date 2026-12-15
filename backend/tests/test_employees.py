from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from fastapi.testclient import TestClient
from firebase_admin import auth, exceptions

from app import main


def record(uid='employee-1', claims=None, disabled=False):
    return SimpleNamespace(uid=uid, email=f'{uid}@hrm-datn.internal', display_name='Nguyễn Văn An',
                           custom_claims=claims or {'active': True, 'role': 'employee'}, disabled=disabled)


@pytest.fixture
def api(monkeypatch):
    monkeypatch.setattr(main, 'firebase_app', lambda: None)
    with main.org.database() as connection:
        connection.execute("INSERT INTO regions VALUES('south','SOUTH','Miền Nam')")
        connection.execute("INSERT INTO stores VALUES('q7','Q7','Cửa hàng Quận 7','Quận 7','south')")
    users = {'admin': record('admin', {'active': True, 'admin': True}), 'employee-1': record()}
    def verify(token, **kwargs):
        assert kwargs['check_revoked'] is True
        if token == 'invalid':
            raise auth.InvalidIdTokenError('invalid')
        user = users[token]
        return {'uid': user.uid, **user.custom_claims}
    monkeypatch.setattr(auth, 'verify_id_token', verify)
    def get_user(uid, **kwargs):
        if uid not in users:
            raise auth.UserNotFoundError('missing', None, None)
        return users[uid]
    monkeypatch.setattr(auth, 'get_user', get_user)
    monkeypatch.setattr(auth, 'list_users', lambda **kwargs: SimpleNamespace(users=list(users.values()), next_page_token='', iterate_all=lambda: iter(list(users.values()))))
    def create(**kwargs):
        assert kwargs['disabled'] is True
        assert kwargs['password'] == ' 123456 '
        users['new-user'] = record('new-user', disabled=True)
        return users['new-user']
    monkeypatch.setattr(auth, 'create_user', Mock(side_effect=create))
    def claims(uid, values, **kwargs):
        users[uid].custom_claims = values
    monkeypatch.setattr(auth, 'set_custom_user_claims', Mock(side_effect=claims))
    def update(uid, **kwargs):
        for key in ('disabled', 'display_name', 'email', 'custom_claims'):
            if key in kwargs:
                setattr(users[uid], key, kwargs[key])
        return users[uid]
    monkeypatch.setattr(auth, 'update_user', Mock(side_effect=update))
    monkeypatch.setattr(auth, 'delete_user', Mock(side_effect=lambda uid, **kwargs: users.pop(uid)))
    monkeypatch.setattr(auth, 'revoke_refresh_tokens', Mock())
    return TestClient(main.app), users


HEADERS = {'Authorization': 'Bearer admin'}
DRAFT = {'username': ' NV001 ', 'name': 'Nguyễn Văn An', 'password': ' 123456 ',
         'region_id': 'south', 'store_id': 'q7'}


def test_requires_verified_admin_for_every_endpoint(api):
    client, _ = api
    for method, path, body in [
        ('GET', '/api/admin/employees', None), ('POST', '/api/admin/employees', DRAFT),
        ('PATCH', '/api/admin/employees/employee-1/status', {'enabled': False}),
    ]:
        assert client.request(method, path, json=body).status_code == 401
        assert client.request(method, path, json=body, headers={'Authorization': 'Bearer invalid'}).status_code == 401
        assert client.request(method, path, json=body, headers={'Authorization': 'Bearer employee-1'}).status_code == 403


def test_removed_admin_permission_is_checked_against_current_user(api, monkeypatch):
    client, users = api
    monkeypatch.setattr(auth, 'verify_id_token', lambda *a, **k: {'uid': 'admin', 'admin': True, 'active': True})
    users['admin'].custom_claims = {'active': True, 'admin': False}
    assert client.get('/api/admin/employees', headers=HEADERS).status_code == 403


def test_create_employee_uses_fixed_permissions_and_preserves_password(api):
    client, _ = api
    response = client.post('/api/admin/employees', json=DRAFT, headers=HEADERS)
    assert response.status_code == 201
    assert response.json()['enabled'] is True
    assert response.json()['region_name'] == 'Miền Nam'
    assert 'password' not in response.text
    assert auth.create_user.call_args.kwargs['email'] == 'nv001@hrm-datn.internal'
    claims = auth.set_custom_user_claims.call_args.args[1]
    assert claims['role'] == 'employee' and claims['admin'] is False and claims['active'] is True


@pytest.mark.parametrize('changes', [{'admin': True}, {'role': 'director'}, {'username': 'admin'},
                                    {'username': 'a@b.com'}, {'name': ' '}, {'password': '123'}])
def test_reject_invalid_or_privilege_escalating_input_without_echoing_password(api, changes):
    client, _ = api
    response = client.post('/api/admin/employees', json={**DRAFT, **changes}, headers=HEADERS)
    assert response.status_code == 422
    assert DRAFT['password'] not in response.text
    auth.create_user.assert_not_called()


def test_duplicate_username_is_conflict(api):
    client, _ = api
    auth.create_user.side_effect = auth.EmailAlreadyExistsError('duplicate', None, None)
    assert client.post('/api/admin/employees', json=DRAFT, headers=HEADERS).status_code == 409


def test_failed_claim_provisioning_deletes_only_new_identity(api):
    client, _ = api
    auth.set_custom_user_claims.side_effect = exceptions.UnavailableError('temporary')
    assert client.post('/api/admin/employees', json=DRAFT, headers=HEADERS).status_code == 503
    auth.delete_user.assert_called_once_with('new-user', app=None)
    auth.update_user.assert_not_called()


def test_employee_listing_hides_administrators_and_normalizes_final_page(api):
    client, _ = api
    response = client.get('/api/admin/employees', headers=HEADERS)
    assert response.status_code == 200
    assert [u['uid'] for u in response.json()['employees']] == ['employee-1']
    assert response.json()['next_page_token'] is None


def test_lock_and_unlock_employee_and_refuse_admin_mutation(api):
    client, _ = api
    assert client.patch('/api/admin/employees/admin/status', json={'enabled': False}, headers=HEADERS).status_code == 403
    response = client.patch('/api/admin/employees/employee-1/status', json={'enabled': False}, headers=HEADERS)
    assert response.json()['enabled'] is False
    auth.revoke_refresh_tokens.assert_called_once_with('employee-1', app=None)
    response = client.patch('/api/admin/employees/employee-1/status', json={'enabled': True}, headers=HEADERS)
    assert response.json()['enabled'] is True
