"""GPS + local 1:1 face attendance for approved staff shifts and manager schedules."""
from datetime import date, datetime, time, timedelta, timezone
import hashlib
import json
import math
import secrets
from types import SimpleNamespace
from typing import Annotated, Literal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import Response
from firebase_admin import auth
from psycopg.types.json import Jsonb
from pydantic import BaseModel, ConfigDict, Field, AwareDatetime

from . import organization as org, face_engine, attendance_management as management
from .firebase import firebase_app

TZ = timezone(timedelta(hours=7))
SHIFTS = {'morning': ('Ca sáng',480,1020), 'afternoon': ('Ca chiều',780,1260)}


def now():
    return datetime.now(timezone.utc)


def json_value(value):
    return json.loads(json.dumps(value, default=lambda x:x.isoformat()))


def person(user, *, employee=False):
    claims = org.effective_claims(user.uid,user.claims)
    if employee and claims.get('role') not in ('employee','regionalManager'):
        raise HTTPException(403,'Chấm công GPS áp dụng cho tài khoản nhân viên hoặc quản lý có phân công hợp lệ.')
    if employee:
        with org.database() as connection:
            assignment = connection.execute("SELECT 1 FROM assignments WHERE uid=%s AND role=%s",(user.uid,claims['role'])).fetchone()
        if not assignment:
            raise HTTPException(403,'Tài khoản chưa được phân vào điểm bán hợp lệ.')
    return SimpleNamespace(uid=user.uid,claims=claims)


def lock(connection, uid):
    connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))',(uid,))


def approved_requests(connection, uid):
    return connection.execute("SELECT * FROM employee_requests WHERE owner_id=%s AND status='approved' ORDER BY reviewed_at,created_at,id",(uid,)).fetchall()


