import io
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from types import SimpleNamespace

import pytest
from PIL import Image
from firebase_admin import messaging
from unittest.mock import Mock

from app import main, reports, notifications
from test_kpi import setup as org_setup, headers
from test_employees import api, record


@pytest.fixture
def setup(org_setup, monkeypatch, tmp_path):
    monkeypatch.setattr(reports, 'firebase_app', lambda: None)
    monkeypatch.setattr(notifications, 'firebase_app', lambda: None)
    monkeypatch.setattr(reports, 'now', lambda: datetime(2026,12,16,tzinfo=timezone.utc))
    monkeypatch.setenv('HRM_REPORTS_DIR',str(tmp_path/'images'))
    monkeypatch.setattr(messaging,'send',Mock())
    return org_setup


def publish(c,uid='admin',**changes):
    return c.post('/api/reports',headers=headers(uid),json={
        'request_key':'unique-report-request-001','title':'Hình ảnh quầy kệ','instructions':'Gửi ảnh toàn cảnh và bảng giá.',
        'due_at':'2026-12-20T18:00:00+07:00','min_images':1,'max_images':3,**changes})


def image_bytes():
    output=io.BytesIO()
    image=Image.new('RGB',(64,48),'blue')
    exif=Image.Exif(); exif[270]='private camera metadata'
    image.save(output,format='JPEG',exif=exif)
    return output.getvalue()


def upload(c,r,uid='employee-1',key='unique-photo-upload-001',raw=None):
    return c.post(f'/api/reports/{r}/draft/images/{key}',headers={**headers(uid),'Content-Type':'application/octet-stream'},content=image_bytes() if raw is None else raw)


def person(c,r,uid='employee-1',viewer=None):
    return c.get(f'/api/reports/{r}/people/{uid}',headers=headers(viewer or uid))


def send(c,r,uid='employee-1',**changes):
    revision=person(c,r,uid).json()['draft']['revision']
    return c.post(f'/api/reports/{r}/submit',headers=headers(uid),json={'request_key':'unique-submission-key-001','content':'Đã sắp xếp đủ bảng giá.','expected_revision':revision,**changes})


def review(c,r,submission,uid='manager-a',employee='employee-1',**changes):
    return c.post(f'/api/reports/{r}/people/{employee}/reviews',headers=headers(uid),json={
        'review_key':'unique-review-request-001','submission_id':submission,'action':'revise','note':'Bổ sung ảnh toàn cảnh. ',**changes})


def edit(c,r,submission,uid='employee-1'):
    return c.post(f'/api/reports/{r}/edit',headers=headers(uid),json={'submission_id':submission})


def test_publish_scope_fixed_roster_and_private_draft(setup):
    c,users=setup
    assert c.get('/api/reports').status_code==401
    for uid in ['employee-1','manager-a']:
        assert publish(c,uid).status_code==403
        assert c.get('/api/reports/recipients',headers=headers(uid)).status_code==403
    r=publish(c).json()['id']
    assert publish(c).json()['id']==r
    assert publish(c,title='Changed title').status_code==409
    for uid,total in [('admin',3),('manager-a',2),('employee-1',1)]:
        data=c.get('/api/reports/'+r,headers=headers(uid)).json()
        assert data['stats']['total']==total
    assert person(c,r,'employee-north','manager-a').status_code==404
    assert person(c,r,'employee-2','employee-1').status_code==404
    assert c.patch(f'/api/reports/{r}/draft',headers=headers('employee-1'),json={'content':'Private draft','expected_revision':0}).status_code==200
    assert person(c,r,viewer='manager-a').json()['draft'] is None
    assert 'Private draft' not in str(person(c,r,viewer='admin').json())
    claims=main.org.save_assignment('late-joiner','employee','south','q7')
    users['late-joiner']=record('late-joiner',{**claims,'active':True})
    assert c.get('/api/reports',headers=headers('late-joiner')).json()['reports']==[]
    assert c.get('/api/reports/'+r,headers=headers('admin')).json()['stats']['total']==3


