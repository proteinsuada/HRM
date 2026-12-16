from concurrent.futures import ThreadPoolExecutor
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from firebase_admin import messaging
from fastapi import HTTPException

from app import main, employee_requests as er, notifications
from test_kpi import setup as org_setup, headers
from test_employees import api, record


@pytest.fixture
def setup(org_setup,monkeypatch):
    monkeypatch.setattr(er,'firebase_app',lambda:None)
    monkeypatch.setattr(notifications,'firebase_app',lambda:None)
    monkeypatch.setattr(messaging,'send',Mock(return_value='projects/test/messages/sent'))
    return org_setup


def draft(**changes):
    return {'submission_key':'request-submission-001','kind':'leave','date':'2026-12-20',
            'end_date':'2026-12-21','reason':'Việc gia đình cần giải quyết.',**changes}


def submit(client,uid='employee-1',**changes):
    return client.post('/api/requests',headers=headers(uid),json=draft(**changes))


def decide(client,request_id,uid='manager-a',approve=True,note=''):
    return client.patch(f'/api/requests/{request_id}/review',headers=headers(uid),json={'approve':approve,'note':note})


def inbox(client,uid):
    return client.get('/api/notifications',headers=headers(uid)).json()


@pytest.mark.parametrize('payload',[
    {},
    {'kind':'shiftChange','end_date':None,'shift_id':'morning'},
    {'kind':'attendanceCorrection','end_date':None,'correction':'both','in_minutes':480,'out_minutes':1020},
    {'kind':'overtime','end_date':None,'in_minutes':1080,'out_minutes':1200},
    {'kind':'shiftRegistration','end_date':None,'shift_days':[
        {'date':'2026-12-23','shift_id':'morning'},{'date':'2026-12-20','shift_id':'afternoon'}]},
])
def test_submission_persists_and_notifies_only_current_regional_managers(setup,payload):
    client,_=setup
    client.post('/api/notifications/devices',headers=headers('manager-a'),
        json={'platform':'web','token':'manager-installation-identifier'})
    result=submit(client,**payload)
    assert result.status_code==201,result.text
    row=result.json()['request']
    assert row['status']=='pending' and row['owner_id']=='employee-1' and row['store_id']=='q7'
    assert row['region_id']=='south'
    assert client.get('/api/requests',headers=headers('employee-1')).json()['requests'][0]['id']==row['id']
    assert client.get('/api/requests',headers=headers('employee-2')).json()['requests']==[]
    notice=inbox(client,'manager-a')
    assert notice['unread']==1 and notice['notifications'][0]['kind']=='requestApproval'
    assert notice['notifications'][0]['request_id']==row['id'] and notice['notifications'][0]['course_id'] is None
    assert draft()['reason'] not in notice['notifications'][0]['body']
    assert inbox(client,'manager-b')['unread']==0 and inbox(client,'admin')['unread']==0
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM push_deliveries').fetchone()['n']==0
    notifications.dispatch_pending()
    messaging.send.assert_not_called()


def test_multiple_managers_are_notified_but_disabled_or_unassigned_ones_are_skipped(setup):
    client,users=setup
    claims=main.org.save_assignment('manager-c','regionalManager','south',None)
    users['manager-c']=record('manager-c',{**claims,'active':True})
    users['manager-disabled']=record('manager-disabled',{**claims,'active':True},disabled=True)
    users['manager-unassigned']=record('manager-unassigned',{**claims,'active':True})
    assert submit(client).status_code==201
    assert inbox(client,'manager-a')['unread']==1 and inbox(client,'manager-c')['unread']==1
    with main.org.database() as c:
        assert {r['uid'] for r in c.execute('SELECT uid FROM notifications').fetchall()}=={'manager-a','manager-c'}


