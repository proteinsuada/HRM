"""Authoritative product prices, store sales and confirmed revenue inputs for payroll."""
from datetime import date, datetime
from types import SimpleNamespace
from typing import Annotated
from uuid import uuid4
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, HTTPException, Query
from firebase_admin import auth
from psycopg.errors import UniqueViolation
from psycopg.types.json import Jsonb
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from . import organization as org
from .firebase import firebase_app

MAX_AMOUNT = 1_000_000_000_000_000
MONTH_PATTERN = r'^\d{4}-(0[1-9]|1[0-2])$'


def today():
    return datetime.now(ZoneInfo('Asia/Ho_Chi_Minh')).date()


def month_date(value):
    try:
        return date.fromisoformat(value+'-01')
    except ValueError:
        raise HTTPException(422,'Tháng không hợp lệ.') from None


class StrictInput(BaseModel):
    model_config = ConfigDict(extra='forbid')


class ProductFields(StrictInput):
    name: str = Field(min_length=2,max_length=160)
    price: int = Field(strict=True,ge=1,le=MAX_AMOUNT)
    active: bool = Field(default=True,strict=True)

    @field_validator('name',mode='before')
    @classmethod
    def trim_name(cls,v):
        return v.strip() if isinstance(v,str) else v


class NewProduct(ProductFields):
    code: str = Field(min_length=2,max_length=40,pattern=r'^[A-Z0-9][A-Z0-9._-]*$')

    @field_validator('code',mode='before')
    @classmethod
    def code_upper(cls,v):
        return v.strip().upper() if isinstance(v,str) else v


class EditProduct(ProductFields):
    version: int = Field(strict=True,ge=1)


class SaleLine(StrictInput):
    product_id: str = Field(min_length=1,max_length=80)
    product_version: int = Field(strict=True,ge=1)
    quantity: int = Field(strict=True,ge=1,le=100000)


class NewSale(StrictInput):
    submission_key: str = Field(min_length=16,max_length=80,pattern=r'^[a-zA-Z0-9_-]+$')
    sold_on: date
    invoice_code: str = Field(default='',max_length=80)
    lines: list[SaleLine] = Field(min_length=1,max_length=100)

    @field_validator('invoice_code',mode='before')
    @classmethod
    def normalize_invoice(cls,v):
        return v.strip().upper() if isinstance(v,str) else v

    @model_validator(mode='after')
    def unique_lines(self):
        if len({line.product_id for line in self.lines}) != len(self.lines):
            raise ValueError('Product appears twice.')
        self.lines.sort(key=lambda line:line.product_id)
        return self


class Reason(StrictInput):
    reason: str = Field(min_length=5,max_length=500)

    @field_validator('reason',mode='before')
    @classmethod
    def trim_reason(cls,v):
        return v.strip() if isinstance(v,str) else v


class Confirmation(StrictInput):
    month: str = Field(pattern=MONTH_PATTERN)
    expected_revision: int = Field(strict=True,ge=0)
    note: str = Field(default='',max_length=500)


class OrderConfirmation(StrictInput):
    note: str = Field(default='',max_length=500)


class Reopen(Reason):
    month: str = Field(pattern=MONTH_PATTERN)
    expected_revision: int = Field(strict=True,ge=0)


def actor(user):
    claims = org.effective_claims(user.uid,user.claims)
    if claims.get('role') not in ('director','regionalManager','employee'):
        raise HTTPException(403,'Bạn không có quyền sử dụng doanh thu bán hàng.')
    return SimpleNamespace(uid=user.uid,claims=claims)


def fresh(uid,role=None):
    account = auth.get_user(uid,app=firebase_app())
    if account.disabled or (account.custom_claims or {}).get('active') is not True:
        raise HTTPException(403,'Tài khoản đã bị khóa hoặc chưa được cấp quyền.')
    person = actor(SimpleNamespace(uid=uid,claims=account.custom_claims or {}))
    if role and person.claims['role'] != role:
        raise HTTPException(403,'Vai trò tài khoản không được thực hiện thao tác này.')
    person.name = account.display_name or account.email or uid
    return person


