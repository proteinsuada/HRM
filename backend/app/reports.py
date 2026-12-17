"""Assigned photo reports with private media, server drafts and submission history."""
import hashlib
import io
import logging
import os
import re
import warnings
from datetime import date, datetime, timezone
from pathlib import Path
from types import SimpleNamespace
from typing import Annotated, Literal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.responses import FileResponse
from firebase_admin import auth
from PIL import Image, ImageOps, UnidentifiedImageError
from psycopg.types.json import Jsonb
from pydantic import AwareDatetime, Field, field_validator, model_validator
from starlette.concurrency import run_in_threadpool

from . import organization as org, sales
from .database import BACKEND_ROOT
from .firebase import firebase_app

MAX_BYTES=5*1024*1024
KEY_PATTERN=r'^[a-zA-Z0-9_-]{16,80}$'
IMAGE_COLUMNS='id,upload_key,byte_size,width,height,created_at'
logger=logging.getLogger('hrm.reports')


def now():
    return datetime.now(timezone.utc)


class NewReport(sales.StrictInput):
    request_key: str = Field(pattern=KEY_PATTERN)
    title: str = Field(min_length=3,max_length=160)
    instructions: str = Field(min_length=1,max_length=8000)
    due_at: AwareDatetime
    min_images: int = Field(default=1,strict=True,ge=1,le=5)
    max_images: int = Field(default=5,strict=True,ge=1,le=5)
    audience: Literal['all','regions','stores'] = 'all'
    audience_ids: list[str] = Field(default_factory=list,max_length=1000)

    @field_validator('title','instructions',mode='before')
    @classmethod
    def trim(cls,value):
        return value.strip() if isinstance(value,str) else value

    @model_validator(mode='after')
    def validate_audience(self):
        self.audience_ids=sorted(set(self.audience_ids))
        if self.min_images>self.max_images or (self.audience=='all' and self.audience_ids) or (self.audience!='all' and not self.audience_ids):
            raise ValueError('Invalid image count or audience.')
        return self


class DraftInput(sales.StrictInput):
    content: str = Field(default='',max_length=8000)
    expected_revision: int = Field(strict=True,ge=0)


class SubmitInput(DraftInput):
    request_key: str = Field(pattern=KEY_PATTERN)


class EditInput(sales.StrictInput):
    submission_id: str = Field(min_length=1,max_length=80)


class ReviewInput(sales.StrictInput):
    review_key: str = Field(pattern=KEY_PATTERN)
    submission_id: str = Field(min_length=1,max_length=80)
    action: Literal['accept','revise','comment']
    note: str = Field(default='',max_length=2000)

    @field_validator('note',mode='before')
    @classmethod
    def trim(cls,value):
        return value.strip() if isinstance(value,str) else value

    @model_validator(mode='after')
    def require_note(self):
        if self.action!='accept' and len(self.note)<5:
            raise ValueError('Please explain the feedback.')
        return self


def actor(user):
    claims=org.effective_claims(user.uid,user.claims)
    if claims.get('role') not in ('employee','regionalManager','director'):
        raise HTTPException(403,'Bạn không có quyền truy cập báo cáo.')
    return SimpleNamespace(uid=user.uid,claims=claims)


def fresh(uid,role=None):
    account=auth.get_user(uid,app=firebase_app())
    if account.disabled or (account.custom_claims or {}).get('active') is not True:
        raise HTTPException(403,'Tài khoản đã bị khóa hoặc chưa được cấp quyền.')
    person=actor(SimpleNamespace(uid=uid,claims=account.custom_claims or {}))
    if role and person.claims['role']!=role:
        raise HTTPException(403,'Vai trò tài khoản không được thực hiện thao tác này.')
    person.name=account.display_name or account.email or uid
    return person


def active_people():
    result=[]
    for user in auth.list_users(max_results=1000,app=firebase_app()).iterate_all():
        if user.disabled or (user.custom_claims or {}).get('active') is not True:
            continue
        try:
            claims=actor(SimpleNamespace(uid=user.uid,claims=user.custom_claims or {})).claims
        except HTTPException:
            continue
        result.append({'uid':user.uid,'name':user.display_name or user.email or user.uid,'claims':claims})
    return result


