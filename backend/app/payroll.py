"""Salary = tenure-based base + confirmed sales commission - monthly personal penalty.

Amounts are whole VND; commission is rounded half up separately for each store.
Policies and finalized statements are immutable versions; drafts are recalculated.
"""
import calendar
import hashlib
import json
from datetime import date, datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from types import SimpleNamespace
from typing import Annotated, Literal
from uuid import uuid4
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, HTTPException, Query
from firebase_admin import auth
from psycopg.types.json import Jsonb
from pydantic import Field, model_validator, field_validator

from . import organization as org, sales
from .firebase import firebase_app

VN = ZoneInfo('Asia/Ho_Chi_Minh')
MAX = sales.MAX_AMOUNT


def now():
    return datetime.now(timezone.utc)


class SalaryTier(sales.StrictInput):
    min_months: int = Field(strict=True, ge=0, le=1200)
    amount: int = Field(strict=True, ge=0, le=MAX)


class Rates(sales.StrictInput):
    A: int = Field(strict=True, ge=0, le=10000)
    B: int = Field(strict=True, ge=0, le=10000)
    C: int = Field(strict=True, ge=0, le=10000)


def check_tiers(tiers):
    tiers.sort(key=lambda t:t.min_months)
    if tiers[0].min_months != 0 or len({t.min_months for t in tiers}) != len(tiers):
        raise ValueError('Salary tiers must start at zero and have distinct boundaries.')


class MonthlyPenalty(sales.StrictInput):
    penalty: int = Field(default=0,strict=True,ge=0,le=MAX)
    penalty_reason: str = Field(default='',max_length=500)

    @field_validator('penalty_reason',mode='before')
    @classmethod
    def trim_reason(cls,value):
        return value.strip() if isinstance(value,str) else value

    @model_validator(mode='after')
    def require_reason(self):
        if self.penalty and len(self.penalty_reason)<5:
            raise ValueError('A monthly penalty requires a reason of at least five characters.')
        return self


class PolicyInput(sales.StrictInput):
    month: str = Field(pattern=sales.MONTH_PATTERN)
    expected_version: int = Field(strict=True, ge=0)
    tiers: list[SalaryTier] = Field(min_length=1, max_length=30)
    rates: Rates
    store_grades: dict[str, Literal['A','B','C']] = Field(max_length=10000)
    employees: dict[Annotated[str,Field(min_length=1,max_length=128)],MonthlyPenalty] = Field(max_length=10000)

    @model_validator(mode='after')
    def valid_tiers(self):
        check_tiers(self.tiers)
        return self


class ManagerPolicyInput(sales.StrictInput):
    month: str = Field(pattern=sales.MONTH_PATTERN)
    expected_version: int = Field(strict=True,ge=0)
    tiers: list[SalaryTier] = Field(min_length=1,max_length=30)
    rate_bps: int = Field(strict=True,ge=0,le=10000)
    managers: dict[Annotated[str,Field(min_length=1,max_length=128)],MonthlyPenalty] = Field(max_length=10000)

    @model_validator(mode='after')
    def valid_tiers(self):
        check_tiers(self.tiers)
        return self


class ProfileInput(sales.StrictInput):
    started_on: date
    expected_version: int = Field(strict=True, ge=0)


class CloseInput(sales.StrictInput):
    month: str = Field(pattern=sales.MONTH_PATTERN)
    fingerprint: str = Field(pattern=r'^[0-9a-f]{64}$')


class ReopenInput(sales.Reason):
    month: str = Field(pattern=sales.MONTH_PATTERN)
    statement_id: str = Field(min_length=1,max_length=80)


def person(uid):
    try:
        account = auth.get_user(uid, app=firebase_app())
    except (auth.UserNotFoundError, ValueError):
        raise HTTPException(404,'Không tìm thấy nhân viên.') from None
    claims = org.effective_claims(uid, account.custom_claims or {})
    return SimpleNamespace(uid=uid, name=account.display_name or account.email or uid, claims=claims,
                           disabled=account.disabled)