def lock_actor(c,uid):
    c.execute('SELECT pg_advisory_xact_lock(hashtext(%s))',(uid,))


def audit(c,event,entity,person,details):
    c.execute('INSERT INTO sales_audit_events(event,entity_id,actor_uid,actor_name,details) VALUES(%s,%s,%s,%s,%s)',
              (event,entity,person.uid,person.name,Jsonb(details)))


def store_access(c,person,store_id,*,lock=False):
    store = org.store(c,store_id,for_update=lock)
    if person.claims['role']=='director' or (person.claims['role']=='regionalManager' and store['region_id'] in person.claims.get('managedRegionIds',[])):
        return store
    raise HTTPException(403,'Điểm bán không thuộc phạm vi bạn quản lý.')


def period_for(c,month,store_id,*,lock=False):
    if lock:
        c.execute('INSERT INTO sales_periods(month,store_id) VALUES(%s,%s) ON CONFLICT DO NOTHING',(month,store_id))
    return c.execute('SELECT * FROM sales_periods WHERE month=%s AND store_id=%s'+(' FOR UPDATE' if lock else ''),
                     (month,store_id)).fetchone() or {'month':month,'store_id':store_id,'status':'open','revision':0,'close_version':0,'current_close_id':None}


def product(c,product_id,*,lock=False):
    row = c.execute('SELECT * FROM products WHERE id=%s'+(' FOR UPDATE' if lock else ''),(product_id,)).fetchone()
    if not row:
        raise HTTPException(404,'Không tìm thấy sản phẩm.')
    return row


def save_product(user,body,product_id=None):
    try:
        with org.database() as c:
            lock_actor(c,user.uid)
            director = fresh(user.uid,'director')
            if product_id:
                old = product(c,product_id,lock=True)
                if old['version'] != body.version:
                    raise HTTPException(409,'Sản phẩm đã thay đổi. Hãy tải lại trước khi sửa.')
                row = c.execute('''UPDATE products SET name=%s,price=%s,active=%s,version=version+1,updated_by=%s,
                    updated_at=now() WHERE id=%s RETURNING *''',(body.name,body.price,body.active,user.uid,product_id)).fetchone()
            else:
                product_id = str(uuid4())
                row = c.execute('INSERT INTO products(id,code,name,price,active,updated_by) VALUES(%s,%s,%s,%s,%s,%s) RETURNING *',
                                (product_id,body.code,body.name,body.price,body.active,user.uid)).fetchone()
            audit(c,'product_updated' if product_id and isinstance(body,EditProduct) else 'product_created',product_id,director,
                  {k:row[k] for k in ('code','name','price','active','version')})
    except UniqueViolation:
        raise HTTPException(409,'Mã sản phẩm đã tồn tại.') from None
    return {'product':row}


def order_scope(person,alias='o'):
    role = person.claims['role']
    if role=='director':
        return 'true',[]
    if role=='employee':
        return alias+'.employee_uid=%s',[person.uid]
    return 's.region_id=ANY(%s)',[person.claims.get('managedRegionIds',[])]


def get_order(c,order_id):
    row = c.execute('SELECT * FROM sales_orders WHERE id=%s',(order_id,)).fetchone()
    if not row:
        raise HTTPException(404,'Không tìm thấy đơn bán hàng.')
    return row


def order_detail(user,order_id):
    person = actor(user)
    with org.database() as c:
        row = get_order(c,order_id)
        if person.claims['role']!='employee' or row['employee_uid']!=person.uid:
            store_access(c,person,row['store_id'])
        lines = c.execute('SELECT * FROM sales_order_lines WHERE order_id=%s ORDER BY product_code',(order_id,)).fetchall()
        confirmation = c.execute('SELECT confirmed_by_name,confirmed_at,version FROM revenue_closures WHERE id=%s',
                                  (row['confirmation_id'],)).fetchone() if row['confirmation_id'] else None
        row.update(confirmed_by_name=confirmation['confirmed_by_name'] if confirmation else None,
                   confirmed_at=confirmation['confirmed_at'] if confirmation else None)
    pending = row['status']=='active' and row['confirmation_id'] is None
    return {'order':row,'lines':lines,'can_cancel':pending,
            'can_confirm':pending and person.claims['role']=='regionalManager',
            'can_reopen':row['status']=='active' and row['confirmation_id'] is not None and person.claims['role']=='director'}