def scope(person,alias='t'):
    if person.claims['role']=='director':
        return 'true',[]
    if person.claims['role']=='employee':
        return alias+'.employee_uid=%s',[person.uid]
    return '('+alias+'''.employee_uid=%s OR EXISTS(SELECT 1 FROM assignments a JOIN stores s ON s.id=a.store_id
        WHERE a.uid='''+alias+".employee_uid AND a.role='employee' AND s.region_id=ANY(%s)))",[person.uid,person.claims.get('managedRegionIds',[])]


def report(c,report_id):
    row=c.execute('SELECT * FROM report_requests WHERE id=%s',(report_id,)).fetchone()
    if not row:
        raise HTTPException(404,'Không tìm thấy yêu cầu báo cáo.')
    return row


def target(c,person,report_id,uid,*,lock=False):
    clause,params=scope(person)
    row=c.execute('''SELECT t.*,s.status,s.version,s.submitted_at,d.content IS NOT NULL AS draft_exists
        FROM report_targets t LEFT JOIN report_submissions s ON s.id=t.last_submission_id
        LEFT JOIN report_drafts d ON d.report_id=t.report_id AND d.employee_uid=t.employee_uid
        WHERE t.report_id=%s AND t.employee_uid=%s AND '''+clause+(' FOR UPDATE OF t' if lock else ''),
        (report_id,uid,*params)).fetchone()
    if not row:
        raise HTTPException(404,'Báo cáo không thuộc phạm vi của bạn.')
    row['status']=row['status'] or 'pending'
    return row


def pending_target(c,person,report_id):
    row=target(c,person,report_id,person.uid,lock=True)
    draft=draft_for(c,report_id,person.uid)
    if draft['base_submission_id']!=row['last_submission_id']:
        raise HTTPException(409,'Báo cáo đã có lần gửi mới. Mở Sửa báo cáo để tiếp tục từ bản mới nhất.')
    return row


def media_lock(c):
    # A combined database/media backup takes the exclusive form of this lock.
    c.execute('SELECT pg_advisory_xact_lock_shared(hashtext(%s))',('report-media-backup',))


def media_root():
    return Path(os.getenv('HRM_REPORTS_DIR',str(BACKEND_ROOT/'.runtime/report-images'))).expanduser().resolve()


def image_path(key):
    if not re.fullmatch(r'[a-f0-9-]{36}\.jpg',key):
        raise HTTPException(404,'Không tìm thấy ảnh.')
    root=media_root()
    path=(root/key).resolve()
    if not path.is_relative_to(root):
        raise HTTPException(404,'Không tìm thấy ảnh.')
    return path


def image_data(raw):
    try:
        with warnings.catch_warnings():
            warnings.simplefilter('error',Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(raw)) as probe:
                if probe.format not in ('JPEG','PNG','WEBP') or getattr(probe,'n_frames',1)!=1:
                    raise ValueError('Unsupported image.')
                if probe.width*probe.height>20_000_000:
                    raise ValueError('Too many pixels.')
                probe.verify()
            with Image.open(io.BytesIO(raw)) as source:
                oriented=ImageOps.exif_transpose(source)
                oriented.thumbnail((1920,1920),Image.Resampling.LANCZOS)
                rgba=oriented.convert('RGBA')
                rgb=Image.new('RGB',rgba.size,'white')
                rgb.paste(rgba,mask=rgba.getchannel('A'))
                out=io.BytesIO()
                rgb.save(out,format='JPEG',quality=85,exif=b'')
                return out.getvalue(),rgb.width,rgb.height
    except (UnidentifiedImageError,Image.DecompressionBombError,Image.DecompressionBombWarning,OSError,ValueError,SyntaxError):
        raise HTTPException(422,'Ảnh chưa hợp lệ. Chọn ảnh JPG, PNG hoặc WebP, không quá 20 megapixel.') from None


