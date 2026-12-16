"""Company training catalog and attendance restricted to current reporting lines."""
from types import SimpleNamespace
from typing import Annotated
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query
from firebase_admin import auth
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, field_validator, model_validator
from datetime import datetime, timezone
from psycopg.types.json import Jsonb

from . import organization as org
from .firebase import firebase_app

ROLES = ('director', 'regionalManager', 'employee')


class NewCourse(BaseModel):
    model_config = ConfigDict(extra='forbid')
    request_id: str = Field(min_length=16, max_length=80, pattern=r'^[a-zA-Z0-9_-]+$')
    title: str = Field(min_length=3, max_length=160)
    description: str = Field(min_length=1, max_length=8000)
    scheduled_at: AwareDatetime | None = None
    ends_at: AwareDatetime | None = None
    location: str = Field(default='', max_length=240)
    trainer: str = Field(default='', max_length=120)

    @field_validator('title', 'description', 'location', 'trainer', mode='before')
    @classmethod
    def trim(cls, value):
        return value.strip() if isinstance(value, str) else value

    @model_validator(mode='after')
    def valid_end(self):
        if self.ends_at and self.scheduled_at and self.ends_at < self.scheduled_at:
            raise ValueError('End must be after the scheduled start.')
        return self


class CourseEnd(BaseModel):
    model_config = ConfigDict(extra='forbid')
    ends_at: AwareDatetime


class AttendanceInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    attended: bool = Field(strict=True)


def actor(user):
    claims = org.effective_claims(user.uid, user.claims)
    if claims.get('role') not in ROLES:
        raise HTTPException(403, 'Bạn không có quyền truy cập đào tạo.')
    return SimpleNamespace(uid=user.uid, claims=claims)


def fresh_person(uid):
    try:
        user = auth.get_user(uid, app=firebase_app())
    except (auth.UserNotFoundError, ValueError):
        raise HTTPException(404, 'Không tìm thấy tài khoản.') from None
    if user.disabled or (user.custom_claims or {}).get('active') is not True:
        raise HTTPException(403, 'Tài khoản đã bị khóa hoặc chưa được cấp quyền.')
    result = actor(SimpleNamespace(uid=uid, claims=user.custom_claims or {}))
    result.name = user.display_name or user.email or uid
    return result


def active_people():
    result = {}
    for user in auth.list_users(max_results=1000, app=firebase_app()).iterate_all():
        if user.disabled or (user.custom_claims or {}).get('active') is not True:
            continue
        try:
            profile = actor(SimpleNamespace(uid=user.uid, claims=user.custom_claims or {}))
        except HTTPException:
            continue
        claims = profile.claims
        if claims['role'] == 'employee' and (not claims.get('storeId') or not claims.get('regionId')):
            continue
        result[user.uid] = {
            'uid': user.uid, 'name': user.display_name or user.email or user.uid, 'role': claims['role'],
            'region_id': claims.get('regionId', ''), 'region_name': claims.get('regionName', ''),
            'store_id': claims.get('storeId', ''), 'store_name': claims.get('storeName', ''),
        }
    return result


def employee_row(person):
    return {'employee_uid': person['uid'], 'employee_name': person['name'],
            **{key: person[key] for key in ('region_id', 'region_name', 'store_id', 'store_name')},
            'attended': False, 'confirmed_by': None, 'confirmed_by_name': None, 'confirmed_at': None,
            'available': True}


def roster(user, people, saved):
    role = user.claims['role']
    employees = {uid: person for uid, person in people.items() if person['role'] == 'employee'}
    if role == 'employee':
        employees = {uid: p for uid, p in employees.items() if uid == user.uid}
    elif role == 'regionalManager':
        regions = user.claims.get('managedRegionIds', [])
        employees = {uid: p for uid, p in employees.items() if p['region_id'] in regions}
    result = {uid: employee_row(person) for uid, person in employees.items()}
    for row in saved:
        uid = row['employee_uid']
        if uid in result:
            # Current placement controls visibility; confirmation evidence is kept across transfers.
            result[uid].update({key: row[key] for key in ('attended', 'confirmed_by', 'confirmed_by_name', 'confirmed_at')})
        elif role == 'director' and uid not in employees:
            result[uid] = {**row, 'available': False}
        elif role == 'employee' and uid == user.uid:
            result[uid] = {**row, 'available': False}
    return sorted(result.values(), key=lambda p: (p['region_name'], p['store_name'], p['employee_name'], p['employee_uid']))


def stats(rows):
    return {'total': len(rows), 'attended': sum(row['attended'] for row in rows)}