def create_order(user,body):
    with org.database() as c:
        lock_actor(c,user.uid)
        employee = fresh(user.uid,'employee')
        existing = c.execute('SELECT * FROM sales_orders WHERE employee_uid=%s AND submission_key=%s',
                             (user.uid,body.submission_key)).fetchone()
        payload = body.model_dump(mode='json',exclude={'submission_key'})
        if existing:
            if existing['input'] != payload:
                raise HTTPException(409,'Đơn đã được ghi nhận từ lần gửi trước. Hãy kiểm tra lịch sử trước khi tạo đơn khác.')
            return {'id':existing['id']}
        if body.sold_on > today() or body.sold_on.year < 2000:
            raise HTTPException(422,'Ngày bán phải từ năm 2000 đến hôm nay.')
        if not employee.claims.get('storeId'):
            raise HTTPException(422,'Nhân viên cần được phân điểm bán trước khi lập đơn.')
        store = org.store(c,employee.claims['storeId'],for_update=True)
        if not store['region_id']:
            raise HTTPException(422,'Điểm bán chưa được phân khu vực.')
        month = body.sold_on.replace(day=1)
        period_for(c,month,store['id'],lock=True)
        if body.invoice_code and c.execute("SELECT 1 FROM sales_orders WHERE store_id=%s AND invoice_code=%s AND status='active'",
                                          (store['id'],body.invoice_code)).fetchone():
            raise HTTPException(409,'Mã hóa đơn đã được ghi nhận tại điểm bán này.')
        lines,total = [],0
        for entry in body.lines:
            current = product(c,entry.product_id,lock=True)
            if not current['active'] or current['version']!=entry.product_version:
                raise HTTPException(409,'Giá hoặc trạng thái sản phẩm đã thay đổi. Hãy chọn lại sản phẩm để cập nhật đơn giá.')
            amount = current['price']*entry.quantity
            total += amount
            if total > MAX_AMOUNT:
                raise HTTPException(422,'Tổng tiền đơn vượt giới hạn cho phép.')
            lines.append((current,entry.quantity,amount))
        order_id = str(uuid4())
        code = 'BH-'+body.sold_on.strftime('%Y%m%d')+'-'+uuid4().hex[:12].upper()
        c.execute('''INSERT INTO sales_orders(id,code,submission_key,input,invoice_code,sold_on,month,store_id,store_name,
            region_id,region_name,employee_uid,employee_name,total) VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
            (order_id,code,body.submission_key,Jsonb(payload),body.invoice_code,body.sold_on,month,store['id'],store['name'],
             store['region_id'],store['region_name'],user.uid,employee.name,total))
        for current,qty,amount in lines:
            c.execute('''INSERT INTO sales_order_lines(order_id,product_id,product_code,product_name,product_version,unit_price,quantity,total)
                VALUES(%s,%s,%s,%s,%s,%s,%s,%s)''',(order_id,current['id'],current['code'],current['name'],current['version'],current['price'],qty,amount))
        c.execute('UPDATE sales_periods SET revision=revision+1 WHERE month=%s AND store_id=%s',(month,store['id']))
        audit(c,'sale_created',order_id,employee,{'total':total,'store_id':store['id'],'month':month.isoformat()})
    return {'id':order_id}


def cancel_order(user,order_id,body):
    with org.database() as c:
        lock_actor(c,user.uid)
        person = fresh(user.uid)
        row = get_order(c,order_id)
        store = org.store(c,row['store_id'],for_update=True)
        if row['employee_uid']!=person.uid or person.claims['role']!='employee':
            store_access(c,person,store['id'])
        period_for(c,row['month'],store['id'],lock=True)
        row = get_order(c,order_id)
        if row['confirmation_id'] is not None:
            raise HTTPException(409,'Đơn đã được chốt doanh thu. Liên hệ giám đốc nếu cần bỏ xác nhận để điều chỉnh.')
        if row['status']!='active':
            raise HTTPException(409,'Đơn đã được hủy trước đó.')
        c.execute("UPDATE sales_orders SET status='cancelled',cancelled_by=%s,cancelled_at=now(),cancel_reason=%s WHERE id=%s",
                  (user.uid,body.reason,order_id))
        c.execute('UPDATE sales_periods SET revision=revision+1 WHERE month=%s AND store_id=%s',(row['month'],store['id']))
        audit(c,'sale_cancelled',order_id,person,{'reason':body.reason,'total':row['total']})
    return {'updated':True}


def revenue_metrics(c,month,*,employee_uid=None,region_id=None,store_id=None):
    conditions,params = ["o.month=%s","o.status='active'"],[month]
    for key,value in [('employee_uid',employee_uid),('region_id',region_id),('store_id',store_id)]:
        if value is not None:
            conditions.append('o.'+key+'=%s')
            params.append(value)
    row = c.execute('''SELECT COALESCE(sum(o.total),0) AS revenue,
        COALESCE(sum(CASE WHEN o.confirmation_id IS NOT NULL THEN o.total ELSE 0 END),0) AS confirmed_revenue,
        count(*) AS order_count,
        count(*) FILTER (WHERE o.confirmation_id IS NOT NULL) AS confirmed_order_count,
        count(*) FILTER (WHERE o.confirmation_id IS NULL) AS pending_order_count
        FROM sales_orders o WHERE '''+
        ' AND '.join(conditions),params).fetchone()
    result = {k:int(v) for k,v in row.items()}
    result['pending_revenue'] = result['revenue']-result['confirmed_revenue']
    return result


def employee_totals(c,month,store_id,*,include_current=False):
    rows = c.execute('''SELECT o.employee_uid,max(o.employee_name) AS employee_name,sum(o.total) AS total,count(*) AS order_count,
        COALESCE(sum(o.total) FILTER (WHERE o.confirmation_id IS NOT NULL),0) AS confirmed_revenue,
        COALESCE(sum(o.total) FILTER (WHERE o.confirmation_id IS NULL),0) AS pending_revenue,
        count(*) FILTER (WHERE o.confirmation_id IS NULL) AS pending_order_count,
        sum((SELECT sum(l.quantity) FROM sales_order_lines l WHERE l.order_id=o.id)) AS quantity
        FROM sales_orders o WHERE o.month=%s AND o.store_id=%s AND o.status='active' GROUP BY o.employee_uid''',(month,store_id)).fetchall()
    people = {r['employee_uid']:{**r,**{k:int(r[k]) for k in
        ('total','order_count','quantity','confirmed_revenue','pending_revenue','pending_order_count')}} for r in rows}
    if include_current:
        for account in auth.list_users(max_results=1000,app=firebase_app()).iterate_all():
            if account.disabled or (account.custom_claims or {}).get('active') is not True or (account.custom_claims or {}).get('role')!='employee':
                continue
            try:
                claims = org.effective_claims(account.uid,account.custom_claims or {})
            except HTTPException:
                continue
            if claims.get('storeId')==store_id:
                people.setdefault(account.uid,{'employee_uid':account.uid,'employee_name':account.display_name or account.email or account.uid,
                    'total':0,'order_count':0,'quantity':0,'confirmed_revenue':0,'pending_revenue':0,'pending_order_count':0})
    return sorted(people.values(),key=lambda p:(p['employee_name'],p['employee_uid']))


def store_month(user,month,store_id):
    person = actor(user)
    with org.database() as c:
        store = store_access(c,person,store_id)
        period = period_for(c,month,store_id)
        closure = c.execute('''SELECT r.* FROM revenue_closures r WHERE r.id IN
            (SELECT confirmation_id FROM sales_orders WHERE month=%s AND store_id=%s AND status='active')
            ORDER BY r.version DESC LIMIT 1''',(month,store_id)).fetchone()
        if not closure and period['current_close_id']:
            closure = c.execute('SELECT * FROM revenue_closures WHERE id=%s',(period['current_close_id'],)).fetchone()
        employees = employee_totals(c,month,store_id,include_current=True)
        metrics = revenue_metrics(c,month,store_id=store_id)
        for employee in employees:
            employee['can_confirm'] = person.claims['role']=='regionalManager' and employee['pending_order_count']>0
        status = 'partial' if metrics['pending_order_count'] and metrics['confirmed_order_count'] else (
            'confirmed' if metrics['confirmed_order_count'] or (not metrics['order_count'] and period['current_close_id']) else 'open')
        period = {**period,'status':status}
    return {'role':person.claims['role'],'month':month.strftime('%Y-%m'),'store':store,'period':period,'closure':closure,
            'employees':employees,**metrics,'can_confirm':person.claims['role']=='regionalManager' and metrics['pending_order_count']>0,
            'can_reopen':person.claims['role']=='director' and (metrics['confirmed_order_count']>0 or bool(period['current_close_id']))}


def save_confirmation(c,person,store,period,orders,*,kind,note='',employee_uid=None):
    if not orders:
        raise HTTPException(409,'Không còn đơn bán chưa chốt trong phạm vi đã chọn. Hãy tải lại dữ liệu.')
    ids = [row['id'] for row in orders]
    employees = c.execute('''SELECT o.employee_uid,max(o.employee_name) AS employee_name,sum(o.total) AS total,count(*) AS order_count,
        sum((SELECT sum(l.quantity) FROM sales_order_lines l WHERE l.order_id=o.id)) AS quantity
        FROM sales_orders o WHERE o.id=ANY(%s) GROUP BY o.employee_uid''',(ids,)).fetchall()
    total = sum(row['total'] for row in orders)
    close_id,version = str(uuid4()),period['close_version']+1
    c.execute('''INSERT INTO revenue_closures(id,month,store_id,store_name,version,total,confirmed_by,confirmed_by_name,note,kind,subject_employee_uid)
        VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)''',
        (close_id,period['month'],store['id'],store['name'],version,total,person.uid,person.name,note.strip(),kind,employee_uid))
    for row in employees:
        c.execute('''INSERT INTO revenue_closure_lines(closure_id,employee_uid,employee_name,total,order_count,quantity)
            VALUES(%s,%s,%s,%s,%s,%s)''',(close_id,row['employee_uid'],row['employee_name'],row['total'],row['order_count'],row['quantity']))
    for row in orders:
        c.execute('INSERT INTO revenue_confirmation_orders(closure_id,order_id,amount) VALUES(%s,%s,%s)',(close_id,row['id'],row['total']))
    c.execute('UPDATE sales_orders SET confirmation_id=%s WHERE id=ANY(%s)',(close_id,ids))
    c.execute('UPDATE sales_periods SET close_version=%s,revision=revision+1 WHERE month=%s AND store_id=%s',
              (version,period['month'],store['id']))
    audit(c,'revenue_confirmed',close_id,person,{'month':period['month'].strftime('%Y-%m'),'store_id':store['id'],
          'total':total,'version':version,'kind':kind,'order_ids':ids,'employee_uid':employee_uid})
    return {'confirmed':True,'confirmation_id':close_id,'confirmed_total':total,'order_count':len(orders)}


def confirm_order(user,order_id,body):
    with org.database() as c:
        lock_actor(c,user.uid)
        manager = fresh(user.uid,'regionalManager')
        row = get_order(c,order_id)
        store = store_access(c,manager,row['store_id'],lock=True)
        period = period_for(c,row['month'],row['store_id'],lock=True)
        row = get_order(c,order_id)
        if row['status']!='active' or row['confirmation_id'] is not None:
            raise HTTPException(409,'Đơn đã được chốt hoặc đã bị hủy. Hãy tải lại dữ liệu.')
        return save_confirmation(c,manager,store,period,[row],kind='order',note=body.note,employee_uid=row['employee_uid'])


def confirm_employee(user,store_id,employee_uid,body):
    return confirm_pending(user,store_id,body,employee_uid=employee_uid)


def confirm_month(user,store_id,body):
    # Compatibility endpoint: confirm present pending orders; never lock a month.
    return confirm_pending(user,store_id,body)


def confirm_pending(user,store_id,body,*,employee_uid=None):
    month = month_date(body.month)
    with org.database() as c:
        lock_actor(c,user.uid)
        manager = fresh(user.uid,'regionalManager')
        store = store_access(c,manager,store_id,lock=True)
        period = period_for(c,month,store_id,lock=True)
        if period['revision']!=body.expected_revision:
            raise HTTPException(409,'Doanh thu đã thay đổi. Hãy tải lại và kiểm tra trước khi xác nhận.')
        condition,params = (' AND employee_uid=%s',[employee_uid]) if employee_uid is not None else ('',[])
        orders = c.execute("SELECT * FROM sales_orders WHERE month=%s AND store_id=%s AND status='active' AND confirmation_id IS NULL"+
                           condition+' ORDER BY id FOR UPDATE',(month,store_id,*params)).fetchall()
        return save_confirmation(c,manager,store,period,orders,kind='employee' if employee_uid else 'store',note=body.note,employee_uid=employee_uid)


def reopen_order(user,order_id,body):
    with org.database() as c:
        lock_actor(c,user.uid)
        director = fresh(user.uid,'director')
        row = get_order(c,order_id)
        store_access(c,director,row['store_id'],lock=True)
        period_for(c,row['month'],row['store_id'],lock=True)
        row = get_order(c,order_id)
        if row['confirmation_id'] is None:
            raise HTTPException(409,'Đơn chưa được chốt hoặc đã bỏ xác nhận. Hãy tải lại.')
        audit(c,'order_confirmation_revoked',order_id,director,{'reason':body.reason,'confirmation_id':row['confirmation_id'],'total':row['total']})
        c.execute('UPDATE sales_orders SET confirmation_id=NULL WHERE id=%s',(order_id,))
        c.execute('UPDATE sales_periods SET revision=revision+1 WHERE month=%s AND store_id=%s',(row['month'],row['store_id']))
    return {'reopened':True}


def reopen_month(user,store_id,body):
    month = month_date(body.month)
    with org.database() as c:
        lock_actor(c,user.uid)
        director = fresh(user.uid,'director')
        store_access(c,director,store_id,lock=True)
        period = period_for(c,month,store_id,lock=True)
        count = c.execute("SELECT count(*) AS n FROM sales_orders WHERE month=%s AND store_id=%s AND status='active' AND confirmation_id IS NOT NULL",
                          (month,store_id)).fetchone()['n']
        if (not count and not period['current_close_id']) or period['revision']!=body.expected_revision:
            raise HTTPException(409,'Kỳ doanh thu đã thay đổi hoặc chưa được xác nhận. Hãy tải lại.')
        audit(c,'revenue_reopened',store_id,director,{'reason':body.reason,'month':body.month,'store_id':store_id,'order_count':count})
        c.execute('UPDATE sales_orders SET confirmation_id=NULL WHERE month=%s AND store_id=%s',(month,store_id))
        c.execute("UPDATE sales_periods SET status='open',current_close_id=NULL,revision=revision+1 WHERE month=%s AND store_id=%s",(month,store_id))
    return {'reopened':True}


def confirmed_inputs(user,month):
    person = actor(user)
    def scope(alias):
        if person.claims['role']=='employee':
            return alias+'.employee_uid=%s',[user.uid]
        if person.claims['role']=='regionalManager':
            return 's.region_id=ANY(%s)',[person.claims.get('managedRegionIds',[])]
        return 'true',[]
    with org.database() as c:
        clause,params = scope('o')
        rows = c.execute('''SELECT o.employee_uid,max(o.employee_name) AS employee_name,sum(o.total) AS total,
            count(*) AS order_count,sum((SELECT sum(l.quantity) FROM sales_order_lines l WHERE l.order_id=o.id)) AS quantity,
            array_agg(o.id ORDER BY o.id) AS order_ids,r.id AS closure_id,r.month,r.store_id,r.store_name,
            r.version,r.confirmed_by_name,r.confirmed_at
            FROM sales_orders o JOIN revenue_closures r ON r.id=o.confirmation_id JOIN stores s ON s.id=o.store_id
            WHERE o.month=%s AND o.status='active' AND '''+clause+' GROUP BY o.employee_uid,r.id',
            (month_date(month),*params)).fetchall()
        # Preserve zero-sales employee acknowledgements from valid legacy monthly snapshots.
        clause,params = scope('l')
        rows += c.execute('''SELECT l.*,r.month,r.store_id,r.store_name,r.version,r.confirmed_by_name,r.confirmed_at,
            ARRAY[]::text[] AS order_ids FROM sales_periods p JOIN revenue_closures r ON r.id=p.current_close_id
            JOIN revenue_closure_lines l ON l.closure_id=r.id JOIN stores s ON s.id=p.store_id
            WHERE p.month=%s AND p.status='confirmed' AND l.order_count=0 AND '''+clause,(month_date(month),*params)).fetchall()
    grouped = {}
    for row in sorted(rows,key=lambda r:(r['version'],r['closure_id'])):
        key = (row['employee_uid'],row['store_id'])
        entry = grouped.setdefault(key,{'employee_uid':row['employee_uid'],'store_id':row['store_id'],
            'total':0,'order_count':0,'quantity':0,'order_ids':[],'confirmation_ids':[]})
        for field in ('total','order_count','quantity'):
            entry[field] += int(row[field])
        entry['order_ids'].extend(row['order_ids'])
        entry['confirmation_ids'].append(row['closure_id'])
        entry.update({key:row[key] for key in ('employee_name','store_name','month','closure_id','version','confirmed_by_name','confirmed_at')})
    entries = sorted(grouped.values(),key=lambda r:(r['employee_name'],r['store_name'],r['employee_uid']))
    return {'role':person.claims['role'],'month':month,'entries':entries,'total':sum(row['total'] for row in entries)}


def router_for(require_user):
    router = APIRouter(tags=['sales'])
    User = Annotated[SimpleNamespace,Depends(require_user)]
    Month = Annotated[str,Query(pattern=MONTH_PATTERN)]

    @router.get('/api/products')
    def products(user:User,q:Annotated[str,Query(max_length=160)]='',offset:Annotated[int,Query(ge=0,le=100000)]=0,
                 limit:Annotated[int,Query(ge=1,le=100)]=50,include_inactive:bool=False):
        person = actor(user)
        query,params = 'true',[]
        if person.claims['role']!='director' or not include_inactive:
            query += ' AND active'
        if q.strip():
            query += ' AND (code ILIKE %s OR name ILIKE %s)'
            params.extend(['%'+q.strip()+'%']*2)
        with org.database() as c:
            rows = c.execute('SELECT * FROM products WHERE '+query+' ORDER BY code,id LIMIT %s OFFSET %s',(*params,limit+1,offset)).fetchall()
        return {'role':person.claims['role'],'products':rows[:limit],'has_more':len(rows)>limit}

    @router.post('/api/products',status_code=201)
    def add_product(body:NewProduct,user:User):
        return save_product(user,body)

    @router.patch('/api/products/{product_id}')
    def edit_product(product_id:str,body:EditProduct,user:User):
        return save_product(user,body,product_id)

    @router.get('/api/sales/orders')
    def orders(user:User,month:Month,store_id:Annotated[str|None,Query(max_length=80)]=None,
               offset:Annotated[int,Query(ge=0,le=100000)]=0,limit:Annotated[int,Query(ge=1,le=100)]=30):
        person = actor(user)
        scope,params = order_scope(person)
        with org.database() as c:
            if store_id and person.claims['role']!='employee':
                store_access(c,person,store_id)
            if store_id:
                scope += ' AND o.store_id=%s'
                params.append(store_id)
            rows = c.execute('''SELECT o.*,r.confirmed_by_name,r.confirmed_at FROM sales_orders o JOIN stores s ON s.id=o.store_id
                LEFT JOIN revenue_closures r ON r.id=o.confirmation_id WHERE o.month=%s AND '''+
                scope+' ORDER BY o.sold_on DESC,o.created_at DESC,o.id DESC LIMIT %s OFFSET %s',
                (month_date(month),*params,limit+1,offset)).fetchall()
        return {'orders':rows[:limit],'has_more':len(rows)>limit,'role':person.claims['role']}

    @router.post('/api/sales/orders',status_code=201)
    def sell(body:NewSale,user:User):
        return create_order(user,body)

    @router.get('/api/sales/orders/{order_id}')
    def order(order_id:str,user:User):
        return order_detail(user,order_id)

    @router.post('/api/sales/orders/{order_id}/cancel')
    def cancel(order_id:str,body:Reason,user:User):
        return cancel_order(user,order_id,body)

    @router.post('/api/sales/orders/{order_id}/confirm')
    def confirm_one(order_id:str,body:OrderConfirmation,user:User):
        return confirm_order(user,order_id,body)

    @router.post('/api/sales/orders/{order_id}/reopen')
    def reopen_one(order_id:str,body:Reason,user:User):
        return reopen_order(user,order_id,body)

    @router.get('/api/sales/summary')
    def summary(user:User,month:Month):
        person = actor(user)
        period_month = month_date(month)
        with org.database() as c:
            if person.claims['role']=='employee':
                metrics = revenue_metrics(c,period_month,employee_uid=user.uid)
                stores = []
            else:
                where,params = ('s.region_id=ANY(%s)',[person.claims.get('managedRegionIds',[])]) if person.claims['role']=='regionalManager' else ('true',[])
                stores = c.execute('''SELECT s.*,r.name AS region_name,COALESCE(p.revision,0) AS revision,
                    COALESCE(t.revenue,0) AS revenue,COALESCE(t.confirmed_revenue,0) AS confirmed_revenue,
                    COALESCE(t.pending_order_count,0) AS pending_order_count,COALESCE(t.confirmed_order_count,0) AS confirmed_order_count
                    FROM stores s LEFT JOIN regions r ON r.id=s.region_id LEFT JOIN sales_periods p ON p.store_id=s.id AND p.month=%s
                    LEFT JOIN (SELECT store_id,sum(total) AS revenue,
                        COALESCE(sum(total) FILTER (WHERE confirmation_id IS NOT NULL),0) AS confirmed_revenue,
                        count(*) FILTER (WHERE confirmation_id IS NULL) AS pending_order_count,
                        count(*) FILTER (WHERE confirmation_id IS NOT NULL) AS confirmed_order_count
                        FROM sales_orders WHERE month=%s AND status='active' GROUP BY store_id) t ON t.store_id=s.id
                    WHERE '''+where+' ORDER BY r.name,s.name,s.id',(period_month,period_month,*params)).fetchall()
                for store in stores:
                    for field in ('revenue','confirmed_revenue','pending_order_count','confirmed_order_count'):
                        store[field] = int(store[field])
                    store['pending_revenue'] = store['revenue']-store['confirmed_revenue']
                    store['status'] = 'partial' if store['pending_order_count'] and store['confirmed_order_count'] else (
                        'confirmed' if store['confirmed_order_count'] else 'open')
                metrics = {'revenue':sum(s['revenue'] for s in stores),'confirmed_revenue':sum(s['confirmed_revenue'] for s in stores)}
        return {'role':person.claims['role'],'month':month,'stores':stores,**metrics}

    @router.get('/api/sales/stores/{store_id}')
    def store_detail(store_id:str,user:User,month:Month):
        return store_month(user,month_date(month),store_id)

    @router.post('/api/sales/stores/{store_id}/confirm')
    def confirm(store_id:str,body:Confirmation,user:User):
        return confirm_month(user,store_id,body)

    @router.post('/api/sales/stores/{store_id}/employees/{employee_uid}/confirm')
    def confirm_staff(store_id:str,employee_uid:str,body:Confirmation,user:User):
        return confirm_employee(user,store_id,employee_uid,body)

    @router.post('/api/sales/stores/{store_id}/reopen')
    def reopen(store_id:str,body:Reopen,user:User):
        return reopen_month(user,store_id,body)

    @router.get('/api/sales/payroll-input')
    def payroll_input(user:User,month:Month):
        return confirmed_inputs(user,month)

    return router