def actor(user, *, director=False):
    current = person(user.uid)
    if current.disabled or current.claims.get('active') is not True:
        raise HTTPException(403,'Tài khoản chưa được cấp quyền hoặc đã bị khóa.')
    if current.claims.get('role') not in ('employee','regionalManager','director') or (director and current.claims['role']!='director'):
        raise HTTPException(403,'Chỉ giám đốc được thay đổi chính sách lương và thâm niên.')
    return current


def require_target(viewer, target, *, closing=False):
    target_role=target.claims.get('role')
    if target_role not in ('employee','regionalManager'):
        raise HTTPException(422,'Công thức này áp dụng cho nhân viên bán hàng và quản lý khu vực.')
    role = viewer.claims['role']
    if role=='director':
        return
    if target_role=='employee' and role=='regionalManager' and target.claims.get('regionId') in viewer.claims.get('managedRegionIds',[]):
        return
    if not closing and viewer.uid==target.uid:
        return
    raise HTTPException(403,'Nhân viên không thuộc phạm vi bảng lương của bạn.')


def event(c, name, viewer, details):
    c.execute('INSERT INTO payroll_events(event,actor_uid,details) VALUES(%s,%s,%s)',(name,viewer.uid,Jsonb(details)))


def lock_policy(c, month):
    c.execute('SELECT pg_advisory_xact_lock(hashtext(%s))',('payroll-policy:'+month.isoformat(),))


def policy(c, month):
    return c.execute('SELECT * FROM payroll_policies WHERE month=%s ORDER BY version DESC LIMIT 1',(month,)).fetchone()


def manager_policy(c,month):
    return c.execute('SELECT * FROM manager_payroll_policies WHERE month=%s ORDER BY version DESC LIMIT 1',(month,)).fetchone()


def employee_policy_view(row):
    if not row:
        return None
    saved=row['settings']
    return {**row,'requires_review':saved.get('schema_version')!=2,'settings':{
        'tiers':saved['tiers'],'rates':saved['rates'],'store_grades':saved['store_grades'],
        'employees':saved.get('employees',{})}}


def manager_policy_view(row):
    if not row:
        return None
    saved=row['settings']
    # Legacy rates are only a suggestion when every recorded manager had the same rate.
    # Conflicting rates require the director to explicitly choose a common percentage.
    rates={value['rate_bps'] for value in saved['managers'].values() if 'rate_bps' in value}
    common=saved.get('rate_bps',next(iter(rates)) if len(rates)==1 else None)
    penalties={uid:{'penalty':value.get('penalty',0),'penalty_reason':value.get('penalty_reason','')}
               for uid,value in saved['managers'].items()}
    return {**row,'requires_review':saved.get('schema_version')!=2,'settings':{
        'tiers':saved['tiers'],'rate_bps':common,'managers':penalties}}


def people(viewer,roles=('employee',)):
    result=[]
    for account in auth.list_users(max_results=1000,app=firebase_app()).iterate_all():
        if (account.custom_claims or {}).get('role') not in roles:
            continue
        try:
            claims=org.effective_claims(account.uid,account.custom_claims or {})
            target=SimpleNamespace(uid=account.uid,name=account.display_name or account.email or account.uid,claims=claims)
            require_target(viewer,target)
        except HTTPException:
            continue
        result.append(target)
    return sorted(result,key=lambda p:(p.name,p.uid))


def manager_setup(user,month):
    viewer=actor(user,director=True)
    managers=people(viewer,roles=('regionalManager',))
    with org.database() as c:
        current=manager_policy(c,month)
        previous=c.execute('SELECT * FROM manager_payroll_policies WHERE month<%s ORDER BY month DESC,version DESC LIMIT 1',(month,)).fetchone()
        profiles={r['uid']:r for r in c.execute('SELECT * FROM payroll_profiles').fetchall()}
    return {'policy':manager_policy_view(current),'previous_policy':manager_policy_view(previous),'managers':[
        {'uid':p.uid,'name':p.name,'region_name':p.claims.get('regionName',''),
         'started_on':profiles.get(p.uid,{}).get('started_on'),'version':profiles.get(p.uid,{}).get('version',0)} for p in managers]}