@pytest.mark.parametrize('changes',[
    {'title':'  '},{'instructions':' '},{'due_at':'2026-12-20T18:00:00'},
    {'due_at':'2020-01-01T00:00:00Z'},{'min_images':4},{'max_images':6},
    {'audience':'stores','audience_ids':[]},{'audience':'stores','audience_ids':['missing']},
    {'audience':'all','audience_ids':['q7']},{'extra':'forbidden'},
])
def test_publish_validation(setup,changes):
    c,_=setup
    assert publish(c,**changes).status_code==422


def test_audience_regions_stores_and_filters(setup):
    c,_=setup
    r=publish(c,audience='stores',audience_ids=['q7']).json()['id']
    assert c.get('/api/reports/'+r,headers=headers('admin')).json()['stats']['total']==1
    assert c.get('/api/reports/'+r,headers=headers('employee-2')).status_code==404
    assert c.get('/api/reports?q=quầy&from_date=2026-12-20&to_date=2026-12-20',headers=headers('admin')).json()['reports'][0]['id']==r
    assert c.get('/api/reports?to_date=2026-12-19',headers=headers('admin')).json()['reports']==[]
    assert c.get('/api/reports?from_date=2026-12-20&to_date=2026-12-19',headers=headers('admin')).status_code==422
    r2=publish(c,request_key='unique-report-request-002',audience='regions',audience_ids=['north']).json()['id']
    assert c.get('/api/reports/'+r2,headers=headers('manager-a')).status_code==404
    assert len(c.get('/api/reports?limit=1',headers=headers('admin')).json()['reports'])==1
    assert c.get('/api/reports?limit=1',headers=headers('admin')).json()['has_more']


def test_draft_upload_validation_idempotency_and_authenticated_images(setup):
    c,_=setup
    r=publish(c).json()['id']
    assert upload(c,r,raw=b'<svg>not an image</svg>').status_code==422
    assert upload(c,r,raw=b'x'*(reports.MAX_BYTES+1)).status_code==413
    assert upload(c,r,uid='manager-a').status_code==403
    response=upload(c,r); assert response.status_code==201,response.text
    draft=response.json(); photo=draft['images'][0]['id']
    assert draft['revision']==1
    assert upload(c,r).json()['revision']==1
    assert upload(c,r,raw=image_bytes()+b'changed').status_code==409
    assert c.get('/api/reports/images/'+photo).status_code==401
    for uid in ['manager-a','admin','employee-2']:
        assert c.get('/api/reports/images/'+photo,headers=headers(uid)).status_code==404
    result=c.get('/api/reports/images/'+photo,headers=headers('employee-1'))
    assert result.status_code==200 and 'no-store' in result.headers['cache-control']
    assert result.headers['content-type']=='image/jpeg'
    assert not Image.open(io.BytesIO(result.content)).getexif()
    assert c.patch(f'/api/reports/{r}/draft',headers=headers('employee-1'),json={'content':'Stale draft','expected_revision':0}).status_code==409
    result=c.patch(f'/api/reports/{r}/draft',headers=headers('employee-1'),json={'content':'Saved draft','expected_revision':1})
    assert result.json()['revision']==2
    assert person(c,r).json()['draft']['content']=='Saved draft'
    assert c.delete(f'/api/reports/{r}/draft/images/{photo}',headers=headers('employee-2')).status_code==404
    assert c.delete(f'/api/reports/{r}/draft/images/{photo}',headers=headers('employee-1')).json()['revision']==3
    assert not list(reports.media_root().glob('*.jpg'))


