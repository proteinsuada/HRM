from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from firebase_admin import messaging

from app import main, training, notifications
from test_kpi import setup as org_setup, headers
from test_employees import api, record


@pytest.fixture
def setup(org_setup, monkeypatch):
    monkeypatch.setattr(training, 'firebase_app', lambda: None)
    monkeypatch.setattr(notifications, 'firebase_app', lambda: None)
    monkeypatch.setattr(messaging, 'send', Mock(return_value='projects/test/messages/sent'))
    return org_setup


def publish(client, uid='admin', **changes):
    return client.post('/api/training', headers=headers(uid), json={
        'request_id': 'unique-training-form-001', 'title': 'Kiến thức sản phẩm',
        'description': 'Đào tạo kỹ năng tư vấn sản phẩm mới.', 'trainer': 'Giảng viên',
        'scheduled_at': '2026-12-20T09:00:00+07:00', 'location': 'Phòng họp', **changes})


def detail(client, course, uid):
    return client.get('/api/training/'+course, headers=headers(uid))


def confirm(client, course, employee='employee-1', uid='manager-a', attended=True):
    return client.patch(f'/api/training/{course}/attendance/{employee}', headers=headers(uid), json={'attended': attended})


def device(client, uid='employee-1', token='test-firebase-installation-id', method='POST'):
    body = {'token':token}
    if method == 'POST':
        body['platform'] = 'android'
    return client.request(method,'/api/notifications/devices',headers=headers(uid),json=body)


def test_publish_confirm_revoke_and_director_overview(setup):
    client, _ = setup
    response = publish(client)
    assert response.status_code == 201
    course = response.json()['id']
    director = detail(client,course,'admin').json()
    assert director['stats'] == {'total':3,'attended':0}
    assert len(detail(client,course,'manager-a').json()['attendees']) == 2
    assert confirm(client,course).status_code == 200
    employee = detail(client,course,'employee-1').json()
    assert employee['stats'] == {'total':1,'attended':1}
    row = employee['attendees'][0]
    assert row['confirmed_by'] == 'manager-a' and row['confirmed_at']
    assert detail(client,course,'admin').json()['stats']['attended'] == 1
    assert confirm(client,course,attended=False).status_code == 200
    assert detail(client,course,'admin').json()['stats']['attended'] == 0
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM training_attendance_events').fetchone()['n'] == 2


def test_roles_scope_and_private_employee_attendance(setup):
    client, _ = setup
    course = publish(client).json()['id']
    assert client.get('/api/training').status_code == 401
    for uid in ['manager-a','employee-1']:
        assert publish(client,uid).status_code == 403
    for uid in ['admin','employee-1','manager-b']:
        assert confirm(client,course,uid=uid).status_code == 403
    assert confirm(client,course,'employee-north').status_code == 403
    assert [r['employee_uid'] for r in detail(client,course,'manager-b').json()['attendees']] == ['employee-north']
    employee = detail(client,course,'employee-1').json()
    assert [r['employee_uid'] for r in employee['attendees']] == ['employee-1']
    assert 'employee-2' not in str(employee) and 'employee-north' not in str(employee)
    catalog = client.get('/api/training',headers=headers('employee-1')).json()
    assert catalog['courses'][0]['stats']['total'] == 1
    assert detail(client,'missing','admin').status_code == 404


def test_current_region_controls_scope_after_store_moves(setup):
    client, _ = setup
    course = publish(client).json()['id']
    confirm(client,course)
    assert client.patch('/api/admin/stores/q7/region',headers=headers('admin'),json={'region_id':'north'}).status_code == 200
    assert confirm(client,course,attended=False).status_code == 403
    manager = detail(client,course,'manager-b').json()
    assert {r['employee_uid'] for r in manager['attendees']} == {'employee-1','employee-north'}
    proof = next(r for r in manager['attendees'] if r['employee_uid']=='employee-1')
    assert proof['attended'] and proof['confirmed_by']=='manager-a' and proof['region_id']=='north'
    assert confirm(client,course,uid='manager-b',attended=False).status_code == 200
    assert all(r['employee_uid']!='employee-1' for r in detail(client,course,'manager-a').json()['attendees'])


def test_new_employees_are_visible_and_deleted_employees_keep_history(setup):
    client, users = setup
    course = publish(client).json()['id']
    claims = main.org.save_assignment('new-employee','employee','south','q7')
    users['new-employee'] = record('new-employee',{**claims,'active':True})
    assert detail(client,course,'admin').json()['stats']['total'] == 4
    assert confirm(client,course,employee='new-employee').status_code == 200
    assert client.delete('/api/admin/employees/new-employee',headers=headers('admin')).status_code == 200
    rows = detail(client,course,'admin').json()['attendees']
    proof = next(r for r in rows if r['employee_uid']=='new-employee')
    assert proof['attended'] and not proof['available']
    assert len(detail(client,course,'manager-a').json()['attendees']) == 2