def draft_for(c,report_id,uid,*,lock=False):
    if lock:
        c.execute('INSERT INTO report_drafts(report_id,employee_uid) VALUES(%s,%s) ON CONFLICT DO NOTHING',(report_id,uid))
    row=c.execute('SELECT * FROM report_drafts WHERE report_id=%s AND employee_uid=%s'+(' FOR UPDATE' if lock else ''),(report_id,uid)).fetchone()
    return row or {'content':'','revision':0,'base_submission_id':None}


def draft_result(c,report_id,uid):
    draft=draft_for(c,report_id,uid)
    images=draft_images(c,report_id,uid)
    return {'content':draft['content'],'revision':draft['revision'],'base_submission_id':draft['base_submission_id'],'images':images}


def draft_images(c,report_id,uid):
    return c.execute('SELECT '+IMAGE_COLUMNS+''' FROM report_images WHERE report_id=%s AND employee_uid=%s
        AND (submission_id IS NULL OR id IN (SELECT image_id FROM report_draft_images WHERE report_id=%s AND employee_uid=%s))
        ORDER BY created_at,id''',(report_id,uid,report_id,uid)).fetchall()


def begin_edit(user,report_id,body):
    with org.database() as c:
        sales.lock_actor(c,user.uid)
        person=fresh(user.uid,'employee')
        assigned=target(c,person,report_id,user.uid,lock=True)
        if assigned['last_submission_id']!=body.submission_id:
            raise HTTPException(409,'Báo cáo đã có phiên bản khác. Hãy tải lại trước khi sửa.')
        draft=draft_for(c,report_id,user.uid,lock=True)
        if draft['base_submission_id']==body.submission_id:
            return draft_result(c,report_id,user.uid)
        if draft['base_submission_id'] is not None:
            raise HTTPException(409,'Bản nháp đang dựa trên phiên bản khác. Hãy tải lại.')
        c.execute('''INSERT INTO report_draft_images(report_id,employee_uid,image_id)
            SELECT %s,%s,image_id FROM report_submission_images WHERE submission_id=%s''',(report_id,user.uid,body.submission_id))
        c.execute('''UPDATE report_drafts SET content=(SELECT content FROM report_submissions WHERE id=%s),
            base_submission_id=%s,revision=revision+1,updated_at=now() WHERE report_id=%s AND employee_uid=%s''',
            (body.submission_id,body.submission_id,report_id,user.uid))
        return draft_result(c,report_id,user.uid)


def notify(c,uid,kind,report_id,employee_uid,title,body):
    c.execute('''INSERT INTO notifications(id,uid,kind,report_id,report_employee_uid,title,body)
        VALUES(%s,%s,%s,%s,%s,%s,%s)''',(str(uuid4()),uid,kind,report_id,employee_uid,title,body))