def test_roles_and_cross_region_read_review_are_enforced_server_side(setup):
    client,_=setup
    request_id=submit(client).json()['request']['id']
    assert client.get('/api/requests').status_code==401
    assert client.get('/api/requests?approvals=true',headers=headers('employee-1')).status_code==403
    assert client.get('/api/requests?approvals=true',headers=headers('manager-b')).json()['requests']==[]
    assert client.get('/api/requests/'+request_id,headers=headers('manager-b')).status_code==403
    assert client.get('/api/requests/'+request_id,headers=headers('employee-2')).status_code==403
    assert decide(client,request_id,uid='employee-1').status_code==403
    assert decide(client,request_id,uid='manager-b').status_code==403
    assert decide(client,request_id,uid='admin').status_code==200
    own=submit(client,uid='manager-a').json()['request']['id']
    assert decide(client,own).status_code==403
    assert submit(client,uid='manager-a',kind='shiftRegistration',end_date=None,
        shift_days=[{'date':'2026-12-20','shift_id':'morning'}]).status_code==403


def test_review_updates_employee_status_and_clears_all_manager_alerts_and_pending_pushes(setup):
    client,users=setup
    claims=main.org.save_assignment('manager-c','regionalManager','south',None)
    users['manager-c']=record('manager-c',{**claims,'active':True})
    for uid in ['manager-a','manager-c']:
        client.post('/api/notifications/devices',headers=headers(uid),json={'platform':'android','token':uid+'-installation-identifier'})
    request_id=submit(client).json()['request']['id']
    assert decide(client,request_id,approve=False,note='Ngắn').status_code==422
    result=decide(client,request_id,approve=False,note='Thiếu người trực tại điểm bán.')
    assert result.status_code==200
    row=result.json()['request']
    assert row['status']=='rejected' and row['reviewed_by_uid']=='manager-a' and row['reviewed_at']
    assert inbox(client,'manager-a')['unread']==0 and inbox(client,'manager-c')['unread']==0
    assert client.get('/api/requests/'+request_id,headers=headers('employee-1')).json()['request']['status']=='rejected'
    notifications.dispatch_pending()
    messaging.send.assert_not_called()
    with main.org.database() as c:
        assert all(r['finished'] for r in c.execute('SELECT * FROM push_deliveries').fetchall())
    assert decide(client,request_id).status_code==409


def test_submission_retry_is_atomic_and_idempotent_including_notifications(setup):
    client,users=setup
    actor=SimpleNamespace(uid='employee-1',claims=users['employee-1'].custom_claims)
    body=er.NewRequest(**draft())
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(lambda _:er.submit(actor,body),range(2)))
    assert results[0]['request']['id']==results[1]['request']['id']
    assert submit(client,reason='Lý do bị thay đổi sau lần gửi.').status_code==409
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM employee_requests').fetchone()['n']==1
        assert c.execute('SELECT count(*) AS n FROM notifications').fetchone()['n']==1


def test_two_managers_cannot_both_review_the_same_pending_request(setup):
    client,users=setup
    claims=main.org.save_assignment('manager-c','regionalManager','south',None)
    users['manager-c']=record('manager-c',{**claims,'active':True})
    request_id=submit(client).json()['request']['id']
    def review(uid):
        try:
            er.review(SimpleNamespace(uid=uid,claims=users[uid].custom_claims),request_id,er.ReviewRequest(approve=True))
            return 200
        except HTTPException as e:
            return e.status_code
    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(review,['manager-a','manager-c']))==[200,409]


def test_stale_recipient_cannot_read_or_receive_request_after_region_transfer(setup):
    client,users=setup
    client.post('/api/notifications/devices',headers=headers('manager-a'),json={'platform':'web','token':'manager-installation-identifier'})
    request_id=submit(client).json()['request']['id']
    notice=inbox(client,'manager-a')['notifications'][0]
    claims=main.org.save_assignment('manager-a','regionalManager','north',None)
    users['manager-a'].custom_claims={**claims,'active':True}
    assert inbox(client,'manager-a')['notifications']==[]
    assert client.patch('/api/notifications/'+notice['id']+'/read',headers=headers('manager-a')).status_code==404
    assert client.get('/api/requests/'+request_id,headers=headers('manager-a')).status_code==403
    notifications.dispatch_pending()
    messaging.send.assert_not_called()


