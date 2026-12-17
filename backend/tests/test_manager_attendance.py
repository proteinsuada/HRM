from datetime import timedelta
from unittest.mock import Mock

import pytest

from app import attendance as service, attendance_management as settings, employee_requests
from test_attendance import attendance_api, approved_face, headers, body, STAMP
from test_employees import api,HEADERS,record

BASE='/api/attendance/management'
OFFICE={'code':'HQ','name':'Văn phòng chính','address':'Địa chỉ văn phòng','latitude':21.04,'longitude':105.82,
        'attendance_radius_meters':100,'manager_ids':['manager']}
WEEK={'effective_from':'2026-12-17','weekdays':[1,2,3,4,5],'start_minutes':480,'end_minutes':1020}


@pytest.fixture
def configured(attendance_api,monkeypatch):
    client,users,captures=attendance_api
    users['admin'].custom_claims['role']='director'
    monkeypatch.setattr(settings,'firebase_app',lambda:None)
    monkeypatch.setattr(employee_requests,'firebase_app',lambda:None)
    assert client.post(BASE+'/offices',headers=HEADERS,json=OFFICE).status_code==201
    assert client.post(BASE+'/managers/manager/schedule',headers=HEADERS,json=WEEK).status_code==201
    approved_face('manager')
    return client,users,captures


def issue(client,purpose):
    result=client.post('/api/attendance/challenges',headers=headers('manager'),json={'purpose':purpose})
    assert result.status_code==201,result.text
    identifier=result.json()['id']
    with service.org.database() as connection:
        connection.execute('UPDATE attendance_challenges SET issued_at=%s,expires_at=%s WHERE id=%s',
            (STAMP-timedelta(seconds=2),STAMP+timedelta(minutes=2),identifier))
    return identifier


def office_body(identifier,**changes):
    payload=body(identifier,location_key='office:hq',**changes)
    payload['gps'].update(latitude=21.04,longitude=105.82)
    return payload


def test_manager_can_enter_at_office_and_leave_at_store_one_record_two_snapshots(configured):
    client,_,_=configured
    state=client.get('/api/attendance',headers=headers('manager')).json()
    assert state['is_manager'] is True and state['action']=='in'
    assert {p['key'] for p in state['locations']}=={'office:hq','store:q7'}
    first=issue(client,'in')
    payload=office_body(first)
    resolved=client.post('/api/attendance/resolve-location',headers=headers('manager'),json={'challenge_id':first,'gps':payload['gps']})
    assert resolved.status_code==200 and resolved.json()['locations'][0]['key']=='office:hq'
    result=client.post('/api/attendance/complete',headers=headers('manager'),json=payload)
    assert result.status_code==200,result.text
    second=issue(client,'out')
    result=client.post('/api/attendance/complete',headers=headers('manager'),json=body(second,images=['D'*120,'E'*120,'F'*120],location_key='store:q7'))
    assert result.status_code==200,result.text
    with service.org.database() as connection:
        rows=connection.execute('SELECT * FROM attendance_records').fetchall()
        assert len(rows)==1 and rows[0]['subject_role']=='regionalManager'
        assert rows[0]['check_in_location']['kind']=='office'
        assert rows[0]['check_out_location']['key']=='store:q7'
        assert len(connection.execute('SELECT * FROM attendance_events').fetchall())==2
    calendar=client.get('/api/attendance/schedule?month=2026-12',headers=headers('manager')).json()
    assert calendar['is_fixed'] and calendar['shifts'][0]['status']=='fixed'


def test_current_scope_and_office_grants_are_enforced_at_commit(configured):
    client,_,captures=configured
    identifier=issue(client,'in')
    with service.org.database() as connection:
        connection.execute("INSERT INTO regions VALUES('north','NORTH','North')")
        connection.execute("INSERT INTO stores(id,code,name,address,region_id,latitude,longitude) VALUES('north','NORTH','North','Address','north',21.04,105.82)")
    bad=office_body(identifier);bad['location_key']='store:north'
    assert client.post('/api/attendance/complete',headers=headers('manager'),json=bad).status_code==403
    original=captures.side_effect
    def revoke(*args):
        with service.org.database() as connection:
            connection.execute("DELETE FROM attendance_office_grants WHERE office_id='hq'")
        return original(*args)
    captures.side_effect=revoke
    assert client.post('/api/attendance/complete',headers=headers('manager'),json=office_body(identifier)).status_code==403
    with service.org.database() as connection:
        assert not connection.execute('SELECT * FROM attendance_records').fetchall()


def test_director_only_settings_require_revision_and_never_invent_manager_schedule(attendance_api,monkeypatch):
    client,_,_=attendance_api
    monkeypatch.setattr(settings,'firebase_app',lambda:None)
    approved_face('manager')
    state=client.get('/api/attendance',headers=headers('manager')).json()
    assert state['action'] is None and 'chưa cấu hình lịch' in state['blocked_reason']
    for actor in ('employee-1','manager'):
        assert client.get(BASE,headers=headers(actor)).status_code==403
        assert client.post(BASE+'/offices',headers=headers(actor),json=OFFICE).status_code==403
        assert client.post(BASE+'/managers/manager/schedule',headers=headers(actor),json=WEEK).status_code==403
    assert client.post(BASE+'/offices',headers=HEADERS,json={**OFFICE,'manager_ids':['employee-1']}).status_code==422
    assert client.post(BASE+'/offices',headers=HEADERS,json=OFFICE).status_code==201
    assert client.patch(BASE+'/offices/hq',headers=HEADERS,json=OFFICE).status_code==409
    assert client.patch(BASE+'/offices/hq',headers=HEADERS,json={**OFFICE,'name':'VP mới','expected_revision':1}).status_code==200
    assert client.delete(BASE+'/offices/hq?revision=1',headers=HEADERS).status_code==409
    assert client.delete(BASE+'/offices/hq?revision=2',headers=HEADERS).status_code==200