def save_manager_policy(user,body):
    month=sales.month_date(body.month)
    actor(user,director=True)
    with org.database() as c:
        for uid in sorted({user.uid,*body.managers}):
            sales.lock_actor(c,uid)
        viewer=actor(user,director=True)
        lock_policy(c,month)
        current=manager_policy(c,month)
        version=current['version'] if current else 0
        if version!=body.expected_version:
            raise HTTPException(409,'Cấu hình lương quản lý đã thay đổi. Hãy tải lại trước khi lưu.')
        for uid in body.managers:
            if person(uid).claims.get('role')!='regionalManager':
                raise HTTPException(422,'Chỉ được cấu hình hệ số và tiền phạt cho tài khoản quản lý.')
        settings={**body.model_dump(exclude={'month','expected_version'}),'schema_version':2}
        row=c.execute('''INSERT INTO manager_payroll_policies(id,month,version,settings,created_by,created_by_name)
            VALUES(%s,%s,%s,%s,%s,%s) RETURNING *''',(str(uuid4()),month,version+1,Jsonb(settings),viewer.uid,viewer.name)).fetchone()
        event(c,'manager_policy_saved',viewer,{'policy_id':row['id'],'month':body.month,'version':row['version'],'manager_uids':sorted(body.managers)})
    return {'policy':row}


def setup(user, month):
    viewer=actor(user,director=True)
    staff=people(viewer)
    with org.database() as c:
        current=policy(c,month)
        previous=c.execute('SELECT * FROM payroll_policies WHERE month<%s ORDER BY month DESC,version DESC LIMIT 1',(month,)).fetchone()
        profiles={p['uid']:p for p in c.execute('SELECT * FROM payroll_profiles').fetchall()}
        stores=c.execute('SELECT s.*,r.name AS region_name FROM stores s LEFT JOIN regions r ON r.id=s.region_id ORDER BY s.name,s.id').fetchall()
    return {'policy':employee_policy_view(current),'previous_policy':employee_policy_view(previous),'defaults':{'penalty':0},'stores':stores,'employees':[
        {'uid':p.uid,'name':p.name,'store_name':p.claims.get('storeName',''),
         'started_on':profiles.get(p.uid,{}).get('started_on'),'version':profiles.get(p.uid,{}).get('version',0)} for p in staff]}


def save_policy(user, body):
    month=sales.month_date(body.month)
    actor(user,director=True)
    with org.database() as c:
        for uid in sorted({user.uid,*body.employees}):
            sales.lock_actor(c,uid)
        viewer=actor(user,director=True)
        lock_policy(c,month)
        old=policy(c,month)
        version=old['version'] if old else 0
        if version!=body.expected_version:
            raise HTTPException(409,'Cấu hình đã thay đổi. Hãy tải lại trước khi lưu.')
        ids={r['id'] for r in c.execute('SELECT id FROM stores').fetchall()}
        if not set(body.store_grades).issubset(ids):
            raise HTTPException(422,'Một điểm bán không còn tồn tại. Hãy tải lại danh sách.')
        for uid in body.employees:
            if person(uid).claims.get('role')!='employee':
                raise HTTPException(422,'Chỉ được nhập tiền phạt nhân viên cho tài khoản nhân viên bán hàng.')
        settings={**body.model_dump(exclude={'month','expected_version'}),'schema_version':2}
        row=c.execute('''INSERT INTO payroll_policies(id,month,version,settings,created_by,created_by_name)
            VALUES(%s,%s,%s,%s,%s,%s) RETURNING *''',(str(uuid4()),month,version+1,Jsonb(settings),viewer.uid,viewer.name)).fetchone()
        event(c,'policy_saved',viewer,{'policy_id':row['id'],'month':body.month,'version':row['version']})
    return {'policy':row}