def test_submit_review_resubmit_history_and_inbox_only(setup):
    c,_=setup
    r=publish(c).json()['id']
    assert send(c,r).status_code==422
    photo=upload(c,r).json()['images'][0]['id']
    result=send(c,r); assert result.status_code==201,result.text
    submission=result.json()['id']
    replay=c.post(f'/api/reports/{r}/submit',headers=headers('employee-1'),json={
        'request_key':'unique-submission-key-001','content':'Đã sắp xếp đủ bảng giá.','expected_revision':1})
    assert replay.json()['id']==submission
    assert send(c,r,request_key='unique-submission-key-002').status_code==409
    assert c.delete(f'/api/reports/{r}/draft/images/{photo}',headers=headers('employee-1')).status_code==409
    for uid,status in [('admin',200),('manager-a',200),('manager-b',404),('employee-2',404)]:
        assert c.get('/api/reports/images/'+photo,headers=headers(uid)).status_code==status
    assert review(c,r,submission,uid='manager-b').status_code==404
    assert review(c,r,submission,uid='employee-1').status_code==403
    assert review(c,r,submission,note='').status_code==422
    assert review(c,r,submission).status_code==200
    assert review(c,r,submission).status_code==200
    assert person(c,r).json()['can_submit']
    assert edit(c,r,submission).status_code==200
    upload(c,r,key='unique-photo-upload-002')
    second=send(c,r,request_key='unique-submission-key-002',content='Đã bổ sung toàn cảnh.').json()['id']
    assert review(c,r,submission,review_key='unique-review-request-002',action='accept').status_code==409
    assert review(c,r,second,review_key='unique-review-request-003',action='accept',note='').status_code==200
    data=person(c,r).json()
    assert data['can_submit']
    assert [s['version'] for s in data['submissions']]==[2,1]
    assert data['submissions'][1]['content']=='Đã sắp xếp đủ bảng giá.'
    assert len(data['submissions'][1]['reviews'])==1
    inbox=c.get('/api/notifications',headers=headers('employee-1')).json()
    assert any(n['kind']=='reportFeedback' and n['report_id']==r and n['report_employee_uid']=='employee-1' for n in inbox['notifications'])
    with main.org.database() as db:
        assert db.execute('SELECT count(*) AS n FROM push_deliveries').fetchone()['n']==0
    notifications.dispatch_pending()
    messaging.send.assert_not_called()


def test_scope_moves_with_current_assignments_and_preserves_director_history(setup):
    c,users=setup
    r=publish(c).json()['id']; photo=upload(c,r).json()['images'][0]['id']; sub=send(c,r).json()['id']
    assert c.patch('/api/admin/stores/q7/region',headers=headers('admin'),json={'region_id':'north'}).status_code==200
    assert person(c,r,viewer='manager-a').status_code==404
    assert c.get('/api/reports/images/'+photo,headers=headers('manager-a')).status_code==404
    assert not any(n['kind']=='reportSubmitted' for n in c.get('/api/notifications',headers=headers('manager-a')).json()['notifications'])
    assert person(c,r,viewer='manager-b').status_code==200
    assert review(c,r,sub,uid='manager-b',action='accept').status_code==200
    assert c.delete('/api/admin/employees/employee-1',headers=headers('admin')).status_code==200
    assert person(c,r,viewer='manager-b').status_code==404
    assert person(c,r,viewer='admin').json()['submissions'][0]['id']==sub
    assert c.get('/api/reports/images/'+photo,headers=headers('admin')).status_code==200


def test_parallel_upload_quota_and_disabled_account(setup):
    c,users=setup
    r=publish(c,max_images=1).json()['id']
    user=SimpleNamespace(uid='employee-1',claims=users['employee-1'].custom_claims)
    raw=image_bytes(); canonical,width,height=reports.image_data(raw)
    def store(key):
        try: return reports.store_image(user,r,key,raw,canonical,width,height)
        except Exception as e: return e
    with ThreadPoolExecutor(max_workers=2) as pool:
        result=list(pool.map(store,['parallel-photo-upload-001','parallel-photo-upload-002']))
    assert sum(isinstance(v,dict) for v in result)==1
    assert len(list(reports.media_root().glob('*.jpg')))==1
    users['employee-1'].disabled=True
    assert upload(c,r,key='unique-photo-upload-003').status_code in (401,403)