def test_weekly_versions_day_override_day_off_and_existing_punches_are_protected(configured):
    client,_,_=configured
    info=client.get(BASE,headers=HEADERS).json()
    initial=info['managers'][0]['schedule']
    assert client.post(BASE+'/managers/manager/schedule',headers=HEADERS,json=WEEK).status_code==409
    assert client.post(BASE+'/managers/manager/schedule',headers=HEADERS,
                       json={**WEEK,'effective_from':'2026-12-16','expected_id':initial['id']}).status_code==422
    override={'work_date':'2026-12-17','is_day_off':True}
    assert client.post(BASE+'/managers/manager/day',headers=HEADERS,json=override).status_code==200
    assert client.get('/api/attendance',headers=headers('manager')).json()['action'] is None
    override.update(is_day_off=False,start_minutes=540,end_minutes=1080,expected_revision=1)
    assert client.post(BASE+'/managers/manager/day',headers=HEADERS,json=override).status_code==200
    assert client.post('/api/attendance/complete',headers=headers('manager'),json=office_body(issue(client,'in'))).status_code==200
    assert client.post(BASE+'/managers/manager/day',headers=HEADERS,json={**override,'expected_revision':2}).status_code==409
    # Weekly edits are versioned; a started shift keeps its saved start/end.
    assert client.post(BASE+'/managers/manager/schedule',headers=HEADERS,
                       json={**WEEK,'start_minutes':600,'expected_id':initial['id']}).status_code==201
    state=client.get('/api/attendance',headers=headers('manager')).json()
    assert state['record']['starts_at'].startswith('2026-12-17T02:00:00')


def test_manager_faces_and_own_requests_are_director_only(configured):
    client,users,_=configured
    claims=service.org.save_assignment('peer','regionalManager','south',None)
    users['peer']=record('peer',{**claims,'active':True})
    assert client.get('/api/attendance/faces/approved-manager/portrait',headers=headers('peer')).status_code==404
    assert client.delete('/api/attendance/faces/approved-manager',headers=headers('manager')).status_code==403
    assert client.delete('/api/attendance/faces/approved-manager',headers=headers('peer')).status_code==403
    assert client.delete('/api/attendance/faces/approved-manager',headers=HEADERS).status_code==200
    draft={'submission_key':'manager-request-001','kind':'attendanceCorrection','date':'2026-12-17',
           'reason':'Bổ sung giờ vào ca','correction':'checkIn','in_minutes':480}
    result=client.post('/api/requests',headers=headers('manager'),json=draft)
    assert result.status_code==201,result.text
    request_id=result.json()['request']['id']
    for actor in ('manager','peer'):
        assert client.patch('/api/requests/'+request_id+'/review',headers=headers(actor),json={'approve':True}).status_code==403
    assert client.get('/api/requests?approvals=true',headers=headers('peer')).json()['requests']==[]
    assert client.patch('/api/requests/'+request_id+'/review',headers=HEADERS,json={'approve':True}).status_code==200
    with service.org.database() as connection:
        recipients=connection.execute('SELECT uid FROM notifications WHERE request_id=%s',(request_id,)).fetchall()
        assert recipients==[{'uid':'admin'}]


def test_manager_can_self_enroll_but_only_director_verifies_identity(configured):
    client,users,_=configured
    claims=service.org.save_assignment('peer','regionalManager','south',None)
    users['peer']=record('peer',{**claims,'active':True})
    result=client.post('/api/attendance/complete',headers=headers('manager'),
        json=body(issue(client,'enroll'),consent=True,gps=None))
    assert result.status_code==200,result.text
    assert 'giám đốc' in result.json()['message']
    face_id=result.json()['enrollment_id']
    assert all(f['id']!=face_id for f in client.get('/api/attendance/faces',headers=headers('peer')).json()['faces'])
    for actor in ('manager','peer'):
        assert client.post(f'/api/attendance/faces/{face_id}/review',headers=headers(actor),
            json={'approve':True,'identity_verified':True}).status_code==403
    assert client.post(f'/api/attendance/faces/{face_id}/review',headers=HEADERS,
        json={'approve':True,'identity_verified':True}).status_code==200
    assert client.get('/api/attendance',headers=headers('manager')).json()['face']['approved_id']==face_id


def test_manager_timesheet_includes_self_and_staff_but_not_peer_managers(configured):
    client,users,_=configured
    claims=service.org.save_assignment('peer','regionalManager','south',None)
    users['peer']=record('peer',{**claims,'active':True})
    report=client.get('/api/attendance/timesheets?month=2026-12',headers=headers('manager')).json()
    assert {e['id'] for e in report['employees']}=={'manager','employee-1'}
    assert client.get('/api/attendance/timesheets?month=2026-12&employee_uid=peer',headers=headers('manager')).status_code==403


def test_office_changes_never_rewrite_saved_location_snapshots(configured):
    client,_,_=configured
    assert client.post('/api/attendance/complete',headers=headers('manager'),json=office_body(issue(client,'in'))).status_code==200
    assert client.delete(BASE+'/offices/hq?revision=1',headers=HEADERS).status_code==200
    with service.org.database() as connection:
        row=connection.execute('SELECT check_in_location FROM attendance_records').fetchone()
        assert row['check_in_location']['name']=='Văn phòng chính'
    assert client.get('/api/attendance',headers=headers('manager')).json()['action']=='out'