def plan_for(connection, uid, day):
    assignment=connection.execute('SELECT role FROM assignments WHERE uid=%s',(uid,)).fetchone()
    if assignment and assignment['role']=='regionalManager':
        return management.manager_plan(connection,uid,day,TZ,approved_requests(connection,uid),SHIFTS)
    registrations = {}
    changed = None
    leave = False
    for request in approved_requests(connection,uid):
        draft = request['draft']
        if request['kind'] == 'shiftRegistration':
            for entry in draft.get('shift_days',[]):
                if entry['date'] == day.isoformat():
                    registrations[entry['shift_id']] = request['id']
        if request['kind'] == 'shiftChange' and draft['date'] == day.isoformat():
            changed = (draft['shift_id'],request['id'])
        if request['kind'] == 'leave' and draft['date'] <= day.isoformat() <= draft['end_date']:
            leave = True
    if leave:
        return None,'Ngày này đã có đơn nghỉ được duyệt.'
    if not registrations:
        return None,'Chưa có ca đăng ký được duyệt. Hãy đăng ký ca và chờ quản lý duyệt.'
    if changed:
        registrations = {changed[0]:changed[1]}
    if len(registrations) != 1:
        return None,'Có nhiều ca được duyệt khác nhau trong ngày. Vui lòng liên hệ quản lý để đối soát.'
    shift,request_id = next(iter(registrations.items()))
    label,start,end = SHIFTS[shift]
    beginning = datetime.combine(day,time(start//60,start%60),TZ)
    ending = datetime.combine(day,time(end//60,end%60),TZ)
    if ending <= beginning:
        ending += timedelta(days=1)
    return {'work_date':day,'shift_key':shift,'shift_label':label,'starts_at':beginning,
            'ends_at':ending,'source_request_id':request_id},None


def own_record(connection, uid):
    today = now().astimezone(TZ).date()
    candidates = connection.execute('''SELECT * FROM attendance_records WHERE uid=%s AND
        (work_date=%s OR (check_in IS NOT NULL AND check_out IS NULL))
        ORDER BY work_date DESC''',(uid,today)).fetchall()
    corrected = []
    requests = approved_requests(connection,uid)
    if not any(r['work_date']==today for r in candidates):
        plan,_ = plan_for(connection,uid,today)
        if plan and any(r['kind']=='attendanceCorrection' and r['draft']['date']==today.isoformat() for r in requests):
            candidates.append({**plan,'id':None,'uid':uid,'check_in':None,'check_out':None})
    for original in candidates:
        record = dict(original)
        for request in requests:
            draft = request['draft']
            if request['kind']=='attendanceCorrection' and draft['date']==record['work_date'].isoformat():
                for key,minute_key in (('check_in','in_minutes'),('check_out','out_minutes')):
                    minute = draft.get(minute_key)
                    if minute is not None:
                        record[key] = datetime.combine(record['work_date'],time(minute//60,minute%60),TZ)
        corrected.append(record)
    opened = next((r for r in corrected if r['check_in'] and not r['check_out']),None)
    if opened:
        return opened
    return next((r for r in corrected if r['work_date']==today),None)


def face_state(connection, uid):
    rows = connection.execute('''SELECT id,status,review_note,consent_at,reviewed_at FROM face_enrollments
        WHERE uid=%s ORDER BY consent_at DESC,id DESC''',(uid,)).fetchall()
    latest = rows[0] if rows else None
    approved = next((r for r in rows if r['status']=='approved'),None)
    return {'status':latest['status'] if latest else 'missing','latest':latest,
            'approved_id':approved['id'] if approved else None}


def status(connection, user):
    user = person(user,employee=True)
    is_manager=user.claims['role']=='regionalManager'
    locations=management.allowed_locations(connection,user)
    current_store=locations[0] if not is_manager else None
    face = face_state(connection,user.uid)
    record = own_record(connection,user.uid)
    plan,reason = plan_for(connection,user.uid,now().astimezone(TZ).date())
    action = 'in'
    if record and record['check_in']:
        action = None if record['check_out'] else 'out'
        plan = {key:record[key] for key in ('work_date','shift_key','shift_label','starts_at','ends_at','source_request_id')}
        reason = 'Bạn đã hoàn tất chấm công cho ca này.' if action is None else None
        if action == 'out' and not is_manager and record.get('store_id',current_store['id']) != current_store['id']:
            reason = 'Bạn đã chuyển điểm bán khi ca còn mở. Vui lòng gửi đơn bổ sung công để quản lý đối soát.'
        if record.get('subject_role',user.claims['role'])!=user.claims['role']:
            reason='Vai trò đã thay đổi trong ca. Vui lòng gửi đơn bổ sung công để đối soát.'
    elif record and record['check_out']:
        reason = 'Đã có lượt ra ca được bổ sung nhưng thiếu lượt vào. Vui lòng gửi đơn bổ sung vào ca.'
    if not face['approved_id']:
        reason = 'Cần đăng ký khuôn mặt và được '+('giám đốc' if is_manager else 'quản lý')+' xác minh trước khi chấm công.'
    if not any(p['latitude'] is not None and p['longitude'] is not None for p in locations):
        reason = 'Chưa có địa điểm chấm công hợp lệ được cấu hình GPS. Vui lòng liên hệ giám đốc.'
    if plan and not reason:
        stamp = now()
        if action == 'in' and not plan['starts_at']-timedelta(hours=2) <= stamp <= plan['ends_at']:
            reason = 'Chỉ vào ca từ 2 giờ trước giờ bắt đầu đến khi ca kết thúc.'
        if action == 'out' and stamp > plan['ends_at']+timedelta(hours=6):
            reason = 'Đã quá thời gian ra ca. Vui lòng gửi đơn bổ sung công.'
    return {'server_time':now(),'face':face,'store':current_store,'plan':plan,'record':record,
            'action':action if not reason else None,'blocked_reason':reason,
            'is_manager':is_manager,'locations':locations,'approver_label':'giám đốc' if is_manager else 'quản lý'}


class ChallengeInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    purpose: Literal['enroll','in','out']


class GpsSample(BaseModel):
    model_config = ConfigDict(extra='forbid')
    latitude: float = Field(ge=-90,le=90,allow_inf_nan=False,strict=True)
    longitude: float = Field(ge=-180,le=180,allow_inf_nan=False,strict=True)
    accuracy: float = Field(gt=0,le=10000,allow_inf_nan=False,strict=True)
    captured_at: AwareDatetime
    is_mocked: bool = Field(strict=True)


class CompleteInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    challenge_id: str = Field(min_length=1,max_length=64)
    images: list[Annotated[str,Field(min_length=100,max_length=4_194_304)]] = Field(min_length=3,max_length=3)
    gps: GpsSample | None = None
    consent: bool = False
    location_key: str | None = Field(default=None,max_length=170)


class ResolveLocation(BaseModel):
    model_config=ConfigDict(extra='forbid')
    challenge_id:str=Field(min_length=1,max_length=64)
    gps:GpsSample


class FaceReview(BaseModel):
    model_config = ConfigDict(extra='forbid',str_strip_whitespace=True)
    approve: bool = Field(strict=True)
    identity_verified: bool = Field(default=False,strict=True)
    note: str = Field(default='',max_length=500)


def challenge(connection, uid, challenge_id, *, update=False):
    row = connection.execute('SELECT * FROM attendance_challenges WHERE id=%s AND uid=%s'+(' FOR UPDATE' if update else ''),(challenge_id,uid)).fetchone()
    if not row:
        raise HTTPException(404,'Không tìm thấy phiên xác thực.')
    return row


def validate_gps(gps, store, issued_at):
    if gps is None:
        raise HTTPException(422,'Thiếu vị trí GPS hiện tại.')
    if gps.is_mocked:
        raise HTTPException(403,'Phát hiện vị trí giả lập. Hãy tắt ứng dụng giả GPS rồi thử lại.')
    if gps.captured_at < issued_at-timedelta(seconds=5) or not -10 <= (now()-gps.captured_at).total_seconds() <= 30:
        raise HTTPException(422,'Vị trí GPS đã cũ hoặc giờ thiết bị không đúng. Hãy lấy lại vị trí.')
    limit = max(5,min(50,store['attendance_radius_meters']/2))
    if gps.accuracy > limit:
        raise HTTPException(422,f'GPS chưa đủ chính xác ({gps.accuracy:.0f} m). Hãy ra vị trí thoáng và thử lại.')
    lat1,lat2 = math.radians(store['latitude']),math.radians(gps.latitude)
    dlat = lat2-lat1
    dlon = math.radians(gps.longitude-store['longitude'])
    h = math.sin(dlat/2)**2+math.cos(lat1)*math.cos(lat2)*math.sin(dlon/2)**2
    distance = 6371000*2*math.asin(min(1,math.sqrt(h)))
    if distance > store['attendance_radius_meters']:
        raise HTTPException(403,f'Bạn cách điểm bán {distance:.0f} m, ngoài bán kính {store["attendance_radius_meters"]} m.')
    return {'latitude':gps.latitude,'longitude':gps.longitude,'accuracy':gps.accuracy,
            'captured_at':gps.captured_at.isoformat(),'distance_meters':distance,
            'store_latitude':store['latitude'],'store_longitude':store['longitude'],
            'radius_meters':store['attendance_radius_meters']}


def location_snapshot(place):
    return {key:place.get(key) for key in ('key','id','kind','code','name','address','latitude',
            'longitude','attendance_radius_meters','region_id','region_name')}


def matching_locations(connection,user,gps,issued_at,location_key=None):
    places=management.allowed_locations(connection,user)
    if location_key:
        places=[p for p in places if p['key']==location_key]
        if not places:
            raise HTTPException(403,'Địa điểm không thuộc phạm vi được phép chấm công của bạn.')
    ready=[p for p in places if p['latitude'] is not None and p['longitude'] is not None]
    if not ready:
        raise HTTPException(409,'Chưa có địa điểm được cấu hình GPS hợp lệ.')
    found=[]
    errors=[]
    for place in ready:
        try:
            evidence=validate_gps(gps,place,issued_at)
            found.append((place,evidence))
        except HTTPException as error:
            errors.append(error)
    if not found:
        # A common stale/mock/accuracy error is clearer than a generic failure.
        raise errors[0]
    return sorted(found,key=lambda pair:(pair[1]['distance_meters'],pair[0]['key']))


def start_challenge(user, purpose):
    user = person(user,employee=True)
    face_engine.vault()
    with org.database() as connection:
        lock(connection,user.uid)
        recent = connection.execute('''SELECT count(*) AS n,max(issued_at) AS latest FROM attendance_challenges
            WHERE uid=%s AND issued_at>now()-interval '1 hour' ''',(user.uid,)).fetchone()
        if recent['n'] >= 40 or recent['latest'] and (now()-recent['latest']).total_seconds()<2:
            raise HTTPException(429,'Bạn thao tác quá nhanh. Vui lòng chờ rồi thử lại.')
        if purpose == 'enroll':
            if connection.execute("SELECT 1 FROM face_enrollments WHERE uid=%s AND status='pending'",(user.uid,)).fetchone():
                raise HTTPException(409,'Hồ sơ khuôn mặt đang chờ quản lý xác minh.')
            context = {'subject_role':user.claims['role']}
        else:
            current = status(connection,user)
            if current['action'] != purpose:
                raise HTTPException(409,current['blocked_reason'] or 'Trạng thái ca đã thay đổi. Hãy tải lại.')
            context = {'store_id':current['store']['id'] if current['store'] else None,'plan':json_value(current['plan']),
                       'face_id':current['face']['approved_id'],'subject_role':user.claims['role']}
        identifier = uuid4().hex
        poses = ['front','turn',secrets.choice(['front','opposite'])]
        expires = now()+timedelta(minutes=3)
        connection.execute('''INSERT INTO attendance_challenges(id,uid,purpose,poses,context,expires_at)
            VALUES(%s,%s,%s,%s,%s,%s)''',(identifier,user.uid,purpose,Jsonb(poses),Jsonb(context),expires))
        return {'id':identifier,'poses':poses,'expires_at':expires,'purpose':purpose}


def complete(user, body):
    user = person(user,employee=True)
    fingerprint = hashlib.sha256(body.model_dump_json(exclude={'location_key'} if body.location_key is None else None).encode()).hexdigest()
    with org.database() as connection:
        row = challenge(connection,user.uid,body.challenge_id,update=True)
        if row['used_at']:
            if row['result'].get('fingerprint') != fingerprint:
                raise HTTPException(409,'Phiên xác thực đã được sử dụng. Hãy tải lại.')
            return row['result']['response']
        if row['expires_at'] < now() or row['attempts'] >= 3:
            raise HTTPException(409,'Phiên xác thực hết hạn hoặc quá số lần thử. Hãy bắt đầu lại.')
        connection.execute('UPDATE attendance_challenges SET attempts=attempts+1 WHERE id=%s',(row['id'],))
    template = None
    if row['purpose'] == 'enroll':
        if body.consent is not True:
            raise HTTPException(422,'Bạn cần đồng ý đăng ký khuôn mặt để tiếp tục.')
    else:
        with org.database() as connection:
            current = status(connection,user)
            if current['action'] != row['purpose'] or current['face']['approved_id'] != row['context']['face_id']:
                raise HTTPException(409,current['blocked_reason'] or 'Hồ sơ hoặc ca đã thay đổi. Hãy bắt đầu lại.')
            matching_locations(connection,user,body.gps,row['issued_at'],body.location_key)
            enrollment = connection.execute("SELECT * FROM face_enrollments WHERE id=%s AND status='approved'",(row['context']['face_id'],)).fetchone()
            if not enrollment or enrollment['model'] != face_engine.MODEL_ID:
                raise HTTPException(409,'Cần đăng ký lại khuôn mặt trước khi chấm công.')
            template = json.loads(face_engine.decrypt(enrollment['features']))
    capture = face_engine.verify_sequence(body.images,row['poses'],template)
    with org.database() as connection:
        lock(connection,user.uid)
        # Lock account placement and current face version before committing.
        account = auth.get_user(user.uid,app=firebase_app())
        if account.disabled or (account.custom_claims or {}).get('active') is not True:
            raise HTTPException(403,'Tài khoản đã bị khóa.')
        user = person(SimpleNamespace(uid=user.uid,claims=account.custom_claims),employee=True)
        if user.claims['role']=='regionalManager':
            management.management_lock(connection)
        else:
            org.store(connection,user.claims['storeId'],for_update=True)
        final = challenge(connection,user.uid,body.challenge_id,update=True)
        if final['used_at']:
            if final['result'].get('fingerprint') != fingerprint:
                raise HTTPException(409,'Phiên xác thực đã được sử dụng.')
            return final['result']['response']
        if final['expires_at'] < now():
            raise HTTPException(409,'Phiên xác thực đã hết hạn. Hãy bắt đầu lại.')
        if user.claims['role']!=row['context'].get('subject_role','employee'):
            raise HTTPException(409,'Vai trò đã thay đổi. Hãy bắt đầu lại phiên xác thực.')
        if connection.execute('SELECT 1 FROM face_capture_hashes WHERE hash=ANY(%s)',(capture['hashes'],)).fetchone():
            raise HTTPException(409,'Ảnh đã được dùng trước đó. Cần chụp trực tiếp lại bằng camera.')
        if row['purpose'] == 'enroll':
            if connection.execute("SELECT 1 FROM face_enrollments WHERE uid=%s AND status='pending'",(user.uid,)).fetchone():
                raise HTTPException(409,'Hồ sơ đang chờ xác minh.')
            enrollment_id = uuid4().hex
            connection.execute('''INSERT INTO face_enrollments(id,uid,name,features,portrait,model)
                VALUES(%s,%s,%s,%s,%s,%s)''',(enrollment_id,user.uid,account.display_name or user.uid,
                face_engine.encrypt(json.dumps(capture['vectors']).encode()),face_engine.encrypt(capture['portrait']),face_engine.MODEL_ID))
            approver='giám đốc' if user.claims['role']=='regionalManager' else 'quản lý'
            response = {'enrollment_id':enrollment_id,'message':f'Đã gửi khuôn mặt, chờ {approver} xác minh.'}
        else:
            current = status(connection,user)
            if (current['action'] != row['purpose'] or current['face']['approved_id'] != row['context']['face_id']
                or (current['store']['id'] if current['store'] else None) != row['context']['store_id']
                or json_value(current['plan']) != row['context']['plan']):
                raise HTTPException(409,current['blocked_reason'] or 'Ca, điểm bán hoặc hồ sơ đã thay đổi. Hãy bắt đầu lại.')
            selected,evidence=matching_locations(connection,user,body.gps,row['issued_at'],body.location_key)[0]
            if selected['kind']=='store':
                org.store(connection,selected['id'],for_update=True)
                selected,evidence=matching_locations(connection,user,body.gps,row['issued_at'],selected['key'])[0]
            else:
                connection.execute('SELECT id FROM attendance_offices WHERE id=%s FOR UPDATE',(selected['id'],))
            saved_location=location_snapshot(selected)
            stamp = now()
            if row['purpose'] == 'in':
                plan = current['plan']
                record_id = uuid4().hex
                s = selected
                connection.execute('''INSERT INTO attendance_records(id,uid,employee_name,work_date,
                    store_id,store_name,region_id,region_name,shift_key,shift_label,starts_at,ends_at,source_request_id,check_in)
                    VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
                    (record_id,user.uid,account.display_name or user.uid,plan['work_date'],s['key'] if s['kind']=='office' else s['id'],s['name'],user.claims['regionId'],
                     user.claims['regionName'],plan['shift_key'],plan['shift_label'],plan['starts_at'],plan['ends_at'],plan['source_request_id'],stamp))
                connection.execute('UPDATE attendance_records SET subject_role=%s,check_in_location=%s WHERE id=%s',
                    (user.claims['role'],Jsonb(saved_location),record_id))
            else:
                record_id = current['record']['id']
                if stamp < current['record']['check_in']:
                    raise HTTPException(409,'Giờ máy chủ không hợp lệ. Vui lòng liên hệ quản trị viên.')
                if record_id:
                    connection.execute('UPDATE attendance_records SET check_out=%s WHERE id=%s',(stamp,record_id))
                else:
                    record_id = uuid4().hex
                    s,plan = selected,current['plan']
                    connection.execute('''INSERT INTO attendance_records(id,uid,employee_name,work_date,
                        store_id,store_name,region_id,region_name,shift_key,shift_label,starts_at,ends_at,source_request_id,check_in,check_out)
                        VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
                        (record_id,user.uid,account.display_name or user.uid,plan['work_date'],s['key'] if s['kind']=='office' else s['id'],s['name'],user.claims['regionId'],
                         user.claims['regionName'],plan['shift_key'],plan['shift_label'],plan['starts_at'],plan['ends_at'],plan['source_request_id'],current['record']['check_in'],stamp))
                connection.execute('UPDATE attendance_records SET subject_role=%s,check_out_location=%s WHERE id=%s',
                    (user.claims['role'],Jsonb(saved_location),record_id))
            evidence.update(face_id=row['context']['face_id'],face_model=face_engine.MODEL_ID,
                            face_score=capture['score'],photo_hashes=capture['hashes'],location=saved_location,
                            subject_role=user.claims['role'])
            connection.execute('''INSERT INTO attendance_events(id,record_id,challenge_id,action,evidence,recorded_at)
                VALUES(%s,%s,%s,%s,%s,%s)''',(uuid4().hex,record_id,row['id'],row['purpose'],Jsonb(evidence),stamp))
            response = {'record_id':record_id,'recorded_at':stamp.isoformat(),
                        'message':'Đã ghi nhận vào ca.' if row['purpose']=='in' else 'Đã ghi nhận ra ca.'}
        for photo_hash in capture['hashes']:
            connection.execute('INSERT INTO face_capture_hashes(hash,uid) VALUES(%s,%s)',(photo_hash,user.uid))
        connection.execute('UPDATE attendance_challenges SET used_at=now(),result=%s WHERE id=%s',
                           (Jsonb({'fingerprint':fingerprint,'response':response}),row['id']))
        return response


def may_manage(connection, user, uid):
    reviewer = person(user)
    if reviewer.uid == uid:
        return False
    if reviewer.claims.get('role') == 'director' or reviewer.claims.get('admin') is True:
        return True
    assignment = connection.execute('''SELECT s.region_id FROM assignments a JOIN stores s ON s.id=a.store_id
        WHERE a.uid=%s AND a.role='employee' ''',(uid,)).fetchone()
    return bool(assignment and reviewer.claims.get('role')=='regionalManager' and
                assignment['region_id'] in reviewer.claims.get('managedRegionIds',[]))


def month_range(month):
    try:
        first = date.fromisoformat(month+'-01')
        if first.year < 2000 or first.year > 2100:
            raise ValueError()
    except ValueError:
        raise HTTPException(422,'Tháng không hợp lệ.') from None
    end = (first.replace(day=28)+timedelta(days=4)).replace(day=1)
    return first,end


def schedule(connection, uid, first, end):
    rows = []
    day = first
    requests = connection.execute("SELECT * FROM employee_requests WHERE owner_id=%s AND status='pending' AND kind='shiftRegistration'",(uid,)).fetchall()
    while day < end:
        plan,reason = plan_for(connection,uid,day)
        if plan:
            rows.append({**plan,'status':'fixed' if plan['shift_key']=='manager' else 'approved','issue':None})
        for pending in requests:
            for item in pending['draft'].get('shift_days',[]):
                if item['date'] == day.isoformat():
                    label,start,finish = SHIFTS[item['shift_id']]
                    rows.append({'work_date':day,'shift_key':item['shift_id'],'shift_label':label,
                        'starts_at':datetime.combine(day,time(start//60,start%60),TZ),
                        'ends_at':datetime.combine(day,time(finish//60,finish%60),TZ),
                        'source_request_id':pending['id'],'status':'pending','issue':reason})
        day += timedelta(days=1)
    return rows


def timesheets(user, month, employee_uid):
    viewer = person(user)
    first,end = month_range(month)
    with org.database() as connection:
        assignments = connection.execute('''SELECT a.uid,a.role AS subject_role,COALESCE(s.region_id,a.region_id) AS region_id,r.name AS region_name FROM assignments a
            LEFT JOIN stores s ON s.id=a.store_id LEFT JOIN regions r ON r.id=COALESCE(s.region_id,a.region_id)
            WHERE a.role IN ('employee','regionalManager') ORDER BY a.uid''').fetchall()
        allowed = [a for a in assignments if a['uid']==viewer.uid or may_manage(connection,viewer,a['uid'])]
        if viewer.claims.get('role')=='director' or viewer.claims.get('admin') is True:
            known = {a['uid'] for a in allowed}
            for previous in connection.execute('''SELECT DISTINCT ON(uid) uid,region_id,region_name,employee_name
                FROM attendance_records WHERE work_date>=%s AND work_date<%s ORDER BY uid,work_date DESC''',(first,end)):
                if previous['uid'] not in known:
                    allowed.append({**previous,'archived_name':previous['employee_name']})
        if employee_uid and employee_uid not in [a['uid'] for a in allowed]:
            raise HTTPException(403,'Bạn không có quyền xem bảng công này.')
        employees,days = [],[]
        for assignment in allowed:
            uid = assignment['uid']
            try:
                account = auth.get_user(uid,app=firebase_app())
                name = account.display_name or uid
            except auth.UserNotFoundError:
                name = assignment.get('archived_name') or org.employee_code(uid) or uid
            employees.append({'id':uid,'name':name,'region_name':assignment['region_name'] or ''})
            if employee_uid and uid != employee_uid:
                continue
            raw = {r['work_date']:dict(r) for r in connection.execute('''SELECT * FROM attendance_records
                WHERE uid=%s AND work_date>=%s AND work_date<%s''',(uid,first,end))}
            for registered in schedule(connection,uid,first,end):
                if registered['status'] in ('approved','fixed') and registered['starts_at']<=now() and registered['work_date'] not in raw:
                    raw[registered['work_date']] = {**registered,'uid':uid,'check_in':None,'check_out':None}
            for request in approved_requests(connection,uid):
                if request['kind'] != 'attendanceCorrection':
                    continue
                draft = request['draft']
                day = date.fromisoformat(draft['date'])
                if not first <= day < end:
                    continue
                if day not in raw:
                    plan,reason = plan_for(connection,uid,day)
                    raw[day] = {**(plan or {'work_date':day,'starts_at':datetime.combine(day,time(8),TZ),
                        'ends_at':datetime.combine(day,time(17),TZ),'shift_label':'Cần đối soát'}),
                        'uid':uid,'check_in':None,'check_out':None,'issue':reason}
                row = raw[day]
                for key,minute_key in (('check_in','in_minutes'),('check_out','out_minutes')):
                    minute = draft.get(minute_key)
                    if minute is not None:
                        row[key] = datetime.combine(day,time(minute//60,minute%60),TZ)
                row.setdefault('correction_ids',[]).append(request['id'])
            for day,row in raw.items():
                days.append({**row,'employee_id':uid,'employee_name':name,'region_name':assignment['region_name'] or ''})
        return {'server_time':now(),'employees':employees,'days':sorted(days,key=lambda r:(r['work_date'],r['employee_name']),reverse=True)}


def router_for(require_user):
    router = APIRouter(prefix='/api/attendance',tags=['attendance'])
    User = Annotated[SimpleNamespace,Depends(require_user)]

    @router.get('')
    def current(user:User):
        with org.database() as connection:
            return status(connection,user)

    @router.post('/challenges',status_code=201)
    def issue(body:ChallengeInput,user:User):
        return start_challenge(user,body.purpose)

    @router.post('/complete')
    def finish(body:CompleteInput,user:User):
        return complete(user,body)

    @router.post('/resolve-location')
    def resolve(body:ResolveLocation,user:User):
        user=person(user,employee=True)
        with org.database() as connection:
            session=challenge(connection,user.uid,body.challenge_id)
            if session['used_at'] or session['expires_at']<now() or session['purpose']=='enroll':
                raise HTTPException(409,'Phiên chấm công không còn hợp lệ. Hãy bắt đầu lại.')
            matches=matching_locations(connection,user,body.gps,session['issued_at'])
            return {'locations':[{**location_snapshot(place),'distance_meters':evidence['distance_meters']} for place,evidence in matches]}

    @router.get('/schedule')
    def calendar(user:User,month:Annotated[str,Query(pattern=r'^\d{4}-\d{2}$')]):
        first,end = month_range(month)
        user = person(user)
        with org.database() as connection:
            return {'server_time':now(),'shifts':schedule(connection,user.uid,first,end),'is_fixed':user.claims.get('role')=='regionalManager'}

    @router.get('/timesheets')
    def report(user:User,month:Annotated[str,Query(pattern=r'^\d{4}-\d{2}$')],employee_uid:str|None=None):
        return timesheets(user,month,employee_uid)

    @router.get('/faces')
    def faces(user:User):
        viewer = person(user)
        if viewer.claims.get('role') not in ('director','regionalManager') and not viewer.claims.get('admin'):
            raise HTTPException(403,'Bạn không có quyền xác minh khuôn mặt.')
        with org.database() as connection:
            rows = connection.execute('''SELECT f.id,f.uid,f.name,f.status,f.consent_at,f.review_note,
                COALESCE(s.name,'Quản lý khu vực') AS store_name,r.name AS region_name,i.code AS employee_code,a.role
                FROM face_enrollments f JOIN assignments a ON a.uid=f.uid AND a.role IN ('employee','regionalManager')
                LEFT JOIN stores s ON s.id=a.store_id LEFT JOIN regions r ON r.id=COALESCE(s.region_id,a.region_id)
                LEFT JOIN employee_identifiers i ON i.uid=f.uid
                WHERE f.status IN ('pending','approved') ORDER BY f.consent_at DESC''').fetchall()
            return {'faces':[r for r in rows if may_manage(connection,viewer,r['uid'])]}

    @router.get('/faces/{identifier}/portrait')
    def portrait(identifier:str,user:User):
        with org.database() as connection:
            row = connection.execute('SELECT uid,portrait FROM face_enrollments WHERE id=%s',(identifier,)).fetchone()
            if not row or not (row['uid']==user.uid or may_manage(connection,user,row['uid'])):
                raise HTTPException(404,'Không tìm thấy ảnh khuôn mặt trong phạm vi của bạn.')
        return Response(face_engine.decrypt(row['portrait']),media_type='image/jpeg',headers={'Cache-Control':'no-store'})

    @router.post('/faces/{identifier}/review')
    def review(identifier:str,body:FaceReview,user:User):
        with org.database() as connection:
            row = connection.execute('SELECT * FROM face_enrollments WHERE id=%s',(identifier,)).fetchone()
            if not row or not may_manage(connection,user,row['uid']):
                raise HTTPException(403,'Bạn không được xác minh hồ sơ này.')
            lock(connection,row['uid'])
            row = connection.execute('SELECT * FROM face_enrollments WHERE id=%s FOR UPDATE',(identifier,)).fetchone()
            if not may_manage(connection,user,row['uid']):
                raise HTTPException(403,'Phân công nhân viên đã thay đổi. Hãy tải lại.')
            if row['status'] != 'pending':
                raise HTTPException(409,'Hồ sơ đã được xử lý. Hãy tải lại.')
            if body.approve and not body.identity_verified:
                raise HTTPException(422,'Cần đối chiếu danh tính trực tiếp trước khi duyệt.')
            if not body.approve and len(body.note)<5:
                raise HTTPException(422,'Vui lòng nhập lý do từ chối.')
            target = auth.get_user(row['uid'],app=firebase_app())
            if target.disabled or not (target.custom_claims or {}).get('active'):
                raise HTTPException(409,'Tài khoản nhân viên đã bị khóa.')
            if body.approve:
                connection.execute("UPDATE face_enrollments SET status='revoked' WHERE uid=%s AND status='approved'",(row['uid'],))
            connection.execute('''UPDATE face_enrollments SET status=%s,reviewed_at=now(),reviewed_by=%s,review_note=%s WHERE id=%s''',
                ('approved' if body.approve else 'rejected',user.uid,body.note,identifier))
        return {'message':'Đã duyệt khuôn mặt.' if body.approve else 'Đã từ chối hồ sơ.'}

    @router.delete('/faces/{identifier}')
    def revoke(identifier:str,user:User):
        with org.database() as connection:
            row = connection.execute('SELECT uid,status FROM face_enrollments WHERE id=%s',(identifier,)).fetchone()
            if not row or not may_manage(connection,user,row['uid']):
                raise HTTPException(403,'Bạn không được thu hồi hồ sơ này.')
            lock(connection,row['uid'])
            if not may_manage(connection,user,row['uid']):
                raise HTTPException(403,'Phân công nhân viên đã thay đổi. Hãy tải lại.')
            connection.execute("UPDATE face_enrollments SET status='revoked',reviewed_by=%s,reviewed_at=now(),review_note='Yêu cầu đăng ký lại' WHERE id=%s",(user.uid,identifier))
        return {'message':'Đã thu hồi. Nhân viên cần đăng ký và được duyệt lại.'}

    return router