def publish(user,body):
    fresh(user.uid,'director')
    people=active_people()
    payload=body.model_dump(mode='json',exclude={'request_key'})
    with org.database() as c:
        sales.lock_actor(c,user.uid)
        director=fresh(user.uid,'director')
        existing=c.execute('SELECT * FROM report_requests WHERE created_by=%s AND request_key=%s',(user.uid,body.request_key)).fetchone()
        if existing:
            if existing['input']!=payload:
                raise HTTPException(409,'Lần gửi trước đã tạo yêu cầu báo cáo. Hãy kiểm tra danh sách.')
            return {'id':existing['id']}
        if body.due_at<=now():
            raise HTTPException(422,'Hạn nộp phải sau thời điểm hiện tại.')
        if body.audience!='all':
            table='regions' if body.audience=='regions' else 'stores'
            known={r['id'] for r in c.execute('SELECT id FROM '+table+' WHERE id=ANY(%s)',(body.audience_ids,)).fetchall()}
            if known!=set(body.audience_ids):
                raise HTTPException(422,'Khu vực hoặc điểm bán đã thay đổi. Hãy tải lại.')
        assigned=[]
        for p in people:
            claims=p['claims']
            if claims['role']!='employee' or not claims.get('storeId'):
                continue
            if body.audience=='regions' and claims.get('regionId') not in body.audience_ids:
                continue
            if body.audience=='stores' and claims.get('storeId') not in body.audience_ids:
                continue
            assigned.append(p)
        if not assigned:
            raise HTTPException(422,'Phạm vi đã chọn chưa có nhân viên đang hoạt động.')
        report_id=str(uuid4())
        c.execute('''INSERT INTO report_requests(id,request_key,input,title,instructions,due_at,min_images,max_images,created_by,created_by_name)
            VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',(report_id,body.request_key,Jsonb(payload),body.title,body.instructions,
                body.due_at,body.min_images,body.max_images,user.uid,director.name))
        for p in assigned:
            claims=p['claims']
            c.execute('''INSERT INTO report_targets(report_id,employee_uid,employee_name,store_id,store_name,region_id,region_name)
                VALUES(%s,%s,%s,%s,%s,%s,%s)''',(report_id,p['uid'],p['name'],claims['storeId'],claims['storeName'],claims['regionId'],claims['regionName']))
            notify(c,p['uid'],'reportAssigned',report_id,p['uid'],'Yêu cầu báo cáo mới',body.title)
    return {'id':report_id}


def stats(c,person,report_id,due):
    clause,params=scope(person)
    row=c.execute('''SELECT count(*) AS total,count(s.id) AS submitted,
        count(*) FILTER(WHERE s.status='needs_revision') AS needs_revision,
        count(*) FILTER(WHERE s.status='accepted') AS accepted,
        count(*) FILTER(WHERE s.submitted_at>%s) AS late
        FROM report_targets t LEFT JOIN report_submissions s ON s.id=t.last_submission_id
        WHERE t.report_id=%s AND '''+clause,(due,report_id,*params)).fetchone()
    return {**row,'pending':row['total']-row['submitted']}


def detail(user,report_id,*,query='',store_id='',status='all',offset=0,limit=50):
    person=actor(user)
    clause,params=scope(person)
    with org.database() as c:
        task=report(c,report_id)
        totals=stats(c,person,report_id,task['due_at'])
        if not totals['total'] and person.claims['role']!='director':
            raise HTTPException(404,'Báo cáo không thuộc phạm vi của bạn.')
        source=''' FROM report_targets t LEFT JOIN report_submissions x ON x.id=t.last_submission_id
            LEFT JOIN assignments a ON a.uid=t.employee_uid AND a.role='employee' LEFT JOIN stores s ON s.id=a.store_id
            WHERE t.report_id=%s AND '''+clause
        values=[report_id,*params]
        stores=c.execute('SELECT DISTINCT COALESCE(s.id,t.store_id) AS id,COALESCE(s.name,t.store_name) AS name'+source+' ORDER BY name,id',values).fetchall()
        if query.strip():
            source+=' AND (t.employee_name ILIKE %s OR COALESCE(s.name,t.store_name) ILIKE %s)'
            values.extend(['%'+query.strip()+'%']*2)
        if store_id:
            source+=' AND COALESCE(s.id,t.store_id)=%s'
            values.append(store_id)
        if status=='pending':
            source+=' AND x.id IS NULL'
        elif status=='overdue':
            source+=' AND (x.id IS NULL OR x.status=\'needs_revision\') AND %s>%s'
            values.extend([now(),task['due_at']])
        elif status=='late':
            source+=' AND x.submitted_at>%s'
            values.append(task['due_at'])
        elif status!='all':
            source+=' AND x.status=%s'
            values.append(status)
        rows=c.execute('''SELECT t.*,COALESCE(x.status,'pending') AS status,x.version,x.submitted_at,
            COALESCE(s.name,t.store_name) AS current_store_name'''+source+' ORDER BY t.employee_name,t.employee_uid LIMIT %s OFFSET %s',(*values,limit+1,offset)).fetchall()
        task.pop('input',None)
    return {'role':person.claims['role'],'viewer_uid':person.uid,'report':task,'stats':totals,'stores':stores,'targets':rows[:limit],'has_more':len(rows)>limit}


def person_detail(user,report_id,uid,*,offset=0,limit=10):
    person=actor(user)
    with org.database() as c:
        task=report(c,report_id)
        assigned=target(c,person,report_id,uid)
        submissions=c.execute('''SELECT * FROM report_submissions WHERE report_id=%s AND employee_uid=%s
            ORDER BY version DESC LIMIT %s OFFSET %s''',(report_id,uid,limit+1,offset)).fetchall()
        for row in submissions[:limit]:
            row.pop('input',None)
            row['images']=c.execute('SELECT '+','.join('i.'+col for col in IMAGE_COLUMNS.split(','))+''' FROM report_images i
                JOIN report_submission_images s ON s.image_id=i.id WHERE s.submission_id=%s ORDER BY s.position''',(row['id'],)).fetchall()
            row['reviews']=c.execute('SELECT id,actor_name,action,note,created_at FROM report_reviews WHERE submission_id=%s ORDER BY created_at,id',(row['id'],)).fetchall()
        can_submit=person.uid==uid and person.claims['role']=='employee'
        draft=draft_result(c,report_id,uid) if person.uid==uid else None
        task.pop('input',None)
    return {'role':person.claims['role'],'report':task,'target':assigned,'submissions':submissions[:limit],'has_more':len(submissions)>limit,
            'can_submit':can_submit,'can_review':person.uid!=uid and person.claims['role'] in ('director','regionalManager'), 'draft':draft}


def save_draft(user,report_id,body):
    with org.database() as c:
        sales.lock_actor(c,user.uid)
        person=fresh(user.uid,'employee')
        pending_target(c,person,report_id)
        draft=draft_for(c,report_id,user.uid,lock=True)
        if draft['revision']!=body.expected_revision:
            raise HTTPException(409,'Bản nháp đã thay đổi. Hãy tải lại để tiếp tục.')
        c.execute('UPDATE report_drafts SET content=%s,revision=revision+1,updated_at=now() WHERE report_id=%s AND employee_uid=%s',
                  (body.content,report_id,user.uid))
        return draft_result(c,report_id,user.uid)


def store_image(user,report_id,key,raw,canonical,width,height):
    path=None
    try:
        with org.database() as c:
            media_lock(c)
            sales.lock_actor(c,user.uid)
            person=fresh(user.uid,'employee')
            pending_target(c,person,report_id)
            task=report(c,report_id)
            draft_for(c,report_id,user.uid,lock=True)
            digest=hashlib.sha256(raw).hexdigest()
            existing=c.execute('SELECT * FROM report_images WHERE report_id=%s AND employee_uid=%s AND upload_key=%s',(report_id,user.uid,key)).fetchone()
            if existing:
                if existing['input_hash']!=digest or existing['submission_id']:
                    raise HTTPException(409,'Mã tải ảnh đã được dùng. Hãy kiểm tra bản nháp.')
                return draft_result(c,report_id,user.uid)
            count=len(draft_images(c,report_id,user.uid))
            if count>=task['max_images']:
                raise HTTPException(422,'Bản nháp đã đủ số ảnh tối đa.')
            image_id=str(uuid4())
            storage_key=image_id+'.jpg'
            path=image_path(storage_key)
            path.parent.mkdir(parents=True,exist_ok=True)
            with path.open('xb') as output:
                output.write(canonical)
            c.execute('''INSERT INTO report_images(id,report_id,employee_uid,upload_key,input_hash,storage_key,byte_size,width,height)
                VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s)''',(image_id,report_id,user.uid,key,digest,storage_key,len(canonical),width,height))
            c.execute('UPDATE report_drafts SET revision=revision+1,updated_at=now() WHERE report_id=%s AND employee_uid=%s',(report_id,user.uid))
            result=draft_result(c,report_id,user.uid)
        return result
    except Exception as error:
        if path is not None:
            try:
                path.unlink(missing_ok=True)
            except OSError:
                logger.warning('Unable to remove an uncommitted report image.')
        if isinstance(error,OSError):
            raise HTTPException(503,'Chưa thể lưu ảnh trên máy chủ. Vui lòng thử lại.') from None
        raise


def delete_image(user,report_id,image_id):
    with org.database() as c:
        media_lock(c)
        sales.lock_actor(c,user.uid)
        person=fresh(user.uid,'employee')
        pending_target(c,person,report_id)
        draft_for(c,report_id,user.uid,lock=True)
        image=c.execute('''SELECT storage_key,submission_id FROM report_images
            WHERE id=%s AND report_id=%s AND employee_uid=%s''',(image_id,report_id,user.uid)).fetchone()
        if not image:
            raise HTTPException(404,'Không tìm thấy ảnh trong bản nháp.')
        if image['submission_id'] is not None:
            removed=c.execute('DELETE FROM report_draft_images WHERE report_id=%s AND employee_uid=%s AND image_id=%s RETURNING image_id',
                              (report_id,user.uid,image_id)).fetchone()
            if not removed:
                raise HTTPException(404,'Không tìm thấy ảnh trong bản nháp.')
        else:
            c.execute('DELETE FROM report_images WHERE id=%s',(image_id,))
        c.execute('UPDATE report_drafts SET revision=revision+1,updated_at=now() WHERE report_id=%s AND employee_uid=%s',(report_id,user.uid))
        result=draft_result(c,report_id,user.uid)
    if image['submission_id'] is None:
        try:
            image_path(image['storage_key']).unlink(missing_ok=True)
        except OSError:
            logger.warning('Unable to remove a discarded report draft image.')
    return result


def submit(user,report_id,body):
    people=active_people()
    with org.database() as c:
        media_lock(c)
        sales.lock_actor(c,user.uid)
        person=fresh(user.uid,'employee')
        assigned=target(c,person,report_id,user.uid,lock=True)
        payload=body.model_dump(exclude={'request_key'})
        existing=c.execute('SELECT * FROM report_submissions WHERE report_id=%s AND employee_uid=%s AND request_key=%s',(report_id,user.uid,body.request_key)).fetchone()
        if existing:
            if existing['input']!=payload:
                raise HTTPException(409,'Lần gửi trước đã ghi nhận báo cáo. Hãy quay lại lịch sử để kiểm tra.')
            return {'id':existing['id']}
        task=report(c,report_id)
        draft=draft_for(c,report_id,user.uid,lock=True)
        if draft['base_submission_id']!=assigned['last_submission_id']:
            raise HTTPException(409,'Báo cáo đã có lần gửi mới. Mở Sửa báo cáo để tiếp tục từ bản mới nhất.')
        if draft['revision']!=body.expected_revision:
            raise HTTPException(409,'Bản nháp đã thay đổi. Hãy tải lại trước khi gửi.')
        images=draft_images(c,report_id,user.uid)
        if not task['min_images']<=len(images)<=task['max_images']:
            raise HTTPException(422,f"Báo cáo cần từ {task['min_images']} đến {task['max_images']} ảnh.")
        files=c.execute('SELECT storage_key FROM report_images WHERE id=ANY(%s)',([image['id'] for image in images],)).fetchall()
        if not all(image_path(image['storage_key']).is_file() for image in files):
            raise HTTPException(409,'Một ảnh chưa sẵn sàng. Hãy tải lại bản nháp hoặc gửi lại ảnh.')
        store=org.store(c,person.claims['storeId'],for_update=True)
        version=(assigned['version'] or 0)+1
        submission_id=str(uuid4())
        c.execute('''INSERT INTO report_submissions(id,report_id,employee_uid,employee_name,store_id,store_name,region_id,region_name,
            request_key,input,version,content) VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
            (submission_id,report_id,user.uid,person.name,store['id'],store['name'],store['region_id'],store['region_name'],
             body.request_key,Jsonb(payload),version,body.content))
        for position,image in enumerate(images):
            c.execute('INSERT INTO report_submission_images(submission_id,image_id,position) VALUES(%s,%s,%s)',(submission_id,image['id'],position))
        c.execute('UPDATE report_images SET submission_id=%s WHERE id=ANY(%s) AND submission_id IS NULL',(submission_id,[image['id'] for image in images]))
        c.execute('UPDATE report_targets SET last_submission_id=%s WHERE report_id=%s AND employee_uid=%s',(submission_id,report_id,user.uid))
        c.execute('DELETE FROM report_draft_images WHERE report_id=%s AND employee_uid=%s',(report_id,user.uid))
        c.execute("UPDATE report_drafts SET content='',base_submission_id=NULL,revision=revision+1,updated_at=now() WHERE report_id=%s AND employee_uid=%s",(report_id,user.uid))
        c.execute("UPDATE notifications SET read_at=COALESCE(read_at,now()) WHERE report_id=%s AND report_employee_uid=%s AND uid=%s AND kind IN ('reportAssigned','reportFeedback')",(report_id,user.uid,user.uid))
        for p in people:
            claims=p['claims']
            eligible=(p['uid']==task['created_by'] and claims['role']=='director') or (claims['role']=='regionalManager' and store['region_id'] in claims.get('managedRegionIds',[]))
            if eligible and p['uid']!=user.uid:
                notify(c,p['uid'],'reportSubmitted',report_id,user.uid,'Nhân viên đã cập nhật báo cáo' if version>1 else 'Có báo cáo mới từ nhân viên',task['title'])
    return {'id':submission_id}