def get_course(connection, course_id):
    row = connection.execute('SELECT * FROM training_courses WHERE id=%s', (course_id,)).fetchone()
    if not row:
        raise HTTPException(404, 'Khóa đào tạo không còn tồn tại.')
    return row


def catalog(user, limit, offset):
    user = actor(user)
    people = active_people() if user.claims['role'] != 'employee' else {}
    if user.claims['role'] == 'employee':
        profile = fresh_person(user.uid)
        people[user.uid] = {'uid': user.uid, 'name': profile.name, 'role': 'employee',
                           **{key: profile.claims.get(claim, '') for key, claim in
                              [('region_id', 'regionId'), ('region_name', 'regionName'), ('store_id', 'storeId'), ('store_name', 'storeName')]}}
    with org.database() as connection:
        courses = connection.execute('SELECT * FROM training_courses ORDER BY created_at DESC,id DESC LIMIT %s OFFSET %s', (limit+1, offset)).fetchall()
        ids = [c['id'] for c in courses[:limit]]
        saved = connection.execute('SELECT * FROM training_attendance WHERE course_id=ANY(%s)', (ids,)).fetchall() if ids else []
    for course in courses[:limit]:
        rows = roster(user, people, [r for r in saved if r['course_id'] == course['id']])
        course['stats'] = stats(rows)
        course['my_attended'] = next((r['attended'] for r in rows if r['employee_uid'] == user.uid), False)
    return {'role': user.claims['role'], 'courses': courses[:limit], 'has_more': len(courses) > limit}


def detail(user, course_id):
    user = actor(user)
    # Employees never enumerate other accounts or receive other employees' attendance.
    if user.claims['role'] == 'employee':
        p = fresh_person(user.uid)
        people = {user.uid: {'uid': user.uid, 'name': p.name, 'role': 'employee',
                            **{k: p.claims.get(v, '') for k, v in [('region_id','regionId'), ('region_name','regionName'), ('store_id','storeId'), ('store_name','storeName')]}}}
    else:
        people = active_people()
    with org.database() as connection:
        course = get_course(connection, course_id)
        if user.claims['role'] == 'employee':
            saved = connection.execute('SELECT * FROM training_attendance WHERE course_id=%s AND employee_uid=%s', (course_id,user.uid)).fetchall()
        else:
            saved = connection.execute('SELECT * FROM training_attendance WHERE course_id=%s', (course_id,)).fetchall()
    rows = roster(user, people, saved)
    return {'role': user.claims['role'], 'course': course, 'attendees': rows, 'stats': stats(rows)}


