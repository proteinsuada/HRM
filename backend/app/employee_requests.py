"""Durable request submission/review. Notification recipients are chosen on the server."""
from datetime import date
from types import SimpleNamespace
from typing import Annotated, Literal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query
from firebase_admin import auth
from psycopg.types.json import Jsonb
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from . import organization as org, notifications
from .firebase import firebase_app

Kind = Literal['shiftRegistration','leave','shiftChange','attendanceCorrection','overtime']
Shift = Literal['morning','afternoon']
LABELS = {'shiftRegistration':'Đơn đăng ký ca làm việc', 'leave':'Đơn xin nghỉ',
          'shiftChange':'Đơn đổi ca', 'attendanceCorrection':'Đơn check in/out', 'overtime':'Đơn làm thêm'}
Minute = Annotated[int,Field(strict=True,ge=0,le=1439)]


class ShiftDay(BaseModel):
    model_config = ConfigDict(extra='forbid')
    date: date
    shift_id: Shift


class NewRequest(BaseModel):
    model_config = ConfigDict(extra='forbid')
    submission_key: str = Field(min_length=16,max_length=80,pattern=r'^[a-zA-Z0-9_-]+$')
    kind: Kind
    date: date
    reason: str = Field(min_length=5,max_length=500)
    end_date: date | None = None
    shift_id: Shift | None = None
    correction: Literal['checkIn','checkOut','both'] | None = None
    in_minutes: Minute | None = None
    out_minutes: Minute | None = None
    shift_days: list[ShiftDay] = Field(default_factory=list,max_length=366)

    @field_validator('reason', mode='before')
    @classmethod
    def trim(cls,value):
        return value.strip() if isinstance(value,str) else value

    @model_validator(mode='after')
    def validate_details(self):
        if self.kind == 'shiftRegistration':
            if not self.shift_days or len({d.date for d in self.shift_days}) != len(self.shift_days):
                raise ValueError('Each shift day must be unique and have a shift.')
            self.shift_days.sort(key=lambda d:d.date)
            self.date = self.shift_days[0].date
        elif self.shift_days:
            raise ValueError('Shift days are only allowed for shift registration.')
        if self.kind == 'leave':
            if self.end_date is None or self.end_date < self.date:
                raise ValueError('Invalid leave dates.')
        elif self.end_date is not None:
            raise ValueError('Unexpected end date.')
        if (self.kind == 'shiftChange') != (self.shift_id is not None):
            raise ValueError('Invalid shift selection.')
        if self.kind == 'attendanceCorrection':
            if self.correction is None:
                raise ValueError('Select a correction type.')
        elif self.correction is not None:
            raise ValueError('Unexpected correction type.')
        needs_in = self.kind == 'overtime' or (self.kind == 'attendanceCorrection' and self.correction != 'checkOut')
        needs_out = self.kind == 'overtime' or (self.kind == 'attendanceCorrection' and self.correction != 'checkIn')
        if needs_in != (self.in_minutes is not None) or needs_out != (self.out_minutes is not None):
            raise ValueError('Missing or unexpected time.')
        if needs_in and needs_out and self.out_minutes <= self.in_minutes:
            raise ValueError('End time must follow start time.')
        return self

    def payload(self):
        return self.model_dump(mode='json',exclude={'submission_key'})


class ReviewRequest(BaseModel):
    model_config = ConfigDict(extra='forbid')
    approve: bool = Field(strict=True)
    note: str = Field(default='',max_length=500)

    @field_validator('note', mode='before')
    @classmethod
    def trim(cls,value):
        return value.strip() if isinstance(value,str) else value

    @model_validator(mode='after')
    def rejection_reason(self):
        if not self.approve and len(self.note) < 5:
            raise ValueError('A rejection reason is required.')
        return self


def profile(user):
    claims = org.effective_claims(user.uid,user.claims)
    if claims.get('role') not in ('employee','regionalManager','director'):
        raise HTTPException(403,'Bạn không có quyền sử dụng đơn từ.')
    return SimpleNamespace(uid=user.uid,claims=claims)


def fresh_profile(uid):
    account = auth.get_user(uid,app=firebase_app())
    if account.disabled or (account.custom_claims or {}).get('active') is not True:
        raise HTTPException(403,'Tài khoản đã bị khóa hoặc chưa được cấp quyền.')
    person = profile(SimpleNamespace(uid=uid,claims=account.custom_claims or {}))
    person.name = account.display_name or account.email or uid
    return person


def row_for(connection,request_id,*,lock=False):
    row = connection.execute('SELECT * FROM employee_requests WHERE id=%s'+(' FOR UPDATE' if lock else ''),(request_id,)).fetchone()
    if not row:
        raise HTTPException(404,'Không tìm thấy đơn.')
    return row


def owner_role(row):
    with org.database() as connection:
        current=connection.execute('SELECT role FROM assignments WHERE uid=%s',(row['owner_id'],)).fetchone()
    return 'regionalManager' if current and current['role']=='regionalManager' else row['owner_role']


def may_read(user,row):
    return row['owner_id'] == user.uid or org.can_approve_request(user.claims,user.uid,row['owner_id'],row['region_id'],owner_role(row))


def approvers(owner):
    if owner.claims['role'] not in ('employee','regionalManager'):
        return []
    result = []
    for account in auth.list_users(max_results=1000,app=firebase_app()).iterate_all():
        claims = account.custom_claims or {}
        if owner.claims['role']=='regionalManager':
            if (not account.disabled and claims.get('active') is True and account.uid!=owner.uid
                and (claims.get('role')=='director' or claims.get('admin') is True)):
                result.append(account.uid)
            continue
        if account.disabled or claims.get('active') is not True or claims.get('role') != 'regionalManager':
            continue
        try:
            claims = org.effective_claims(account.uid,claims)
        except HTTPException:
            continue
        if org.can_approve_request(claims,account.uid,owner.uid,owner.claims.get('regionId','')):
            result.append(account.uid)
    return result