def review(user,report_id,uid,body):
    with org.database() as c:
        for actor_uid in sorted({user.uid,uid}):
            sales.lock_actor(c,actor_uid)
        person=fresh(user.uid)
        if person.claims['role']=='employee' or person.uid==uid:
            raise HTTPException(403,'Chỉ quản lý hoặc giám đốc được phản hồi báo cáo của nhân viên.')
        placement=c.execute("SELECT store_id FROM assignments WHERE uid=%s AND role='employee'",(uid,)).fetchone()
        if placement:
            org.store(c,placement['store_id'],for_update=True)
        assigned=target(c,person,report_id,uid,lock=True)
        task=report(c,report_id)
        existing=c.execute('SELECT * FROM report_reviews WHERE submission_id=%s AND actor_uid=%s AND review_key=%s',
                           (body.submission_id,user.uid,body.review_key)).fetchone()
        if existing:
            if existing['action']!=body.action or existing['note']!=body.note:
                raise HTTPException(409,'Phản hồi trước đã được ghi nhận. Hãy tải lại.')
            return {'updated':True}
        if not assigned['last_submission_id'] or assigned['last_submission_id']!=body.submission_id:
            raise HTTPException(409,'Nhân viên đã có lần gửi khác hoặc chưa gửi báo cáo. Hãy tải lại.')
        c.execute('''INSERT INTO report_reviews(id,submission_id,review_key,actor_uid,actor_name,action,note)
            VALUES(%s,%s,%s,%s,%s,%s,%s)''',(str(uuid4()),body.submission_id,body.review_key,user.uid,person.name,body.action,body.note))
        if body.action!='comment':
            c.execute('UPDATE report_submissions SET status=%s WHERE id=%s',('accepted' if body.action=='accept' else 'needs_revision',body.submission_id))
            c.execute("UPDATE notifications SET read_at=COALESCE(read_at,now()) WHERE report_id=%s AND report_employee_uid=%s AND kind='reportSubmitted'",(report_id,uid))
        notify(c,uid,'reportFeedback',report_id,uid,'Yêu cầu bổ sung báo cáo' if body.action=='revise' else 'Phản hồi báo cáo',task['title'])
    return {'updated':True}


