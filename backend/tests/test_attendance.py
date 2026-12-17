import base64
from datetime import date, datetime, timedelta, timezone
import hashlib
import json
from types import SimpleNamespace
from unittest.mock import Mock

from cryptography.fernet import Fernet
from fastapi import HTTPException
from psycopg.types.json import Jsonb
import pytest

from app import attendance as service, face_engine
from test_employees import api, HEADERS, record

STAMP = datetime(2026,12,17,3,0,tzinfo=timezone.utc)  # 10:00 Vietnam.
IMAGES = ['A'*120,'B'*120,'C'*120]


@pytest.fixture
def attendance_api(api,monkeypatch,tmp_path):
    client,users=api
    monkeypatch.setattr(service,'firebase_app',lambda:None)
    monkeypatch.setattr(service,'now',lambda:STAMP)
    key=tmp_path/'biometric.key';key.write_bytes(Fernet.generate_key())
    monkeypatch.setenv('HRM_BIOMETRIC_KEY_FILE',str(key))
    claims=service.org.save_assignment('employee-1','employee','south','q7')
    users['employee-1'].custom_claims={**claims,'active':True}
    claims=service.org.save_assignment('manager','regionalManager','south',None)
    users['manager']=record('manager',{**claims,'active':True})
    with service.org.database() as connection:
        connection.execute("UPDATE stores SET latitude=21.03,longitude=105.8 WHERE id='q7'")
    captures=Mock(side_effect=lambda images,poses,template=None:{
        'vectors':[[1.,0.],[0.99,0.01],[0.98,0.02]],'portrait':b'private-face-photo',
        'hashes':[hashlib.sha256((images[0]+str(i)).encode()).hexdigest() for i in range(3)],'score':0.9})
    monkeypatch.setattr(face_engine,'verify_sequence',captures)
    return client,users,captures


def headers(uid='employee-1'):
    return {'Authorization':'Bearer '+uid}


def insert_request(kind,draft,uid='employee-1',request_id='approved-shift',status='approved'):
    with service.org.database() as connection:
        connection.execute('''INSERT INTO employee_requests(id,submission_key,owner_id,owner_name,owner_role,
            region_id,region_name,store_id,store_name,kind,draft,status,reviewed_at)
            VALUES(%s,%s,%s,'Employee','employee','south','South','q7','Store',%s,%s,%s,%s)''',
            (request_id,request_id,uid,kind,Jsonb(draft),status,STAMP))


def shift():
    insert_request('shiftRegistration',{'shift_days':[{'date':'2026-12-17','shift_id':'morning'}]})


def approved_face(uid='employee-1'):
    with service.org.database() as connection:
        connection.execute('''INSERT INTO face_enrollments(id,uid,name,status,features,portrait,model)
            VALUES(%s,%s,'Employee','approved',%s,%s,%s)''',('approved-'+uid,uid,
            face_engine.encrypt(json.dumps([[1.,0.]]).encode()),face_engine.encrypt(b'face'),face_engine.MODEL_ID))


def challenge(client,purpose='in'):
    response=client.post('/api/attendance/challenges',headers=headers(),json={'purpose':purpose})
    assert response.status_code==201,response.text
    identifier=response.json()['id']
    # DB issuance is real time; align the controlled test clock.
    with service.org.database() as connection:
        connection.execute('UPDATE attendance_challenges SET issued_at=%s,expires_at=%s WHERE id=%s',
            (STAMP-timedelta(seconds=2),STAMP+timedelta(minutes=2),identifier))
    return identifier


def body(identifier,**changes):
    return {'challenge_id':identifier,'images':IMAGES,'gps':{'latitude':21.03,'longitude':105.8,
        'accuracy':5.,'captured_at':STAMP.isoformat(),'is_mocked':False},**changes}