def test_late_and_overdue_and_draft_conflict(setup,monkeypatch):
    c,_=setup
    r=publish(c).json()['id']
    monkeypatch.setattr(reports,'now',lambda: datetime(2026,12,22,tzinfo=timezone.utc))
    assert c.get(f'/api/reports/{r}?status=overdue',headers=headers('admin')).json()['stats']['pending']==3
    upload(c,r); sub=send(c,r).json()['id']
    with main.org.database() as db:
        db.execute('UPDATE report_submissions SET submitted_at=%s WHERE id=%s',(reports.now(),sub))
    late=c.get(f'/api/reports/{r}?status=late',headers=headers('admin')).json()
    assert late['stats']['late']==1 and len(late['targets'])==1


def test_disk_write_failure_rolls_back_draft(setup,monkeypatch):
    c,_=setup
    r=publish(c).json()['id']
    original=reports.image_path
    def unavailable(key):
        path=original(key)
        path.parent.mkdir(parents=True,exist_ok=True)
        # A directory cannot be opened as an image file.
        path.mkdir()
        return path
    monkeypatch.setattr(reports,'image_path',unavailable)
    response=upload(c,r)
    assert response.status_code==503
    assert person(c,r).json()['draft']['revision']==0


def test_combined_backup_contains_database_and_referenced_images(setup,tmp_path):
    import json
    from zipfile import ZipFile
    from tools.backup_reports import backup
    c,_=setup
    r=publish(c).json()['id']
    upload(c,r)
    send(c,r)
    archive=backup(tmp_path/'backups')
    with ZipFile(archive) as saved:
        manifest=json.loads(saved.read('manifest.json'))
        assert manifest['images']==1
        assert saved.read('database.dump').startswith(b'PGDMP')
        paths=[path for path in saved.namelist() if path.startswith('report-images/')]
        assert len(paths)==1
        assert Image.open(io.BytesIO(saved.read(paths[0]))).size==(64,48)


def test_employee_edits_without_review_reuses_photos_and_preserves_history(setup):
    c,_=setup
    r=publish(c).json()['id']; photo=upload(c,r).json()['images'][0]['id']; first=send(c,r).json()['id']
    draft=edit(c,r,first).json()
    assert draft['content']=='Đã sắp xếp đủ bảng giá.'
    assert draft['base_submission_id']==first
    assert [i['id'] for i in draft['images']]==[photo]
    assert edit(c,r,first).json()==draft
    assert person(c,r,viewer='manager-a').json()['submissions'][0]['content']=='Đã sắp xếp đủ bảng giá.'
    saved=c.patch(f'/api/reports/{r}/draft',headers=headers('employee-1'),json={'content':'Cập nhật bảng giá mới.','expected_revision':draft['revision']}).json()
    assert edit(c,r,first).json()==saved
    second=send(c,r,request_key='unique-submission-key-002',content='Cập nhật bảng giá mới.').json()['id']
    history=person(c,r).json()['submissions']
    assert [s['id'] for s in history]==[second,first]
    assert [s['images'][0]['id'] for s in history]==[photo,photo]
    assert history[1]['content']=='Đã sắp xếp đủ bảng giá.'
    assert len(list(reports.media_root().glob('*.jpg')))==1
    with main.org.database() as db:
        assert db.execute('SELECT count(*) AS n FROM report_submission_images').fetchone()['n']==2
    assert edit(c,r,first).status_code==409


def test_replacing_and_removing_draft_photos_does_not_remove_submitted_photos(setup):
    c,_=setup
    r=publish(c,max_images=1).json()['id']; original=upload(c,r).json()['images'][0]['id']; first=send(c,r).json()['id']
    edit(c,r,first)
    assert upload(c,r,key='unique-photo-upload-002').status_code==422
    removed=c.delete(f'/api/reports/{r}/draft/images/{original}',headers=headers('employee-1'))
    assert removed.status_code==200 and removed.json()['images']==[]
    assert send(c,r,request_key='unique-submission-key-002').status_code==422
    assert c.get('/api/reports/images/'+original,headers=headers('manager-a')).status_code==200
    replacement=upload(c,r,key='unique-photo-upload-003').json()['images'][0]['id']
    assert c.get('/api/reports/images/'+replacement,headers=headers('manager-a')).status_code==404
    second=send(c,r,request_key='unique-submission-key-002').json()['id']
    history=person(c,r).json()['submissions']
    assert history[0]['id']==second and history[0]['images'][0]['id']==replacement
    assert history[1]['id']==first and history[1]['images'][0]['id']==original
    assert len(list(reports.media_root().glob('*.jpg')))==2


