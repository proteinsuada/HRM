"""Hierarchical monthly revenue targets. Currency values are whole VND."""
from datetime import date, datetime
from types import SimpleNamespace
from typing import Annotated
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, HTTPException, Query
from firebase_admin import auth
from pydantic import BaseModel, ConfigDict, Field

from . import organization as org
from . import sales
from .firebase import firebase_app

MAX_AMOUNT = 1_000_000_000_000_000
MONTH_PATTERN = r'^\d{4}-(0[1-9]|1[0-2])$'


class AmountInput(BaseModel):
    model_config = ConfigDict(extra='forbid')
    month: str = Field(pattern=MONTH_PATTERN)
    amount: int = Field(strict=True, ge=0, le=MAX_AMOUNT)


def month_date(value):
    try:
        return date.fromisoformat(value + '-01')
    except ValueError:
        raise HTTPException(422, 'Tháng không hợp lệ.') from None


def current_month():
    return datetime.now(ZoneInfo('Asia/Ho_Chi_Minh')).date().replace(day=1)


def lock(connection, month, *uids):
    connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', ('kpi:' + month.isoformat(),))
    for uid in sorted(set(uids)):
        connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', (uid,))


def person(uid, role=None):
    try:
        user = auth.get_user(uid, app=firebase_app())
    except (auth.UserNotFoundError, ValueError):
        raise HTTPException(404, 'Không tìm thấy tài khoản được giao KPI.') from None
    if user.disabled or (user.custom_claims or {}).get('active') is not True:
        raise HTTPException(403, 'Tài khoản đã bị khóa hoặc chưa được cấp quyền.')
    claims = org.effective_claims(uid, user.custom_claims or {})
    if role and claims.get('role') != role:
        raise HTTPException(403, 'Vai trò tài khoản không phù hợp với thao tác KPI.')
    return SimpleNamespace(uid=uid, name=user.display_name or user.email or uid, claims=claims)


def eligible_people(role, region_id=None):
    result = {}
    for user in auth.list_users(max_results=1000, app=firebase_app()).iterate_all():
        if user.disabled or (user.custom_claims or {}).get('active') is not True or (user.custom_claims or {}).get('role') != role:
            continue
        try:
            claims = org.effective_claims(user.uid, user.custom_claims or {})
        except HTTPException:
            continue
        if not claims.get('regionId') or (role == 'employee' and not claims.get('storeId')):
            continue
        if region_id and claims['regionId'] != region_id:
            continue
        result[user.uid] = {'uid': user.uid, 'name': user.display_name or user.email or user.uid,
                            'region_id': claims['regionId'], 'region_name': claims.get('regionName', ''),
                            'store_id': claims.get('storeId', ''), 'store_name': claims.get('storeName', ''),
                            'amount': 0, 'allocated': 0, 'available': True}
    return result


def amount_sum(connection, query, params):
    return int(connection.execute(query, params).fetchone()['total'])


def progress(metrics,target):
    return {**metrics,'completion_percent':round(metrics['revenue']*100/target,2) if target else None}


