"""Director-managed offices and explicitly approved manager work schedules."""
from datetime import date,datetime,time,timedelta
from types import SimpleNamespace
from typing import Annotated
from uuid import uuid4

from fastapi import APIRouter,Depends,HTTPException,Query
from firebase_admin import auth
import psycopg
from psycopg.types.json import Jsonb
from pydantic import BaseModel,ConfigDict,Field,model_validator

from . import organization as org
from .firebase import firebase_app


def management_lock(connection):
    connection.execute("SELECT pg_advisory_xact_lock(hashtext('hrm-attendance-management'))")


def director(user):
    claims=org.effective_claims(user.uid,user.claims)
    if claims.get('role')!='director' and claims.get('admin') is not True:
        raise HTTPException(403,'Chỉ giám đốc được cấu hình chấm công quản lý.')


def manager(connection,uid):
    row=connection.execute("SELECT uid FROM assignments WHERE uid=%s AND role='regionalManager'",(uid,)).fetchone()
    if not row:
        raise HTTPException(422,'Tài khoản quản lý hoặc phân công khu vực không còn hợp lệ.')


class OfficeInput(BaseModel):
    model_config=ConfigDict(extra='forbid',str_strip_whitespace=True)
    code:str=Field(min_length=2,max_length=30,pattern=r'^[A-Za-z0-9_-]+$')
    name:str=Field(min_length=2,max_length=80)
    address:str=Field(min_length=2,max_length=160)
    latitude:float=Field(ge=-90,le=90,strict=True,allow_inf_nan=False)
    longitude:float=Field(ge=-180,le=180,strict=True,allow_inf_nan=False)
    attendance_radius_meters:int=Field(default=100,ge=1,le=1000,strict=True)
    manager_ids:list[Annotated[str,Field(min_length=1,max_length=128)]]=Field(default_factory=list,max_length=1000)
    enabled:bool=Field(default=True,strict=True)
    expected_revision:int=Field(default=0,ge=0,strict=True)

    @model_validator(mode='after')
    def unique_managers(self):
        if len(self.manager_ids)!=len(set(self.manager_ids)):
            raise ValueError('Duplicate managers')
        return self


Minute=Annotated[int,Field(ge=0,le=1439,strict=True)]


class WeeklySchedule(BaseModel):
    model_config=ConfigDict(extra='forbid',str_strip_whitespace=True)
    effective_from:date
    weekdays:list[Annotated[int,Field(ge=1,le=7,strict=True)]]=Field(min_length=1,max_length=7)
    start_minutes:Minute
    end_minutes:Minute
    label:str=Field(default='Lịch quản lý',min_length=2,max_length=80)
    expected_id:str|None=Field(default=None,max_length=64)

    @model_validator(mode='after')
    def validate_hours(self):
        if self.start_minutes==self.end_minutes or len(self.weekdays)!=len(set(self.weekdays)):
            raise ValueError('Invalid hours or weekdays')
        return self


class DayShift(BaseModel):
    model_config=ConfigDict(extra='forbid',str_strip_whitespace=True)
    work_date:date
    is_day_off:bool=Field(strict=True)
    start_minutes:Minute|None=None
    end_minutes:Minute|None=None
    label:str=Field(default='Ca riêng của quản lý',min_length=2,max_length=80)
    expected_revision:int=Field(default=0,ge=0,strict=True)

    @model_validator(mode='after')
    def validate_hours(self):
        if self.is_day_off:
            if self.start_minutes is not None or self.end_minutes is not None:
                raise ValueError('Day off cannot have hours')
        elif self.start_minutes is None or self.end_minutes is None or self.start_minutes==self.end_minutes:
            raise ValueError('Working day requires hours')
        return self


def office_record(connection,identifier):
    row=connection.execute('SELECT * FROM attendance_offices WHERE id=%s',(identifier,)).fetchone()
    if not row:
        raise HTTPException(404,'Không tìm thấy văn phòng.')
    return {**row,'manager_ids':[r['uid'] for r in connection.execute(
        'SELECT uid FROM attendance_office_grants WHERE office_id=%s ORDER BY uid',(identifier,))]}