def test_enrollment_is_encrypted_requires_consent_and_scoped_identity_review(attendance_api):
    client,users,_=attendance_api
    identifier=challenge(client,'enroll')
    payload=body(identifier,consent=True,gps=None)
    assert client.post('/api/attendance/complete',headers=headers(),json={**payload,'consent':False}).status_code==422
    response=client.post('/api/attendance/complete',headers=headers(),json=payload)
    assert response.status_code==200,response.text
    face_id=response.json()['enrollment_id']
    with service.org.database() as connection:
        face=connection.execute('SELECT * FROM face_enrollments WHERE id=%s',(face_id,)).fetchone()
        assert b'private-face-photo' not in bytes(face['portrait'])
        assert face_engine.decrypt(face['portrait'])==b'private-face-photo'
        assert b'0.99' not in bytes(face['features'])
    assert client.get('/api/attendance/faces',headers=headers()).status_code==403
    assert client.get('/api/attendance/faces',headers=headers('manager')).json()['faces'][0]['id']==face_id
    assert client.get(f'/api/attendance/faces/{face_id}/portrait',headers=headers()).content==b'private-face-photo'
    assert client.post(f'/api/attendance/faces/{face_id}/review',headers=headers('manager'),json={'approve':True}).status_code==422
    assert client.post(f'/api/attendance/faces/{face_id}/review',headers=headers(),json={'approve':True,'identity_verified':True}).status_code==403
    assert client.post(f'/api/attendance/faces/{face_id}/review',headers=headers('manager'),json={'approve':True,'identity_verified':True}).status_code==200
    assert client.get('/api/attendance',headers=headers()).json()['face']['approved_id']==face_id
    assert client.post(f'/api/attendance/faces/{face_id}/review',headers=headers('manager'),json={'approve':True,'identity_verified':True}).status_code==409


def test_cannot_punch_until_shift_is_approved_and_face_verified(attendance_api):
    client,_,_=attendance_api
    insert_request('shiftRegistration',{'shift_days':[{'date':'2026-12-17','shift_id':'morning'}]},status='pending')
    assert client.get('/api/attendance',headers=headers()).json()['action'] is None
    assert client.post('/api/attendance/challenges',headers=headers(),json={'purpose':'in'}).status_code==409
    approved_face()
    assert client.post('/api/attendance/challenges',headers=headers(),json={'purpose':'in'}).status_code==409
    with service.org.database() as connection:
        connection.execute("UPDATE employee_requests SET status='approved'")
    assert client.get('/api/attendance',headers=headers()).json()['action']=='in'


def test_gps_and_face_punches_persist_use_server_time_and_retry_is_idempotent(attendance_api):
    client,_,_=attendance_api
    approved_face();shift()
    identifier=challenge(client)
    payload=body(identifier)
    response=client.post('/api/attendance/complete',headers=headers(),json=payload)
    assert response.status_code==200,response.text
    assert client.post('/api/attendance/complete',headers=headers(),json=payload).json()==response.json()
    assert client.post('/api/attendance/complete',headers=headers(),json={**payload,'consent':True}).status_code==409
    assert client.get('/api/attendance',headers=headers()).json()['action']=='out'
    with service.org.database() as connection:
        row=connection.execute('SELECT * FROM attendance_records').fetchone()
        assert row['check_in']==STAMP
        event=connection.execute('SELECT * FROM attendance_events').fetchone()
        assert event['evidence']['distance_meters']==0
        assert event['evidence']['face_score']==0.9
        connection.execute("UPDATE attendance_challenges SET issued_at=%s",(STAMP-timedelta(seconds=4),))
    out_id=challenge(client,'out')
    assert client.post('/api/attendance/complete',headers=headers(),json=body(out_id,images=['D'*120,'E'*120,'F'*120])).status_code==200
    state=client.get('/api/attendance',headers=headers()).json()
    assert state['action'] is None and state['record']['check_out'] is not None
    with service.org.database() as connection:
        assert connection.execute('SELECT count(*) AS n FROM attendance_records').fetchone()['n']==1
        assert connection.execute('SELECT count(*) AS n FROM attendance_events').fetchone()['n']==2