def save_profile(user, uid, body):
    if body.started_on.year<1900 or body.started_on.year>now().astimezone(VN).year+1:
        raise HTTPException(422,'Ngày bắt đầu làm việc không hợp lệ.')
    with org.database() as c:
        for target_uid in sorted({user.uid,uid}):
            sales.lock_actor(c,target_uid)
        viewer=actor(user,director=True)
        require_target(viewer,person(uid))
        old=c.execute('SELECT * FROM payroll_profiles WHERE uid=%s FOR UPDATE',(uid,)).fetchone()
        version=old['version'] if old else 0
        if version!=body.expected_version:
            raise HTTPException(409,'Ngày vào làm đã thay đổi. Hãy tải lại dữ liệu.')
        c.execute('''INSERT INTO payroll_profiles(uid,started_on,version,updated_by) VALUES(%s,%s,%s,%s)
            ON CONFLICT(uid) DO UPDATE SET started_on=EXCLUDED.started_on,version=EXCLUDED.version,
            updated_by=EXCLUDED.updated_by,updated_at=now()''',(uid,body.started_on,version+1,viewer.uid))
        event(c,'tenure_updated',viewer,{'uid':uid,'started_on':body.started_on.isoformat(),'version':version+1})
    return {'updated':True}


def current_statement(c,month,uid):
    return c.execute('SELECT * FROM payroll_statements WHERE month=%s AND employee_uid=%s AND revoked_at IS NULL',(month,uid)).fetchone()


def saved_result(viewer,saved):
    return {**saved['snapshot'],'status':'closed','statement_id':saved['id'],'statement_version':saved['version'],
            'closed_by_name':saved['closed_by_name'],'closed_at':saved['closed_at'],
            'can_close':False,'can_reopen':viewer.claims['role']=='director'}


def draft(c, target, month):
    if target.claims.get('role')=='regionalManager':
        return manager_draft(c,target,month)
    end=date(month.year,month.month,calendar.monthrange(month.year,month.month)[1])
    result={'month':month.strftime('%Y-%m'),'employee_uid':target.uid,'employee_name':target.name,
            'target_role':'employee','region_name':target.claims.get('regionName',''),
            'region_id':target.claims.get('regionId',''),'store_id':target.claims.get('storeId',''),
            'store_name':target.claims.get('storeName',''),'base_salary':0,'commission':0,'training_deduction':0,
            'employee_penalty':0,'penalty_reason':'','deduction_mode':'manual','calculation_version':2,
            'total':0,'confirmed_revenue':0,'pending_revenue':0,'commission_lines':[],'training_lines':[],
            'errors':[],'status':'draft','as_of':end.isoformat()}
    errors=result['errors']
    profile=c.execute('SELECT * FROM payroll_profiles WHERE uid=%s',(target.uid,)).fetchone()
    config=employee_policy_view(policy(c,month))
    if not profile:
        errors.append('Chưa có ngày bắt đầu làm việc để tính thâm niên.')
    elif profile['started_on']>end:
        errors.append('Nhân viên chưa bắt đầu làm việc trong tháng này.')
    else:
        result.update(started_on=profile['started_on'].isoformat(),profile_version=profile['version'],
            tenure_months=(end.year-profile['started_on'].year)*12+end.month-profile['started_on'].month)
    if not config:
        errors.append('Giám đốc chưa cấu hình chính sách lương cho tháng này.')
        settings=None
    else:
        settings=config['settings']
        result.update(policy_id=config['id'],policy_version=config['version'])
        if config['requires_review']:
            errors.append('Chính sách cũ cần được giám đốc lưu lại để áp dụng tiền phạt riêng từng nhân viên.')
        if 'tenure_months' in result:
            tier=max((t for t in settings['tiers'] if t['min_months']<=result['tenure_months']),key=lambda t:t['min_months'])
            result.update(base_salary=tier['amount'],salary_tier_months=tier['min_months'])
        if target.claims.get('storeId') not in settings['store_grades']:
            errors.append('Điểm bán của nhân viên chưa được phân cấp A/B/C trong tháng này.')
        penalty=settings['employees'].get(target.uid,{'penalty':0,'penalty_reason':''})
        result.update(employee_penalty=penalty['penalty'],penalty_reason=penalty['penalty_reason'])
    orders=c.execute('''SELECT id,store_id,store_name,total,confirmation_id FROM sales_orders
        WHERE employee_uid=%s AND month=%s AND status='active' ORDER BY store_id,id''',(target.uid,month)).fetchall()
    groups={}
    for order in orders:
        if not order['confirmation_id']:
            result['pending_revenue']+=order['total']
            continue
        group=groups.setdefault(order['store_id'],{'store_id':order['store_id'],'store_name':order['store_name'],
            'revenue':0,'order_ids':[],'confirmation_ids':[]})
        group['revenue']+=order['total']
        group['order_ids'].append(order['id'])
        if order['confirmation_id'] not in group['confirmation_ids']:
            group['confirmation_ids'].append(order['confirmation_id'])
    for group in groups.values():
        grade=settings['store_grades'].get(group['store_id']) if settings else None
        rate=settings['rates'][grade] if grade else None
        if settings and not grade:
            errors.append('Chưa phân cấp A/B/C cho điểm bán: '+group['store_name'])
        commission=int((Decimal(group['revenue'])*Decimal(rate or 0)/10000).quantize(Decimal('1'),rounding=ROUND_HALF_UP))
        group.update(grade=grade,rate_bps=rate,commission=commission)
        result['commission_lines'].append(group)
        result['confirmed_revenue']+=group['revenue']
        result['commission']+=commission
    result['total']=result['base_salary']+result['commission']-result['employee_penalty']
    return finish_draft(result,month)