def test_legacy_request_push_is_discarded_while_inbox_stays_unread(setup):
    client,_=setup
    client.post('/api/notifications/devices',headers=headers('manager-a'),json={'platform':'web','token':'manager-installation-identifier'})
    request_id=submit(client).json()['request']['id']
    # Simulate a delivery created by the previous backend version.
    with main.org.database() as c:
        c.execute('''INSERT INTO push_deliveries(notification_id,device_id)
            SELECT n.id,p.id FROM notifications n JOIN push_devices p ON p.uid=n.uid WHERE n.request_id=%s''',(request_id,))
    notifications.dispatch_pending()
    messaging.send.assert_not_called()
    with main.org.database() as c:
        row=c.execute('SELECT * FROM push_deliveries').fetchone()
        assert row['finished'] and row['delivered_at'] is None and row['attempts']==0
    assert inbox(client,'manager-a')['unread']==1


def test_migration_cancels_request_pushes_and_preserves_training_delivery(setup,monkeypatch):
    from pathlib import Path
    from alembic import command
    from alembic.config import Config
    from app import training

    client,_=setup
    monkeypatch.setattr(training,'firebase_app',lambda:None)
    client.post('/api/notifications/devices',headers=headers('manager-a'),
        json={'platform':'web','token':'manager-installation-identifier'})
    response=client.post('/api/training',headers=headers('admin'),json={
        'request_id':'training-preserved-after-change','title':'Đào tạo sản phẩm','description':'Nội dung đào tạo.'})
    assert response.status_code==201
    request_id=submit(client).json()['request']['id']
    config=Config(str(Path(__file__).resolve().parents[1]/'alembic.ini'))
    command.downgrade(config,'0004_employee_requests')
    with main.org.database() as c:
        c.execute('''INSERT INTO push_deliveries(notification_id,device_id)
            SELECT n.id,p.id FROM notifications n JOIN push_devices p ON p.uid=n.uid WHERE n.request_id=%s''',(request_id,))
    command.upgrade(config,'head')
    with main.org.database() as c:
        rows=c.execute('SELECT n.kind,d.finished FROM push_deliveries d JOIN notifications n ON n.id=d.notification_id').fetchall()
        assert {r['kind']:r['finished'] for r in rows}=={'training':False,'requestApproval':True}
    assert inbox(client,'manager-a')['unread']==2
    notifications.dispatch_pending()
    messaging.send.assert_called_once()
    assert messaging.send.call_args.args[0].data['kind']=='training'
    assert inbox(client,'manager-a')['unread']==2


@pytest.mark.parametrize('changes',[
    {'reason':'    '},{'owner_id':'employee-north'},{'recipients':['manager-b']},{'status':'approved'},
    {'end_date':'2026-12-19'}, {'kind':'invalid'},
    {'kind':'shiftChange','end_date':None},
    {'kind':'overtime','end_date':None,'in_minutes':1200,'out_minutes':1000},
    {'kind':'overtime','end_date':None,'in_minutes':True,'out_minutes':1200},
    {'kind':'attendanceCorrection','end_date':None,'in_minutes':480},
    {'kind':'shiftRegistration','end_date':None,'shift_days':[{'date':'2026-12-20','shift_id':'morning'},
        {'date':'2026-12-20','shift_id':'afternoon'}]},
])
def test_invalid_or_forged_submissions_do_not_create_requests_or_notifications(setup,changes):
    client,_=setup
    assert submit(client,**changes).status_code==422
    with main.org.database() as c:
        assert c.execute('SELECT count(*) AS n FROM employee_requests').fetchone()['n']==0
        assert c.execute('SELECT count(*) AS n FROM notifications').fetchone()['n']==0