@pytest.mark.parametrize('gps_change,status_code',[
    ({'latitude':22.0},403),({'accuracy':100.},422),({'is_mocked':True},403),
    ({'captured_at':(STAMP-timedelta(minutes=5)).isoformat()},422),
    ({'captured_at':(STAMP+timedelta(minutes=5)).isoformat()},422),
])
def test_bad_location_never_calls_face_match_or_records_attendance(attendance_api,gps_change,status_code):
    client,_,captures=attendance_api
    approved_face();shift()
    payload=body(challenge(client));payload['gps'].update(gps_change)
    response=client.post('/api/attendance/complete',headers=headers(),json=payload)
    assert response.status_code==status_code,response.text
    captures.assert_not_called()
    with service.org.database() as connection:
        assert connection.execute('SELECT count(*) AS n FROM attendance_records').fetchone()['n']==0


def test_wrong_face_expired_or_other_person_challenge_cannot_punch(attendance_api):
    client,_,captures=attendance_api
    approved_face();shift()
    identifier=challenge(client)
    assert client.post('/api/attendance/complete',headers=HEADERS,json=body(identifier)).status_code==403
    captures.side_effect=HTTPException(403,'Khuôn mặt không khớp.')
    assert client.post('/api/attendance/complete',headers=headers(),json=body(identifier)).status_code==403
    with service.org.database() as connection:
        connection.execute('UPDATE attendance_challenges SET expires_at=%s',(STAMP-timedelta(seconds=1),))
    assert client.post('/api/attendance/complete',headers=headers(),json=body(identifier)).status_code==409


def test_shift_and_store_changes_during_face_check_are_rechecked(attendance_api):
    client,_,captures=attendance_api
    approved_face();shift()
    identifier=challenge(client)
    original=captures.side_effect
    def move(*args):
        with service.org.database() as connection:
            connection.execute("UPDATE stores SET latitude=22 WHERE id='q7'")
        return original(*args)
    captures.side_effect=move
    assert client.post('/api/attendance/complete',headers=headers(),json=body(identifier)).status_code==403
    with service.org.database() as connection:
        assert not connection.execute('SELECT * FROM attendance_records').fetchall()


def test_leave_and_conflicting_shifts_block_checkin(attendance_api):
    client,_,_=attendance_api
    approved_face();shift()
    insert_request('shiftRegistration',{'shift_days':[{'date':'2026-12-17','shift_id':'afternoon'}]},request_id='other-shift')
    assert client.get('/api/attendance',headers=headers()).json()['action'] is None
    insert_request('shiftChange',{'date':'2026-12-17','shift_id':'morning'},request_id='change')
    assert client.get('/api/attendance',headers=headers()).json()['action']=='in'
    insert_request('leave',{'date':'2026-12-17','end_date':'2026-12-18'},request_id='leave')
    assert client.get('/api/attendance',headers=headers()).json()['action'] is None


def test_timesheet_and_schedule_are_durable_and_region_scoped(attendance_api):
    client,users,_=attendance_api
    approved_face();shift()
    assert client.post('/api/attendance/complete',headers=headers(),json=body(challenge(client))).status_code==200
    calendar=client.get('/api/attendance/schedule?month=2026-12',headers=headers()).json()
    assert calendar['shifts'][0]['status']=='approved'
    report=client.get('/api/attendance/timesheets?month=2026-12',headers=headers('manager')).json()
    assert report['days'][0]['check_in'] is not None
    with service.org.database() as connection:
        connection.execute("INSERT INTO regions VALUES('north','NORTH','North')")
    claims=service.org.save_assignment('other-manager','regionalManager','north',None)
    users['other-manager']=record('other-manager',{**claims,'active':True})
    assert client.get('/api/attendance/timesheets?month=2026-12&employee_uid=employee-1',headers=headers('other-manager')).status_code==403
    assert client.get('/api/attendance/faces',headers=headers('other-manager')).json()['faces']==[]


def test_approved_checkout_correction_closes_the_open_shift(attendance_api):
    client,_,_=attendance_api
    approved_face();shift()
    assert client.post('/api/attendance/complete',headers=headers(),json=body(challenge(client))).status_code==200
    insert_request('attendanceCorrection',{'date':'2026-12-17','correction':'checkOut','out_minutes':1020},request_id='correction')
    assert client.get('/api/attendance',headers=headers()).json()['action'] is None
    report=client.get('/api/attendance/timesheets?month=2026-12',headers=headers()).json()
    assert report['days'][0]['correction_ids']==['correction']
    with service.org.database() as connection:
        assert connection.execute('SELECT check_out FROM attendance_records').fetchone()['check_out'] is None