def save_office(user,body,identifier=None):
    director(user)
    try:
        with org.database() as connection:
            management_lock(connection)
            for uid in body.manager_ids:
                manager(connection,uid)
            if identifier:
                old=office_record(connection,identifier)
                if old['revision']!=body.expected_revision:
                    raise HTTPException(409,'Văn phòng đã thay đổi. Hãy tải lại trước khi lưu.')
                if old['code']!=body.code.upper():
                    raise HTTPException(409,'Mã văn phòng được giữ nguyên.')
                connection.execute('''UPDATE attendance_offices SET name=%s,address=%s,latitude=%s,longitude=%s,
                    attendance_radius_meters=%s,enabled=%s,revision=revision+1,updated_by=%s,updated_at=now() WHERE id=%s''',
                    (body.name,body.address,body.latitude,body.longitude,body.attendance_radius_meters,body.enabled,user.uid,identifier))
            else:
                if body.expected_revision!=0:
                    raise HTTPException(409,'Thông tin tạo văn phòng không hợp lệ.')
                identifier=body.code.lower()
                connection.execute('''INSERT INTO attendance_offices(id,code,name,address,latitude,longitude,attendance_radius_meters,enabled,updated_by)
                    VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
                    (identifier,body.code.upper(),body.name,body.address,body.latitude,body.longitude,body.attendance_radius_meters,body.enabled,user.uid))
            connection.execute('DELETE FROM attendance_office_grants WHERE office_id=%s',(identifier,))
            for uid in body.manager_ids:
                connection.execute('INSERT INTO attendance_office_grants(office_id,uid) VALUES(%s,%s)',(identifier,uid))
            return office_record(connection,identifier)
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409,'Mã văn phòng đã tồn tại.') from None
    except psycopg.errors.ForeignKeyViolation:
        raise HTTPException(409,'Danh sách quản lý đã thay đổi. Hãy tải lại trước khi cấp quyền văn phòng.') from None


def manager_plan(connection,uid,day,tz,requests,shifts):
    if any(r['kind']=='leave' and r['draft']['date']<=day.isoformat()<=r['draft']['end_date'] for r in requests):
        return None,'Ngày này đã có đơn nghỉ được giám đốc duyệt.'
    override=connection.execute('SELECT * FROM manager_day_shifts WHERE uid=%s AND work_date=%s',(uid,day)).fetchone()
    if override:
        if override['is_day_off']:
            return None,'Giám đốc đã cấu hình ngày nghỉ.'
        selected=override
        source='manager-day:'+override['id']+':'+str(override['revision'])
    else:
        selected=connection.execute('''SELECT * FROM manager_work_schedules WHERE uid=%s AND effective_from<=%s
            ORDER BY effective_from DESC,created_at DESC,id DESC LIMIT 1''',(uid,day)).fetchone()
        if not selected:
            return None,'Giám đốc chưa cấu hình lịch làm việc của quản lý.'
        if day.isoweekday() not in selected['weekdays']:
            return None,'Hôm nay không thuộc lịch làm việc của quản lý.'
        source='manager-week:'+selected['id']
    label,start,end=selected['label'],selected['start_minutes'],selected['end_minutes']
    if not override:
        for request in requests:
            if request['kind']=='shiftChange' and request['draft']['date']==day.isoformat():
                label,start,end=shifts[request['draft']['shift_id']]
                source=request['id']
    beginning=datetime.combine(day,time(start//60,start%60),tz)
    ending=datetime.combine(day,time(end//60,end%60),tz)
    if ending<=beginning:
        ending+=timedelta(days=1)
    return {'work_date':day,'shift_key':'manager','shift_label':label,'starts_at':beginning,
            'ends_at':ending,'source_request_id':source},None


def allowed_locations(connection,user):
    claims=user.claims
    if claims['role']=='employee':
        store=org.store(connection,claims['storeId'])
        return [{**store,'kind':'store','key':'store:'+store['id']}]
    stores=connection.execute('''SELECT s.*,r.name AS region_name FROM stores s LEFT JOIN regions r ON r.id=s.region_id
        WHERE s.region_id=ANY(%s) ORDER BY s.name,s.id''',(claims.get('managedRegionIds',[]),)).fetchall()
    offices=connection.execute('''SELECT o.* FROM attendance_offices o JOIN attendance_office_grants g ON g.office_id=o.id
        WHERE g.uid=%s AND o.enabled ORDER BY o.name,o.id''',(user.uid,)).fetchall()
    return [{**o,'kind':'office','key':'office:'+o['id']} for o in offices]+[
            {**s,'kind':'store','key':'store:'+s['id']} for s in stores]


def router_for(require_user):
    router=APIRouter(prefix='/api/attendance/management',tags=['manager-attendance-settings'])
    User=Annotated[SimpleNamespace,Depends(require_user)]

    @router.get('')
    def listing(user:User):
        director(user)
        with org.database() as connection:
            rows=connection.execute('''SELECT a.uid,r.name AS region_name FROM assignments a
                LEFT JOIN regions r ON r.id=a.region_id WHERE a.role='regionalManager' ORDER BY a.uid''').fetchall()
            managers=[]
            for row in rows:
                try:
                    account=auth.get_user(row['uid'],app=firebase_app())
                except auth.UserNotFoundError:
                    continue
                schedules=connection.execute('''SELECT * FROM manager_work_schedules WHERE uid=%s ORDER BY created_at DESC,id DESC''',(row['uid'],)).fetchall()
                managers.append({**row,'name':account.display_name or row['uid'],'employee_code':org.employee_code(row['uid']),
                    'schedule':schedules[0] if schedules else None,
                    'day_shifts':connection.execute('SELECT * FROM manager_day_shifts WHERE uid=%s ORDER BY work_date DESC',(row['uid'],)).fetchall()})
            offices=[office_record(connection,r['id']) for r in connection.execute('SELECT id FROM attendance_offices ORDER BY name,id').fetchall()]
            from .attendance import now,TZ
            return {'offices':offices,'managers':managers,'today':now().astimezone(TZ).date()}

    @router.post('/offices',status_code=201)
    def create(body:OfficeInput,user:User):
        return save_office(user,body)

    @router.patch('/offices/{identifier}')
    def update(identifier:str,body:OfficeInput,user:User):
        return save_office(user,body,identifier)

    @router.delete('/offices/{identifier}')
    def remove(identifier:str,user:User,revision:Annotated[int,Query(ge=1)]):
        director(user)
        with org.database() as connection:
            management_lock(connection)
            old=office_record(connection,identifier)
            if old['revision']!=revision:
                raise HTTPException(409,'Văn phòng đã thay đổi. Hãy tải lại.')
            connection.execute('DELETE FROM attendance_offices WHERE id=%s',(identifier,))
        return {'deleted':True}

    @router.post('/managers/{uid}/schedule',status_code=201)
    def weekly(uid:str,body:WeeklySchedule,user:User):
        director(user)
        from .attendance import now,TZ
        if body.effective_from<now().astimezone(TZ).date():
            raise HTTPException(422,'Không sửa hồi tố lịch đã qua. Hãy dùng đơn bổ sung công.')
        with org.database() as connection:
            management_lock(connection)
            manager(connection,uid)
            old=connection.execute('SELECT id FROM manager_work_schedules WHERE uid=%s ORDER BY created_at DESC,id DESC LIMIT 1',(uid,)).fetchone()
            if (old['id'] if old else None)!=body.expected_id:
                raise HTTPException(409,'Lịch đã thay đổi. Hãy tải lại trước khi lưu.')
            identifier=uuid4().hex
            return connection.execute('''INSERT INTO manager_work_schedules(id,uid,effective_from,weekdays,start_minutes,end_minutes,label,created_by)
                VALUES(%s,%s,%s,%s,%s,%s,%s,%s) RETURNING *''',
                (identifier,uid,body.effective_from,Jsonb(sorted(body.weekdays)),body.start_minutes,body.end_minutes,body.label,user.uid)).fetchone()

    @router.post('/managers/{uid}/day')
    def individual_day(uid:str,body:DayShift,user:User):
        director(user)
        from .attendance import now,TZ
        if body.work_date<now().astimezone(TZ).date():
            raise HTTPException(422,'Không sửa ca của ngày đã qua. Hãy dùng đơn bổ sung công.')
        with org.database() as connection:
            management_lock(connection)
            manager(connection,uid)
            if connection.execute('SELECT 1 FROM attendance_records WHERE uid=%s AND work_date=%s',(uid,body.work_date)).fetchone():
                raise HTTPException(409,'Ngày này đã có chấm công. Hãy dùng đơn bổ sung công để đối soát.')
            old=connection.execute('SELECT * FROM manager_day_shifts WHERE uid=%s AND work_date=%s',(uid,body.work_date)).fetchone()
            if (old['revision'] if old else 0)!=body.expected_revision:
                raise HTTPException(409,'Ca đã thay đổi. Hãy tải lại.')
            identifier=old['id'] if old else uuid4().hex
            return connection.execute('''INSERT INTO manager_day_shifts(id,uid,work_date,is_day_off,start_minutes,end_minutes,label,updated_by)
                VALUES(%s,%s,%s,%s,%s,%s,%s,%s) ON CONFLICT(uid,work_date) DO UPDATE SET
                is_day_off=EXCLUDED.is_day_off,start_minutes=EXCLUDED.start_minutes,end_minutes=EXCLUDED.end_minutes,
                label=EXCLUDED.label,revision=manager_day_shifts.revision+1,updated_by=EXCLUDED.updated_by,updated_at=now() RETURNING *''',
                (identifier,uid,body.work_date,body.is_day_off,body.start_minutes,body.end_minutes,body.label,user.uid)).fetchone()

    return router