def manager_draft(c,target,month):
    end=date(month.year,month.month,calendar.monthrange(month.year,month.month)[1])
    regions=sorted(set(target.claims.get('managedRegionIds',[])))
    result={'month':month.strftime('%Y-%m'),'employee_uid':target.uid,'employee_name':target.name,
        'target_role':'regionalManager','region_id':target.claims.get('regionId',''),
        'region_name':target.claims.get('regionName',''),'managed_region_ids':regions,
        'store_id':'','store_name':'','base_salary':0,'commission':0,'manager_penalty':0,'penalty_reason':'',
        'training_deduction':0,'training_lines':[],'confirmed_revenue':0,'pending_revenue':0,
        'deduction_mode':'manual','calculation_version':2,'shared_manager_rate':True,
        'commission_lines':[],'errors':[],'status':'draft','as_of':end.isoformat()}
    errors=result['errors']
    if not regions:
        errors.append('Quản lý chưa được phân khu vực phụ trách.')
    profile=c.execute('SELECT * FROM payroll_profiles WHERE uid=%s',(target.uid,)).fetchone()
    config=manager_policy_view(manager_policy(c,month))
    if not profile:
        errors.append('Chưa có ngày bắt đầu làm việc để tính thâm niên quản lý.')
    elif profile['started_on']>end:
        errors.append('Quản lý chưa bắt đầu làm việc trong tháng này.')
    else:
        result.update(started_on=profile['started_on'].isoformat(),profile_version=profile['version'],
            tenure_months=(end.year-profile['started_on'].year)*12+end.month-profile['started_on'].month)
    rate=None
    if not config:
        errors.append('Giám đốc chưa cấu hình lương quản lý cho tháng này.')
    else:
        settings=config['settings']
        result.update(policy_id=config['id'],policy_version=config['version'])
        if config['requires_review']:
            errors.append('Chính sách cũ cần được giám đốc lưu lại với hệ số hoa hồng chung cho quản lý.')
        if 'tenure_months' in result:
            tier=max((t for t in settings['tiers'] if t['min_months']<=result['tenure_months']),key=lambda t:t['min_months'])
            result.update(base_salary=tier['amount'],salary_tier_months=tier['min_months'])
        rate=settings['rate_bps']
        if rate is None:
            errors.append('Giám đốc cần chọn một hệ số hoa hồng chung cho tất cả quản lý.')
        else:
            result['manager_rate_bps']=rate
        penalty=settings['managers'].get(target.uid,{'penalty':0,'penalty_reason':''})
        result.update(manager_penalty=penalty['penalty'],penalty_reason=penalty['penalty_reason'])
    result['managed_store_ids']=[r['id'] for r in c.execute('SELECT id FROM stores WHERE region_id=ANY(%s) ORDER BY id',(regions,)).fetchall()]
    orders=c.execute('''SELECT o.id,o.store_id,o.store_name,o.total,o.confirmation_id
        FROM sales_orders o JOIN stores s ON s.id=o.store_id
        WHERE o.month=%s AND o.status='active' AND s.region_id=ANY(%s) ORDER BY o.store_id,o.id''',(month,regions)).fetchall()
    groups={}
    for order in orders:
        if not order['confirmation_id']:
            result['pending_revenue']+=order['total']
            continue
        group=groups.setdefault(order['store_id'],{'store_id':order['store_id'],'store_name':order['store_name'],
            'revenue':0,'order_ids':[],'confirmation_ids':[]})
        group['revenue']+=order['total']
        group['order_ids'].append(order['id'])
        if order['confirmation_id'] not in group['confirmation_ids']:
            group['confirmation_ids'].append(order['confirmation_id'])
    result['commission_lines']=list(groups.values())
    result['confirmed_revenue']=sum(line['revenue'] for line in groups.values())
    # One manager rate applies to total regional revenue; round only once after summing stores.
    result['commission']=int((Decimal(result['confirmed_revenue'])*(rate or 0)/10000).quantize(Decimal('1'),rounding=ROUND_HALF_UP))
    result['total']=result['base_salary']+result['commission']-result['manager_penalty']
    return finish_draft(result,month)