def view(user, month):
    claims = org.effective_claims(user.uid, user.claims)
    role = claims.get('role')
    if role not in ('director', 'regionalManager', 'employee'):
        raise HTTPException(403, 'Bạn không có quyền xem KPI.')
    with org.database() as connection:
        if role == 'director':
            plan = connection.execute('SELECT total FROM kpi_plans WHERE month=%s', (month,)).fetchone()
            rows = connection.execute('''SELECT m.*, COALESCE(sum(e.amount),0) AS allocated FROM kpi_managers m
                LEFT JOIN kpi_employees e ON e.month=m.month AND e.manager_uid=m.manager_uid
                WHERE m.month=%s GROUP BY m.month,m.manager_uid''', (month,)).fetchall()
            people = eligible_people('regionalManager')
            for row in rows:
                entry = people.setdefault(row['manager_uid'], {'uid': row['manager_uid'], 'name': row['manager_name'],
                    'region_id': row['region_id'], 'region_name': row['region_name'], 'store_id': '', 'store_name': '', 'available': False})
                entry['available'] = entry['available'] and entry['region_id'] == row['region_id']
                entry.update(amount=row['amount'], allocated=int(row['allocated']), region_id=row['region_id'], region_name=row['region_name'])
            total = plan['total'] if plan else 0
            allocated = sum(row['amount'] for row in rows)
            exists = plan is not None
            metrics = sales.revenue_metrics(connection,month)
            for entry in people.values():
                entry.update(progress(sales.revenue_metrics(connection,month,region_id=entry['region_id']),entry['amount']))
        elif role == 'regionalManager':
            pool = connection.execute('SELECT * FROM kpi_managers WHERE month=%s AND manager_uid=%s', (month, user.uid)).fetchone()
            rows = connection.execute('SELECT * FROM kpi_employees WHERE month=%s AND manager_uid=%s', (month, user.uid)).fetchall()
            can_assign_region = not pool or pool['region_id'] in claims.get('managedRegionIds', [])
            people = eligible_people('employee', claims.get('regionId')) if claims.get('regionId') and can_assign_region else {}
            for row in rows:
                entry = people.setdefault(row['employee_uid'], {'uid': row['employee_uid'], 'name': row['employee_name'],
                    'region_id': pool['region_id'], 'region_name': pool['region_name'],
                    'store_id': row['store_id'], 'store_name': row['store_name'], 'available': False})
                entry['available'] = entry['available'] and entry['store_id'] == row['store_id']
                entry.update(amount=row['amount'], allocated=0, store_id=row['store_id'], store_name=row['store_name'])
            total = pool['amount'] if pool else 0
            allocated = sum(row['amount'] for row in rows)
            exists = pool is not None
            scope_region = pool['region_id'] if pool else claims.get('regionId')
            metrics = sales.revenue_metrics(connection,month,region_id=scope_region) if scope_region else {'revenue':0,'confirmed_revenue':0,'order_count':0}
            for entry in people.values():
                entry.update(progress(sales.revenue_metrics(connection,month,employee_uid=entry['uid'],store_id=entry['store_id'],region_id=scope_region),entry['amount']))
        else:
            rows = connection.execute('''SELECT e.*,m.manager_name,m.region_name FROM kpi_employees e
                JOIN kpi_managers m ON m.month=e.month AND m.manager_uid=e.manager_uid
                WHERE e.month=%s AND e.employee_uid=%s ORDER BY m.manager_name''', (month, user.uid)).fetchall()
            metrics = progress(sales.revenue_metrics(connection,month,employee_uid=user.uid),sum(row['amount'] for row in rows))
            return {'month': month.strftime('%Y-%m'), 'role': role, 'exists': bool(rows),**metrics,
                    'total': sum(row['amount'] for row in rows), 'allocated': 0, 'remaining': 0, 'recipients': [],
                    'sources': [{'name': row['manager_name'], 'store_name': row['store_name'], 'region_name': row['region_name'], 'amount': row['amount']} for row in rows]}
    return {'month': month.strftime('%Y-%m'), 'role': role, 'exists': exists, 'total': total,
            **progress(metrics,total),
            'allocated': allocated, 'remaining': total - allocated,
            'recipients': sorted(people.values(), key=lambda p: (p['store_name'], p['name'], p['uid'])), 'sources': []}


def set_plan(user, month, amount):
    with org.database() as connection:
        lock(connection, month, user.uid)
        person(user.uid, 'director')
        allocated = amount_sum(connection, 'SELECT COALESCE(sum(amount),0) AS total FROM kpi_managers WHERE month=%s', (month,))
        if amount < allocated:
            raise HTTPException(409, 'KPI tổng không được thấp hơn phần đã giao cho quản lý.')
        connection.execute('''INSERT INTO kpi_plans(month,total,updated_by) VALUES(%s,%s,%s)
            ON CONFLICT(month) DO UPDATE SET total=EXCLUDED.total,updated_by=EXCLUDED.updated_by,updated_at=now()''', (month, amount, user.uid))


def set_manager(user, uid, month, amount):
    with org.database() as connection:
        lock(connection, month, user.uid, uid)
        person(user.uid, 'director')
        plan = connection.execute('SELECT total FROM kpi_plans WHERE month=%s', (month,)).fetchone()
        if not plan:
            raise HTTPException(409, 'Hãy tạo KPI tổng của tháng trước khi phân bổ.')
        allocated = amount_sum(connection, 'SELECT COALESCE(sum(amount),0) AS total FROM kpi_managers WHERE month=%s AND manager_uid<>%s', (month, uid))
        children = amount_sum(connection, 'SELECT COALESCE(sum(amount),0) AS total FROM kpi_employees WHERE month=%s AND manager_uid=%s', (month, uid))
        if amount < children:
            raise HTTPException(409, 'KPI quản lý không được thấp hơn phần đã chia cho nhân viên.')
        if amount + allocated > plan['total']:
            raise HTTPException(409, 'Tổng giao cho quản lý vượt KPI tổng của tháng.')
        if amount == 0:
            connection.execute('DELETE FROM kpi_managers WHERE month=%s AND manager_uid=%s', (month, uid))
            return
        old = connection.execute('SELECT amount,region_id FROM kpi_managers WHERE month=%s AND manager_uid=%s', (month, uid)).fetchone()
        if old and amount <= old['amount']:
            connection.execute('UPDATE kpi_managers SET amount=%s,updated_by=%s,updated_at=now() WHERE month=%s AND manager_uid=%s', (amount, user.uid, month, uid))
            return
        target = person(uid, 'regionalManager')
        if old and old['region_id'] != target.claims.get('regionId'):
            raise HTTPException(409, 'Quản lý đã đổi khu vực. Hãy thu hồi KPI cũ trước khi giao theo khu vực mới.')
        if not target.claims.get('regionId'):
            raise HTTPException(422, 'Quản lý chưa được phân khu vực.')
        org.region(connection, target.claims['regionId'])
        connection.execute('''INSERT INTO kpi_managers(month,manager_uid,manager_name,region_id,region_name,amount,updated_by)
            VALUES(%s,%s,%s,%s,%s,%s,%s) ON CONFLICT(month,manager_uid) DO UPDATE SET
            manager_name=EXCLUDED.manager_name,region_id=EXCLUDED.region_id,region_name=EXCLUDED.region_name,
            amount=EXCLUDED.amount,updated_by=EXCLUDED.updated_by,updated_at=now()''',
            (month, uid, target.name, target.claims['regionId'], target.claims.get('regionName',''), amount, user.uid))