def test_edit_accepted_report_requires_review_of_the_new_version(setup):
    c,_=setup
    r=publish(c).json()['id']; upload(c,r); first=send(c,r).json()['id']
    assert review(c,r,first,action='accept',note='').status_code==200
    assert edit(c,r,first).status_code==200
    second=send(c,r,request_key='unique-submission-key-002',content='Sửa lại thông tin.').json()['id']
    history=person(c,r,viewer='manager-a').json()['submissions']
    assert history[0]['id']==second and history[0]['status']=='submitted'
    assert history[1]['status']=='accepted' and history[1]['reviews'][0]['action']=='accept'
    assert review(c,r,first,review_key='unique-review-request-002',action='accept').status_code==409
    inbox=c.get('/api/notifications',headers=headers('manager-a')).json()['notifications']
    assert any(n['kind']=='reportSubmitted' and n['title']=='Nhân viên đã cập nhật báo cáo' for n in inbox)
    with main.org.database() as db:
        assert db.execute('SELECT count(*) AS n FROM push_deliveries').fetchone()['n']==0


def test_edit_permissions_and_parallel_edit_initialization(setup):
    c,users=setup
    r=publish(c).json()['id']; upload(c,r); first=send(c,r).json()['id']
    for uid in ['admin','manager-a','manager-b']:
        assert edit(c,r,first,uid).status_code==403
    assert edit(c,r,first,'employee-2').status_code==409
    user=SimpleNamespace(uid='employee-1',claims=users['employee-1'].custom_claims)
    body=reports.EditInput(submission_id=first)
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(lambda _: reports.begin_edit(user,r,body),range(2)))
    assert results[0]==results[1]
    assert len(results[0]['images'])==1
    assert person(c,r,'employee-2').json()['draft']['images']==[]
    users['employee-1'].disabled=True
    assert edit(c,r,first).status_code in (401,403)


def test_parallel_edited_submissions_are_idempotent_and_revision_checked(setup):
    c,users=setup
    r=publish(c).json()['id']; upload(c,r); first=send(c,r).json()['id']
    draft=edit(c,r,first).json()
    user=SimpleNamespace(uid='employee-1',claims=users['employee-1'].custom_claims)
    body=reports.SubmitInput(request_key='parallel-edit-submission-001',content='New content',expected_revision=draft['revision'])
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(lambda _: reports.submit(user,r,body),range(2)))
    assert results[0]==results[1]
    assert len(person(c,r).json()['submissions'])==2
    assert send(c,r,request_key='unique-submission-key-003').status_code==409


def test_edit_migration_preserves_existing_submissions_and_unfinished_revision_drafts(setup):
    from pathlib import Path
    from alembic import command
    from alembic.config import Config
    c,_=setup
    r=publish(c).json()['id']; photo=upload(c,r).json()['images'][0]['id']; first=send(c,r).json()['id']
    config=Config(str(Path(__file__).resolve().parents[1]/'alembic.ini'))
    command.downgrade(config,'0010_photo_reports')
    with main.org.database() as db:
        db.execute("UPDATE report_drafts SET content='Unfinished revision notes' WHERE report_id=%s AND employee_uid='employee-1'",(r,))
    command.upgrade(config,'head')
    data=person(c,r).json()
    assert data['submissions'][0]['images'][0]['id']==photo
    assert data['draft']['content']=='Unfinished revision notes'
    assert data['draft']['base_submission_id']==first
    assert edit(c,r,first).json()['content']=='Unfinished revision notes'