def create_course(user, body):
    director = fresh_person(user.uid)
    if director.claims['role'] != 'director':
        raise HTTPException(403, 'Chỉ giám đốc được tạo khóa đào tạo.')
    people = active_people()
    course_id = str(uuid4())
    with org.database() as connection:
        # Network retries cannot publish the same form twice.
        connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', ('payroll:training',))
        connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', ('training-create:'+user.uid+':'+body.request_id,))
        existing = connection.execute('SELECT * FROM training_courses WHERE created_by=%s AND request_id=%s', (user.uid, body.request_id)).fetchone()
        if existing:
            if any(existing[key] != getattr(body, key) for key in ('title','description','scheduled_at','ends_at','location','trainer')):
                raise HTTPException(409, 'Lần gửi trước đã tạo khóa học. Hãy quay lại danh sách để kiểm tra trước khi tạo khóa khác.')
            return {'id': existing['id']}
        connection.execute('''INSERT INTO training_courses(id,request_id,title,description,scheduled_at,ends_at,location,trainer,created_by,created_by_name)
            VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
            (course_id,body.request_id,body.title,body.description,body.scheduled_at,body.ends_at,body.location,body.trainer,user.uid,director.name))
        for uid, person in people.items():
            if person['role'] == 'employee':
                connection.execute('''INSERT INTO training_attendance(course_id,employee_uid,employee_name,region_id,region_name,store_id,store_name)
                    VALUES(%s,%s,%s,%s,%s,%s,%s)''',
                    (course_id,uid,person['name'],person['region_id'],person['region_name'],person['store_id'],person['store_name']))
            if uid != user.uid:
                notification_id = str(uuid4())
                connection.execute('INSERT INTO notifications(id,uid,course_id,title,body) VALUES(%s,%s,%s,%s,%s)',
                    (notification_id,uid,course_id,'Khóa đào tạo mới',body.title))
                connection.execute('''INSERT INTO push_deliveries(notification_id,device_id)
                    SELECT %s,id FROM push_devices WHERE uid=%s''', (notification_id,uid))
    return {'id': course_id}


def finish(user, course_id, ends_at):
    with org.database() as connection:
        connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', (user.uid,))
        director = fresh_person(user.uid)
        if director.claims['role'] != 'director':
            raise HTTPException(403,'Chỉ giám đốc được ghi nhận kết thúc khóa đào tạo.')
        connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', ('payroll:training',))
        course = get_course(connection,course_id)
        if ends_at > datetime.now(timezone.utc) or (course['scheduled_at'] and ends_at < course['scheduled_at']):
            raise HTTPException(422,'Thời gian kết thúc phải sau thời gian bắt đầu và không vượt quá hiện tại.')
        if course['ends_at'] is not None:
            if course['ends_at'] != ends_at:
                raise HTTPException(409,'Khóa học đã có thời gian kết thúc. Hãy tải lại dữ liệu.')
            return {'updated':True}
        connection.execute('UPDATE training_courses SET ends_at=%s WHERE id=%s',(ends_at,course_id))
        connection.execute('INSERT INTO payroll_events(event,actor_uid,details) VALUES(%s,%s,%s)',
            ('training_finished',user.uid,Jsonb({'course_id':course_id,'ends_at':ends_at.isoformat()})))
    return {'updated':True}


def confirm(user, course_id, uid, attended):
    with org.database() as connection:
        # Same locks as organization edits/deletion; permissions checked again inside transaction.
        for target in sorted(set([user.uid, uid])):
            connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', (target,))
        manager = fresh_person(user.uid)
        if manager.claims['role'] != 'regionalManager':
            raise HTTPException(403, 'Chỉ quản lý được xác nhận tham gia cho nhân viên của mình.')
        employee = fresh_person(uid)
        if employee.claims['role'] != 'employee' or not employee.claims.get('storeId'):
            raise HTTPException(403, 'Tài khoản này không phải nhân viên tại điểm bán.')
        store = org.store(connection, employee.claims['storeId'], for_update=True)
        if store['region_id'] not in manager.claims.get('managedRegionIds', []):
            raise HTTPException(403, 'Nhân viên không thuộc khu vực bạn quản lý.')
        get_course(connection, course_id)
        old = connection.execute('SELECT attended FROM training_attendance WHERE course_id=%s AND employee_uid=%s FOR UPDATE', (course_id,uid)).fetchone()
        if old and old['attended'] == attended:
            return {'updated': True}
        connection.execute('''INSERT INTO training_attendance(course_id,employee_uid,employee_name,region_id,region_name,store_id,store_name,attended,confirmed_by,confirmed_by_name,confirmed_at)
            VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,now())
            ON CONFLICT(course_id,employee_uid) DO UPDATE SET employee_name=EXCLUDED.employee_name,region_id=EXCLUDED.region_id,
            region_name=EXCLUDED.region_name,store_id=EXCLUDED.store_id,store_name=EXCLUDED.store_name,
            attended=EXCLUDED.attended,confirmed_by=EXCLUDED.confirmed_by,confirmed_by_name=EXCLUDED.confirmed_by_name,confirmed_at=now()''',
            (course_id,uid,employee.name,store['region_id'],store['region_name'],store['id'],store['name'],attended,user.uid,manager.name))
        connection.execute('''INSERT INTO training_attendance_events(course_id,employee_uid,attended,actor_uid,actor_name)
            VALUES(%s,%s,%s,%s,%s)''', (course_id,uid,attended,user.uid,manager.name))
    return {'updated': True}


def router_for(require_user):
    router = APIRouter(prefix='/api/training', tags=['training'])
    User = Annotated[SimpleNamespace, Depends(require_user)]

    @router.get('')
    def list_courses(user: User, limit: Annotated[int, Query(ge=1,le=50)]=20, offset: Annotated[int, Query(ge=0,le=100000)]=0):
        return catalog(user, limit, offset)

    @router.post('', status_code=201)
    def publish(body: NewCourse, user: User):
        return create_course(user, body)

    @router.get('/{course_id}')
    def show(course_id: str, user: User):
        return detail(user, course_id)

    @router.patch('/{course_id}/attendance/{uid}')
    def attendance(course_id: str, uid: str, body: AttendanceInput, user: User):
        return confirm(user, course_id, uid, body.attended)

    @router.post('/{course_id}/finish')
    def finish_course(course_id: str, body: CourseEnd, user: User):
        return finish(user, course_id, body.ends_at)

    return router