def finish_draft(result,month):
    errors=result['errors']
    if result['pending_revenue']:
        errors.append('Còn doanh thu chưa chốt. Hãy kiểm tra và chốt hoặc hủy các đơn còn chờ trước khi chốt lương.')
    if month>=now().astimezone(VN).date().replace(day=1):
        errors.append('Bảng lương đang tạm tính. Có thể chốt sau khi tháng kết thúc.')
    if result['total']<0:
        errors.append('Khoản giảm trừ vượt tổng lương và hoa hồng. Cần kiểm tra lại cấu hình.')
    result['fingerprint']=hashlib.sha256(json.dumps(result,sort_keys=True,ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
    return result


def result_for(c, viewer, target, month):
    saved=current_statement(c,month,target.uid)
    if saved:
        return saved_result(viewer,saved)
    result=draft(c,target,month)
    may_close=viewer.claims['role']=='director' or (viewer.claims['role']=='regionalManager' and target.claims['role']=='employee')
    return {**result,'can_close':not result['errors'] and may_close,'can_reopen':False}


def detail(user, uid, month):
    viewer=actor(user)
    with org.database() as c:
        saved=current_statement(c,month,uid)
        if saved and (viewer.claims['role']=='director' or viewer.uid==uid):
            return {'role':viewer.claims['role'],'statement':saved_result(viewer,saved)}
        target=person(uid)
        require_target(viewer,target)
        result=result_for(c,viewer,target,month)
    return {'role':viewer.claims['role'],'statement':result}


def listing(user,month):
    viewer=actor(user)
    if viewer.claims['role']=='employee':
        staff=[viewer]
    elif viewer.claims['role']=='regionalManager':
        staff=[viewer,*people(viewer)]
    else:
        staff=people(viewer,roles=('employee','regionalManager'))
    with org.database() as c:
        rows=[result_for(c,viewer,p,month) for p in staff]
        if viewer.claims['role']=='director':
            known={p.uid for p in staff}
            for saved in c.execute('SELECT * FROM payroll_statements WHERE month=%s AND revoked_at IS NULL',(month,)).fetchall():
                if saved['employee_uid'] not in known:
                    rows.append(saved_result(viewer,saved))
    return {'role':viewer.claims['role'],'month':month.strftime('%Y-%m'),'statements':rows}


def close(user,uid,body):
    month=sales.month_date(body.month)
    with org.database() as c:
        for target_uid in sorted({user.uid,uid}):
            sales.lock_actor(c,target_uid)
        viewer=actor(user)
        target=person(uid)
        require_target(viewer,target,closing=True)
        lock_policy(c,month)
        is_manager=target.claims.get('role')=='regionalManager'
        regions=sorted(set(target.claims.get('managedRegionIds',[]))) if is_manager else []
        if is_manager:
            ids={r['id'] for r in c.execute('SELECT id FROM stores WHERE region_id=ANY(%s)',(regions,)).fetchall()}
        else:
            ids={r['store_id'] for r in c.execute('SELECT DISTINCT store_id FROM sales_orders WHERE employee_uid=%s AND month=%s',(uid,month)).fetchall()}
        if target.claims.get('storeId'):
            ids.add(target.claims['storeId'])
        for store_id in sorted(ids):
            org.store(c,store_id,for_update=True)
            sales.period_for(c,month,store_id,lock=True)
        if is_manager:
            # Stores are locked first, matching organization edits. Region locks prevent new
            # memberships during aggregation; abort if membership changed while obtaining locks.
            c.execute('SELECT id FROM regions WHERE id=ANY(%s) ORDER BY id FOR UPDATE',(regions,)).fetchall()
            current_ids={r['id'] for r in c.execute('SELECT id FROM stores WHERE region_id=ANY(%s)',(regions,)).fetchall()}
            if current_ids!=ids:
                raise HTTPException(409,'Danh sách điểm bán trong khu vực vừa thay đổi. Hãy tải lại trước khi chốt lương quản lý.')
        # A store may have moved regions while we waited for its lock.
        target=person(uid)
        require_target(viewer,target,closing=True)
        if current_statement(c,month,uid):
            raise HTTPException(409,'Bảng lương đã được chốt. Hãy tải lại dữ liệu.')
        result=draft(c,target,month)
        if result['fingerprint']!=body.fingerprint:
            raise HTTPException(409,'Dữ liệu tính lương đã thay đổi. Hãy tải lại và kiểm tra trước khi chốt.')
        if result['errors']:
            raise HTTPException(409,result['errors'][0])
        version=c.execute('SELECT COALESCE(max(version),0)+1 AS v FROM payroll_statements WHERE month=%s AND employee_uid=%s',(month,uid)).fetchone()['v']
        statement_id=str(uuid4())
        c.execute('''INSERT INTO payroll_statements(id,month,employee_uid,version,snapshot,closed_by,closed_by_name)
            VALUES(%s,%s,%s,%s,%s,%s,%s)''',(statement_id,month,uid,version,Jsonb(result),viewer.uid,viewer.name))
        event(c,'salary_closed',viewer,{'statement_id':statement_id,'uid':uid,'month':body.month,'total':result['total']})
    return {'closed':True,'id':statement_id}


def reopen(user,uid,body):
    month=sales.month_date(body.month)
    with org.database() as c:
        for target_uid in sorted({user.uid,uid}):
            sales.lock_actor(c,target_uid)
        viewer=actor(user,director=True)
        lock_policy(c,month)
        saved=current_statement(c,month,uid)
        if not saved or saved['id']!=body.statement_id:
            raise HTTPException(409,'Bảng lương đã thay đổi hoặc chưa chốt. Hãy tải lại.')
        c.execute('UPDATE payroll_statements SET revoked_at=now(),revoked_by=%s,revoke_reason=%s WHERE id=%s',(viewer.uid,body.reason,saved['id']))
        event(c,'salary_reopened',viewer,{'statement_id':saved['id'],'reason':body.reason,'uid':uid})
    return {'reopened':True}


def router_for(require_user):
    router=APIRouter(prefix='/api/payroll',tags=['payroll'])
    User=Annotated[SimpleNamespace,Depends(require_user)]
    Month=Annotated[str,Query(pattern=sales.MONTH_PATTERN)]

    @router.get('/settings')
    def settings(user:User,month:Month):
        return setup(user,sales.month_date(month))

    @router.get('/manager-settings')
    def manager_settings(user:User,month:Month):
        return manager_setup(user,sales.month_date(month))

    @router.post('/manager-settings')
    def write_manager_settings(body:ManagerPolicyInput,user:User):
        return save_manager_policy(user,body)

    @router.post('/settings')
    def write_settings(body:PolicyInput,user:User):
        return save_policy(user,body)

    @router.patch('/profiles/{uid}')
    def write_profile(uid:str,body:ProfileInput,user:User):
        return save_profile(user,uid,body)

    @router.get('')
    def overview(user:User,month:Month):
        return listing(user,sales.month_date(month))

    @router.get('/employees/{uid}')
    def employee(uid:str,user:User,month:Month):
        return detail(user,uid,sales.month_date(month))

    @router.post('/employees/{uid}/close')
    def close_salary(uid:str,body:CloseInput,user:User):
        return close(user,uid,body)

    @router.post('/employees/{uid}/reopen')
    def reopen_salary(uid:str,body:ReopenInput,user:User):
        return reopen(user,uid,body)

    return router