def router_for(require_user):
    router=APIRouter(prefix='/api/reports',tags=['reports'])
    User=Annotated[SimpleNamespace,Depends(require_user)]

    @router.get('/recipients')
    def recipients(user:User):
        person=fresh(user.uid,'director')
        people=active_people()
        return {**org.directory(person.uid,person.claims),'employees':[
            {'uid':p['uid'],'name':p['name'],'store_id':p['claims']['storeId'],'region_id':p['claims']['regionId']}
            for p in people if p['claims']['role']=='employee' and p['claims'].get('storeId')]}

    @router.get('')
    def catalog(user:User,q:Annotated[str,Query(max_length=160)]='',from_date:date|None=None,to_date:date|None=None,
        offset:Annotated[int,Query(ge=0,le=100000)]=0,limit:Annotated[int,Query(ge=1,le=100)]=20):
        person=actor(user)
        clause,params=scope(person)
        if from_date and to_date and from_date>to_date:
            raise HTTPException(422,'Khoảng thời gian chưa hợp lệ.')
        where,values='true',[]
        if person.claims['role']!='director':
            where+=' AND EXISTS(SELECT 1 FROM report_targets t WHERE t.report_id=r.id AND '+clause+')'
            values.extend(params)
        if q.strip():
            where+=' AND r.title ILIKE %s'; values.append('%'+q.strip()+'%')
        for op,value in [('>=',from_date),('<=',to_date)]:
            if value:
                where+=" AND (r.due_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date"+op+'%s'; values.append(value)
        with org.database() as c:
            rows=c.execute('SELECT r.* FROM report_requests r WHERE '+where+' ORDER BY r.created_at DESC,r.id DESC LIMIT %s OFFSET %s',(*values,limit+1,offset)).fetchall()
            for row in rows[:limit]:
                row.pop('input',None)
                row['stats']=stats(c,person,row['id'],row['due_at'])
        return {'role':person.claims['role'],'reports':rows[:limit],'has_more':len(rows)>limit}

    @router.post('',status_code=201)
    def create(body:NewReport,user:User):
        return publish(user,body)

    @router.get('/images/{image_id}')
    def image_file(image_id:str,user:User):
        person=actor(user)
        with org.database() as c:
            image=c.execute('SELECT * FROM report_images WHERE id=%s',(image_id,)).fetchone()
            if not image or (image['submission_id'] is None and image['employee_uid']!=user.uid):
                raise HTTPException(404,'Không tìm thấy ảnh báo cáo.')
            target(c,person,image['report_id'],image['employee_uid'])
            path=image_path(image['storage_key'])
            if not path.is_file():
                raise HTTPException(404,'Ảnh không còn trên máy chủ. Liên hệ quản trị viên.')
        return FileResponse(path,media_type='image/jpeg',headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'})

    @router.get('/{report_id}')
    def show(report_id:str,user:User,q:Annotated[str,Query(max_length=160)]='',store_id:str='',
             status:Literal['all','pending','submitted','needs_revision','accepted','late','overdue']='all',
             offset:Annotated[int,Query(ge=0,le=100000)]=0,limit:Annotated[int,Query(ge=1,le=100)]=50):
        return detail(user,report_id,query=q,store_id=store_id,status=status,offset=offset,limit=limit)

    @router.get('/{report_id}/people/{uid}')
    def employee_report(report_id:str,uid:str,user:User,offset:Annotated[int,Query(ge=0,le=100000)]=0):
        return person_detail(user,report_id,uid,offset=offset)

    @router.patch('/{report_id}/draft')
    def write_draft(report_id:str,body:DraftInput,user:User):
        return save_draft(user,report_id,body)

    @router.post('/{report_id}/edit')
    def edit_report(report_id:str,body:EditInput,user:User):
        return begin_edit(user,report_id,body)

    @router.post('/{report_id}/draft/images/{upload_key}',status_code=201)
    async def upload(report_id:str,upload_key:str,request:Request,user:User):
        if not re.fullmatch(KEY_PATTERN,upload_key):
            raise HTTPException(422,'Mã tải ảnh chưa hợp lệ.')
        person=actor(user)
        if person.claims['role']!='employee':
            raise HTTPException(403,'Chỉ nhân viên được tải ảnh báo cáo.')
        with org.database() as c:
            pending_target(c,person,report_id)
        data=bytearray()
        async for chunk in request.stream():
            if len(data)+len(chunk)>MAX_BYTES:
                raise HTTPException(413,'Mỗi ảnh không được vượt quá 5 MB.')
            data.extend(chunk)
        raw=bytes(data)
        canonical,width,height=await run_in_threadpool(image_data,raw)
        return await run_in_threadpool(store_image,user,report_id,upload_key,raw,canonical,width,height)

    @router.delete('/{report_id}/draft/images/{image_id}')
    def remove_image(report_id:str,image_id:str,user:User):
        return delete_image(user,report_id,image_id)

    @router.post('/{report_id}/submit',status_code=201)
    def send(report_id:str,body:SubmitInput,user:User):
        return submit(user,report_id,body)

    @router.post('/{report_id}/people/{uid}/reviews')
    def feedback(report_id:str,uid:str,body:ReviewInput,user:User):
        return review(user,report_id,uid,body)

    return router