def test_creation_and_repeated_confirmation_are_idempotent(setup):
    client, users = setup
    course = publish(client).json()['id']
    assert publish(client).json()['id'] == course
    assert publish(client,title='Tiêu đề đã thay đổi').status_code == 409
    actor = SimpleNamespace(uid='manager-a',claims=users['manager-a'].custom_claims)
    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(lambda _: training.confirm(actor,course,'employee-1',True),range(2)))
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM training_courses').fetchone()['n'] == 1
        assert c.execute('SELECT count(*) AS n FROM notifications').fetchone()['n'] == 5
        assert c.execute('SELECT count(*) AS n FROM training_attendance_events').fetchone()['n'] == 1


@pytest.mark.parametrize('changes', [{'title':'  '}, {'description':' '}, {'scheduled_at':'2026-12-20T09:00:00'},
    {'request_id':'short'}, {'role':'director'}, {'title':'x'*161}])
def test_course_validation(setup,changes):
    client, _ = setup
    assert publish(client,**changes).status_code == 422


def test_disabled_employee_and_removed_manager_permissions_are_immediate(setup):
    client, users = setup
    course = publish(client).json()['id']
    users['employee-1'].disabled = True
    assert confirm(client,course).status_code == 403
    assert detail(client,course,'employee-1').status_code == 403
    users['employee-1'].disabled = False
    users['manager-a'].custom_claims['role'] = 'employee'
    assert confirm(client,course).status_code == 403
    assert confirm(client,course,attended='true').status_code == 422


def test_inbox_is_persistent_private_paginated_and_read_status_is_scoped(setup):
    client, _ = setup
    publish(client)
    publish(client,request_id='unique-training-form-002')
    inbox = client.get('/api/notifications?limit=1',headers=headers('employee-1')).json()
    assert inbox['unread']==2 and inbox['has_more'] and len(inbox['notifications'])==1
    n = inbox['notifications'][0]
    assert client.patch('/api/notifications/'+n['id']+'/read',headers=headers('employee-2')).status_code == 404
    assert client.patch('/api/notifications/'+n['id']+'/read',headers=headers('employee-1')).status_code == 200
    assert client.get('/api/notifications',headers=headers('employee-1')).json()['unread']==1
    assert client.patch('/api/notifications/read-all',headers=headers('employee-1')).status_code==200
    assert client.get('/api/notifications',headers=headers('employee-1')).json()['unread']==0
    assert client.get('/api/notifications',headers=headers('employee-2')).json()['unread']==2
    assert client.get('/api/notifications',headers=headers('admin')).json()['unread']==0
    assert client.get('/api/notifications').status_code==401


def test_device_account_switch_clears_old_queued_pushes(setup):
    client, _ = setup
    assert device(client).json()=={'registered':True}
    publish(client)
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM push_deliveries').fetchone()['n']==1
    assert device(client,uid='employee-2').status_code==200
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM push_deliveries').fetchone()['n']==0
    assert device(client,method='DELETE').status_code==200  # old user cannot delete new owner's device
    with main.org.database() as c:
        assert c.execute('SELECT uid FROM push_devices').fetchone()['uid']=='employee-2'
    device(client,uid='employee-2',method='DELETE')
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM push_devices').fetchone()['n']==0


def test_push_worker_sends_course_link_and_survives_provider_failure(setup,monkeypatch):
    client, _ = setup
    device(client)
    course = publish(client).json()['id']
    messaging.send.side_effect = RuntimeError('provider temporarily unavailable')
    notifications.dispatch_pending()
    with main.org.database() as c:
        row=c.execute('SELECT * FROM push_deliveries').fetchone()
        assert not row['finished'] and row['attempts']==1
        c.execute('UPDATE push_deliveries SET next_attempt_at=now()')
    assert detail(client,course,'admin').status_code==200
    messaging.send.side_effect = None
    notifications.dispatch_pending()
    message = messaging.send.call_args.args[0]
    assert message.fid=='test-firebase-installation-id'
    assert message.data['course_id']==course and message.data['uid']=='employee-1'
    with main.org.database() as c:
        row=c.execute('SELECT * FROM push_deliveries').fetchone()
        assert row['finished'] and row['delivered_at'] and row['attempts']==2


def test_push_worker_does_not_send_to_disabled_accounts_and_removes_expired_devices(setup):
    client, users = setup
    device(client)
    publish(client)
    users['employee-1'].disabled=True
    notifications.dispatch_pending()
    messaging.send.assert_not_called()
    users['employee-1'].disabled=False
    publish(client,request_id='unique-training-form-002')
    messaging.send.side_effect=messaging.UnregisteredError('expired')
    notifications.dispatch_pending()
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM push_devices').fetchone()['n']==0


def test_push_payload_and_registration_never_echo_device_identifier(setup):
    client, _ = setup
    token='private-firebase-installation-identifier'
    assert token not in device(client,token=token).text
    publish(client)
    assert token not in client.get('/api/notifications',headers=headers('employee-1')).text
    assert client.post('/api/notifications/devices',headers=headers('employee-1'),
        json={'token':token,'platform':'invalid'}).status_code==422