def set_employee(user, uid, month, amount):
    with org.database() as connection:
        lock(connection, month, user.uid, uid)
        manager = person(user.uid, 'regionalManager')
        pool = connection.execute('SELECT * FROM kpi_managers WHERE month=%s AND manager_uid=%s', (month, user.uid)).fetchone()
        if not pool:
            raise HTTPException(409, 'Bạn chưa được giao KPI trong tháng này.')
        allocated = amount_sum(connection, 'SELECT COALESCE(sum(amount),0) AS total FROM kpi_employees WHERE month=%s AND manager_uid=%s AND employee_uid<>%s', (month, user.uid, uid))
        if amount + allocated > pool['amount']:
            raise HTTPException(409, 'Tổng chia cho nhân viên vượt KPI bạn được giao.')
        if amount == 0:
            connection.execute('DELETE FROM kpi_employees WHERE month=%s AND manager_uid=%s AND employee_uid=%s', (month, user.uid, uid))
            return
        old = connection.execute('SELECT amount,store_id FROM kpi_employees WHERE month=%s AND manager_uid=%s AND employee_uid=%s', (month, user.uid, uid)).fetchone()
        if old and amount <= old['amount']:
            connection.execute('UPDATE kpi_employees SET amount=%s,updated_by=%s,updated_at=now() WHERE month=%s AND manager_uid=%s AND employee_uid=%s', (amount, user.uid, month, user.uid, uid))
            return
        target = person(uid, 'employee')
        if old and old['store_id'] != target.claims.get('storeId'):
            raise HTTPException(409, 'Nhân viên đã đổi điểm bán. Hãy thu hồi KPI cũ trước khi giao theo điểm bán mới.')
        if not target.claims.get('storeId'):
            raise HTTPException(422, 'Nhân viên chưa được phân điểm bán.')
        store = org.store(connection, target.claims['storeId'], for_update=True)
        if store['region_id'] != pool['region_id'] or pool['region_id'] not in manager.claims.get('managedRegionIds', []):
            raise HTTPException(403, 'Chỉ được giao KPI cho nhân viên tại điểm bán trong khu vực phụ trách.')
        connection.execute('''INSERT INTO kpi_employees(month,manager_uid,employee_uid,employee_name,store_id,store_name,amount,updated_by)
            VALUES(%s,%s,%s,%s,%s,%s,%s,%s) ON CONFLICT(month,manager_uid,employee_uid) DO UPDATE SET
            employee_name=EXCLUDED.employee_name,store_id=EXCLUDED.store_id,store_name=EXCLUDED.store_name,
            amount=EXCLUDED.amount,updated_by=EXCLUDED.updated_by,updated_at=now()''',
            (month, user.uid, uid, target.name, store['id'], store['name'], amount, user.uid))


def guard_person_change(connection, uid):
    if connection.execute('''SELECT 1 FROM kpi_managers WHERE manager_uid=%s AND month>=%s
        UNION ALL SELECT 1 FROM kpi_employees WHERE employee_uid=%s AND month>=%s LIMIT 1''',
        (uid, current_month(), uid, current_month())).fetchone():
        raise HTTPException(409, 'Tài khoản còn KPI tháng hiện tại hoặc tương lai. Hãy thu hồi phân bổ trước khi đổi phân công hoặc xóa.')


def guard_store_move(connection, store_id):
    if connection.execute('SELECT 1 FROM kpi_employees WHERE store_id=%s AND month>=%s LIMIT 1', (store_id, current_month())).fetchone():
        raise HTTPException(409, 'Điểm bán còn KPI tháng hiện tại hoặc tương lai. Hãy thu hồi phân bổ trước khi chuyển khu vực.')


def router_for(require_user):
    router = APIRouter(prefix='/api/kpi', tags=['Monthly KPI'])

    @router.get('')
    def read_kpi(user: Annotated[SimpleNamespace, Depends(require_user)], month: str = Query(pattern=MONTH_PATTERN)):
        return view(user, month_date(month))

    @router.patch('/plan')
    def write_plan(body: AmountInput, user: Annotated[SimpleNamespace, Depends(require_user)]):
        set_plan(user, month_date(body.month), body.amount)
        return {'saved': True}

    @router.patch('/managers/{uid}')
    def write_manager(uid: str, body: AmountInput, user: Annotated[SimpleNamespace, Depends(require_user)]):
        set_manager(user, uid, month_date(body.month), body.amount)
        return {'saved': True}

    @router.patch('/employees/{uid}')
    def write_employee(uid: str, body: AmountInput, user: Annotated[SimpleNamespace, Depends(require_user)]):
        set_employee(user, uid, month_date(body.month), body.amount)
        return {'saved': True}

    return router