def test_face_sequence_rejects_static_or_wrong_pose_and_different_identity(monkeypatch):
    items=[{'vector':[1.,0.],'yaw':0.,'hash':'a','portrait':b'x'},
           {'vector':[1.,0.],'yaw':0.2,'hash':'b','portrait':b'x'},
           {'vector':[1.,0.],'yaw':-0.2,'hash':'c','portrait':b'x'}]
    monkeypatch.setattr(face_engine,'inspect_image',Mock(side_effect=lambda raw:items[int(raw)]))
    assert face_engine.verify_sequence(['0','1','2'],['front','turn','opposite'],[[1.,0.]])['score']==1
    items[2]['yaw']=0.3
    with pytest.raises(HTTPException):face_engine.verify_sequence(['0','1','2'],['front','turn','opposite'])
    items[2]['yaw']=-0.2
    with pytest.raises(HTTPException):face_engine.verify_sequence(['0','1','2'],['front','turn','opposite'],[[0.,1.]])
    with pytest.raises(HTTPException):face_engine.verify_sequence(['0','0','0'],['front','turn','front'])


def test_manually_approved_checkin_can_be_followed_by_verified_gps_checkout(attendance_api):
    client,_,_=attendance_api
    approved_face();shift()
    insert_request('attendanceCorrection',{'date':'2026-12-17','correction':'checkIn','in_minutes':480},request_id='manual-in')
    assert client.get('/api/attendance',headers=headers()).json()['action']=='out'
    response=client.post('/api/attendance/complete',headers=headers(),json=body(challenge(client,'out')))
    assert response.status_code==200,response.text
    with service.org.database() as connection:
        row=connection.execute('SELECT * FROM attendance_records').fetchone()
        assert row['check_in'].astimezone(service.TZ).hour==8
        assert row['check_out']==STAMP


def test_template_revocation_or_a_replayed_photo_cannot_create_a_second_punch(attendance_api):
    client,_,_=attendance_api
    approved_face();shift()
    first=challenge(client)
    assert client.post('/api/attendance/complete',headers=headers(),json=body(first)).status_code==200
    with service.org.database() as connection:
        connection.execute('UPDATE attendance_challenges SET issued_at=%s',(STAMP-timedelta(seconds=4),))
    second=challenge(client,'out')
    assert client.post('/api/attendance/complete',headers=headers(),json=body(second)).status_code==409
    assert client.delete('/api/attendance/faces/approved-employee-1',headers=headers('manager')).status_code==200
    assert client.post('/api/attendance/complete',headers=headers(),json=body(second,images=['D'*120,'E'*120,'F'*120])).status_code==409


def test_biometric_backup_includes_the_exact_vault_key(attendance_api,tmp_path):
    from pathlib import Path
    from zipfile import ZipFile
    import os
    from tools.backup_reports import backup
    approved_face()
    saved=backup(tmp_path/'backups')
    with ZipFile(saved) as archive:
        assert archive.read('biometrics/biometric.key')==Path(os.environ['HRM_BIOMETRIC_KEY_FILE']).read_bytes()
        assert json.loads(archive.read('manifest.json'))['biometric_key_included'] is True


def test_director_keeps_attendance_history_after_employee_deletion(attendance_api):
    client,_,_=attendance_api
    approved_face();shift()
    assert client.post('/api/attendance/complete',headers=headers(),json=body(challenge(client))).status_code==200
    assert client.delete('/api/admin/employees/employee-1',headers=HEADERS).status_code==200
    report=client.get('/api/attendance/timesheets?month=2026-12',headers=HEADERS)
    assert report.status_code==200,report.text
    assert report.json()['days'][0]['employee_id']=='employee-1'
    with service.org.database() as connection:
        assert not connection.execute("SELECT * FROM face_enrollments WHERE uid='employee-1'").fetchall()