def submit(user,body):
    with org.database() as connection:
        connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))',(user.uid,))
        owner = fresh_profile(user.uid)
        if body.kind == 'shiftRegistration' and owner.claims['role'] != 'employee':
            raise HTTPException(403,'Chỉ nhân viên được đăng ký ca làm việc.')
        existing = connection.execute('SELECT * FROM employee_requests WHERE owner_id=%s AND submission_key=%s',
                                      (user.uid,body.submission_key)).fetchone()
        if existing:
            if existing['draft'] != body.payload():
                raise HTTPException(409,'Đơn đã được gửi từ lần trước. Hãy kiểm tra danh sách đơn trước khi tạo đơn khác.')
            return {'request':existing}
        if owner.claims['role'] == 'employee':
            if not owner.claims.get('storeId'):
                raise HTTPException(422,'Nhân viên cần được phân điểm bán trước khi gửi đơn.')
            store = org.store(connection,owner.claims['storeId'],for_update=True)
            owner.claims.update(regionId=store['region_id'],regionName=store['region_name'],storeName=store['name'])
        recipients = approvers(owner)
        request_id = str(uuid4())
        row = connection.execute('''INSERT INTO employee_requests(id,submission_key,owner_id,owner_name,owner_role,
            region_id,region_name,store_id,store_name,kind,draft) VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) RETURNING *''',
            (request_id,body.submission_key,owner.uid,owner.name,owner.claims['role'],
             owner.claims.get('regionId',''),owner.claims.get('regionName',''),owner.claims.get('storeId',''),
             owner.claims.get('storeName',''),body.kind,Jsonb(body.payload()))).fetchone()
        for uid in recipients:
            notifications.create_request_notification(connection,uid,request_id,'Đơn từ mới cần duyệt',
                f'{owner.name} đã gửi {LABELS[body.kind].lower()} • {owner.claims.get("storeName","")}')
    return {'request':row}


def review(user,request_id,body):
    with org.database() as connection:
        owner_id = row_for(connection,request_id)['owner_id']
        # Account role changes share UID locks; a promotion cannot race approval.
        for uid in sorted({user.uid,owner_id}):
            connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))',(uid,))
        reviewer = fresh_profile(user.uid)
        row = row_for(connection,request_id,lock=True)
        if not org.can_approve_request(reviewer.claims,reviewer.uid,row['owner_id'],row['region_id'],owner_role(row)):
            raise HTTPException(403,'Bạn không được duyệt đơn này.')
        if row['status'] != 'pending':
            raise HTTPException(409,'Đơn đã được xử lý trước đó. Vui lòng tải lại danh sách.')
        row = connection.execute('''UPDATE employee_requests SET status=%s,reviewed_by_uid=%s,reviewed_by=%s,
            reviewed_at=now(),review_note=%s WHERE id=%s RETURNING *''',
            ('approved' if body.approve else 'rejected',user.uid,reviewer.name,body.note,request_id)).fetchone()
        connection.execute('UPDATE notifications SET read_at=COALESCE(read_at,now()) WHERE request_id=%s',(request_id,))
        connection.execute('''UPDATE push_deliveries d SET finished=true FROM notifications n
            WHERE d.notification_id=n.id AND n.request_id=%s AND NOT d.finished''',(request_id,))
    return {'request':row}


def router_for(require_user):
    router = APIRouter(prefix='/api/requests',tags=['requests'])
    User = Annotated[SimpleNamespace,Depends(require_user)]

    @router.get('')
    def listing(user:User, approvals:bool=False,limit:Annotated[int,Query(ge=1,le=100)]=100,
                offset:Annotated[int,Query(ge=0,le=100000)]=0):
        person = profile(user)
        params = []
        if not approvals:
            clause = 'owner_id=%s'
            params.append(user.uid)
        elif person.claims['role'] == 'director' or person.claims.get('admin') is True:
            clause = 'true'
        elif person.claims['role'] == 'regionalManager':
            clause = '''region_id=ANY(%s) AND owner_role='employee' AND owner_id<>%s AND NOT EXISTS(
                SELECT 1 FROM assignments a WHERE a.uid=employee_requests.owner_id AND a.role='regionalManager')'''
            params.extend([person.claims.get('managedRegionIds',[]),person.uid])
        else:
            raise HTTPException(403,'Bạn không có quyền xem danh sách duyệt đơn.')
        with org.database() as connection:
            rows = connection.execute('SELECT * FROM employee_requests WHERE '+clause+' ORDER BY created_at DESC,id DESC LIMIT %s OFFSET %s',
                                      (*params,limit+1,offset)).fetchall()
        return {'requests':rows[:limit],'has_more':len(rows)>limit}

    @router.post('',status_code=201)
    def create(body:NewRequest,user:User):
        return submit(user,body)

    @router.get('/{request_id}')
    def detail(request_id:str,user:User):
        person = profile(user)
        with org.database() as connection:
            row = row_for(connection,request_id)
        if not may_read(person,row):
            raise HTTPException(403,'Bạn không có quyền xem đơn này.')
        return {'request':row,'can_review':row['status']=='pending' and org.can_approve_request(person.claims,person.uid,row['owner_id'],row['region_id'],owner_role(row))}

    @router.patch('/{request_id}/review')
    def decide(request_id:str,body:ReviewRequest,user:User):
        return review(user,request_id,body)

    return router
