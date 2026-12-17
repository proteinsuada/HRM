import logging
import os
import psycopg
from types import SimpleNamespace
from typing import Annotated, Literal

from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from firebase_admin import auth, exceptions
from pydantic import BaseModel, ConfigDict, Field, SecretStr, field_validator

from .firebase import firebase_app
from . import organization as org
from . import kpi
from . import training, notifications, employee_requests, sales, payroll, reports, map_search, attendance, attendance_management

app = FastAPI(title='HRM Employee Administration', lifespan=notifications.lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=[v.strip() for v in os.getenv('HRM_CORS_ORIGINS', '').split(',') if v.strip()],
    allow_origin_regex=r'http://(localhost|127\.0\.0\.1)(:\d+)?',
    allow_methods=['GET', 'POST', 'PATCH', 'DELETE'], allow_headers=['Authorization', 'Content-Type'],
)
logger = logging.getLogger('hrm.audit')
bearer = HTTPBearer(auto_error=False)
# Firebase can issue a token a second ahead of a local development machine.
# Keep the allowance small; signature, project and revocation checks still apply.
TOKEN_CLOCK_SKEW_SECONDS = 5


@app.exception_handler(RequestValidationError)
async def validation_error(request, exc):
    # Do not echo password inputs from Pydantic validation errors.
    return JSONResponse(status_code=422, content={'detail': 'Thông tin không hợp lệ. Vui lòng kiểm tra các trường đã nhập.'})


@app.exception_handler(exceptions.FirebaseError)
async def firebase_error(request, exc):
    return JSONResponse(status_code=503, content={'detail': 'Dịch vụ tài khoản tạm thời không khả dụng. Vui lòng thử lại.'})


@app.exception_handler(psycopg.OperationalError)
async def database_unavailable(request, exc):
    return JSONResponse(status_code=503, content={'detail': 'Cơ sở dữ liệu tạm thời không khả dụng. Vui lòng thử lại.'})


def require_admin(credential: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)]):
    if not credential or credential.scheme.lower() != 'bearer':
        raise HTTPException(401, 'Vui lòng đăng nhập.')
    try:
        decoded = auth.verify_id_token(credential.credentials, app=firebase_app(), check_revoked=True,
                                       clock_skew_seconds=TOKEN_CLOCK_SKEW_SECONDS)
        user = auth.get_user(decoded['uid'], app=firebase_app())
    except (auth.InvalidIdTokenError, auth.ExpiredIdTokenError, auth.RevokedIdTokenError,
            auth.UserDisabledError, auth.UserNotFoundError, ValueError):
        raise HTTPException(401, 'Phiên đăng nhập hết hạn hoặc tài khoản đã bị khóa.') from None
    # Check current claims as well as token claims: permission removal is immediate.
    for claims in (decoded, user.custom_claims or {}):
        if claims.get('admin') is not True or claims.get('active') is not True:
            raise HTTPException(403, 'Chỉ quản trị viên được quản lý tài khoản nhân viên.')
    if user.disabled:
        raise HTTPException(403, 'Tài khoản đã bị khóa.')
    return user.uid


def require_user(credential: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)]):
    if not credential or credential.scheme.lower() != 'bearer':
        raise HTTPException(401, 'Vui lòng đăng nhập.')
    try:
        decoded = auth.verify_id_token(credential.credentials, app=firebase_app(), check_revoked=True,
                                       clock_skew_seconds=TOKEN_CLOCK_SKEW_SECONDS)
        user = auth.get_user(decoded['uid'], app=firebase_app())
    except (auth.InvalidIdTokenError, auth.ExpiredIdTokenError, auth.RevokedIdTokenError,
            auth.UserDisabledError, auth.UserNotFoundError, ValueError):
        raise HTTPException(401, 'Phiên đăng nhập hết hạn hoặc tài khoản đã bị khóa.') from None
    claims = user.custom_claims or {}
    if user.disabled or claims.get('active') is not True:
        raise HTTPException(403, 'Tài khoản chưa được cấp quyền hoặc đã bị khóa.')
    return SimpleNamespace(uid=user.uid, claims=claims)


class EmployeeDetails(BaseModel):
    model_config = ConfigDict(extra='forbid')
    username: str = Field(min_length=3, max_length=40, pattern=r'^[a-z0-9][a-z0-9._-]*$')
    name: str = Field(min_length=2, max_length=80)
    role: Literal['employee', 'regionalManager'] = 'employee'
    region_id: str = Field(min_length=1, max_length=40)
    store_id: str | None = Field(default=None, max_length=40)

    @field_validator('name', mode='before')
    @classmethod
    def trim_profile(cls, value):
        return value.strip() if isinstance(value, str) else value

    @field_validator('username', mode='before')
    @classmethod
    def normalize_username(cls, value):
        return value.strip().lower() if isinstance(value, str) else value

    @field_validator('username')
    @classmethod
    def reserved_username(cls, value):
        if value == 'admin':
            raise ValueError('Reserved username')
        return value


class CreateEmployee(EmployeeDetails):
    password: SecretStr = Field(min_length=6, max_length=128)


class UpdateEmployee(EmployeeDetails):
    pass


class EmployeeStatus(BaseModel):
    model_config = ConfigDict(extra='forbid')
    enabled: bool


def employee_record(user):
    claims = org.effective_claims(user.uid, user.custom_claims or {})
    return {
        'uid': user.uid, 'username': (user.email or '').split('@')[0],
        'employee_code': org.employee_code(user.uid),
        'name': user.display_name or '', 'region_id': claims.get('regionId', ''),
        'region_name': claims.get('regionName', ''), 'location': claims.get('location', ''),
        'role': claims.get('role', 'employee'), 'store_id': claims.get('storeId', ''),
        'store_name': claims.get('storeName', ''),
        'enabled': not user.disabled and claims.get('active') is True,
    }


@app.get('/health')
def health():
    with org.database() as connection:
        connection.execute('SELECT 1')
    return {'status': 'ok', 'database': 'postgresql'}


@app.get('/api/admin/employees')
def list_employees(admin: Annotated[str, Depends(require_admin)],
                   page_token: Annotated[str | None, Query(max_length=2048)] = None):
    try:
        page = auth.list_users(page_token=page_token, max_results=100, app=firebase_app())
    except ValueError:
        raise HTTPException(400, 'Trang dữ liệu không hợp lệ.') from None
    return {'employees': [employee_record(user) for user in page.users
                          if (user.custom_claims or {}).get('role') in ('employee', 'regionalManager')
                          and (user.custom_claims or {}).get('admin') is not True],
            'next_page_token': page.next_page_token or None}


@app.post('/api/admin/employees', status_code=201)
def create_employee(body: CreateEmployee, admin: Annotated[str, Depends(require_admin)]):
    with org.database() as connection:
        org.validate_assignment(connection, body.role, body.region_id, body.store_id)
    try:
        user = auth.create_user(
            email=f'{body.username}@hrm-datn.internal', password=body.password.get_secret_value(),
            display_name=body.name, disabled=True, app=firebase_app(),
        )
    except auth.EmailAlreadyExistsError:
        raise HTTPException(409, 'Tên đăng nhập đã tồn tại. Vui lòng chọn tên khác.') from None
    try:
        with org.database() as connection:
            assignment = org.put_assignment(connection,user.uid,body.role,body.region_id,body.store_id)
            auth.set_custom_user_claims(user.uid, {
                # Keep tokens small: mutable display names come from /api/me.
                **{key: assignment[key] for key in ('role', 'regionId', 'storeId', 'managedRegionIds', 'orgAssigned')},
                'active': True, 'admin': False,
            }, app=firebase_app())
            user = auth.update_user(user.uid, disabled=False, app=firebase_app())
    except Exception:
        # Roll back this request's newly created identity if provisioning fails.
        try:
            auth.delete_user(user.uid, app=firebase_app())
        except exceptions.FirebaseError:
            logger.error('employee_provisioning_cleanup_failed uid=%s', user.uid)
        org.remove_assignment(user.uid)
        raise
    logger.info('employee_created actor=%s uid=%s', admin, user.uid)
    return employee_record(user)


@app.patch('/api/admin/employees/{uid}/status')
def set_employee_status(uid: str, body: EmployeeStatus, admin: Annotated[str, Depends(require_admin)]):
    try:
        user = auth.get_user(uid, app=firebase_app())
    except (auth.UserNotFoundError, ValueError):
        raise HTTPException(404, 'Không tìm thấy nhân viên.') from None
    claims = user.custom_claims or {}
    if uid == admin or claims.get('admin') is True or claims.get('role') not in ('employee', 'regionalManager'):
        raise HTTPException(403, 'Chỉ được thay đổi trạng thái tài khoản nhân viên.')
    # Changing disabled state is sufficient to revoke access; claims stay provisioned.
    user = auth.update_user(uid, disabled=not body.enabled, app=firebase_app())
    if not body.enabled:
        auth.revoke_refresh_tokens(uid, app=firebase_app())
    logger.info('employee_status_changed actor=%s uid=%s enabled=%s', admin, uid, body.enabled)
    return employee_record(user)


class RegionInput(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True)
    code: str = Field(min_length=2, max_length=30, pattern=r'^[A-Za-z0-9_-]+$')
    name: str = Field(min_length=2, max_length=80)


class StoreInput(RegionInput):
    address: str = Field(min_length=2, max_length=160)
    region_id: str | None = Field(default=None, min_length=1, max_length=40)
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False, strict=True)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False, strict=True)
    attendance_radius_meters: int = Field(default=100, ge=1, le=1000, strict=True)


class StoreRegion(BaseModel):
    model_config = ConfigDict(extra='forbid')
    region_id: str | None = Field(min_length=1, max_length=40)


class MapSearchInput(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True)
    query: str = Field(min_length=3, max_length=200)


@app.post('/api/admin/map/search')
def find_map_places(body: MapSearchInput, user: Annotated[SimpleNamespace, Depends(require_user)]):
    attendance_management.director(user)
    return {'places': map_search.search_places(body.query)}


@app.get('/api/me')
def my_assignment(user: Annotated[SimpleNamespace, Depends(require_user)]):
    current = org.effective_claims(user.uid, user.claims)
    # Resolve GPS from the current store, never from Firebase claims or an
    # employee-owned copy that could become stale after a transfer/store edit.
    location = None
    if current.get('role') == 'employee' and current.get('storeId'):
        with org.database() as connection:
            selected = org.store(connection, current['storeId'])
            if selected['latitude'] is not None and selected['longitude'] is not None:
                location = {'storeId': selected['id'], 'latitude': selected['latitude'],
                            'longitude': selected['longitude'],
                            'radiusMeters': selected['attendance_radius_meters']}
    return {**current, 'employeeCode': org.employee_code(user.uid), 'attendanceLocation': location}


@app.get('/api/organization')
def organization_directory(user: Annotated[SimpleNamespace, Depends(require_user)]):
    return org.directory(user.uid, user.claims)


@app.post('/api/admin/regions', status_code=201)
def create_region(body: RegionInput, admin: Annotated[str, Depends(require_admin)]):
    try:
        with org.database() as connection:
            connection.execute('INSERT INTO regions(id,code,name) VALUES(%s,%s,%s)', (body.code.lower(), body.code.upper(), body.name))
            return org.region(connection, body.code.lower())
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, 'Mã khu vực đã tồn tại.') from None


@app.post('/api/admin/stores', status_code=201)
def create_store(body: StoreInput, admin: Annotated[str, Depends(require_admin)]):
    try:
        with org.database() as connection:
            if body.region_id:
                org.region(connection, body.region_id)
            connection.execute('''INSERT INTO stores(id,code,name,address,region_id,
                latitude,longitude,attendance_radius_meters) VALUES(%s,%s,%s,%s,%s,%s,%s,%s)''',
                (body.code.lower(), body.code.upper(), body.name, body.address, body.region_id,
                 body.latitude, body.longitude, body.attendance_radius_meters))
            return org.store(connection, body.code.lower())
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, 'Mã điểm bán đã tồn tại.') from None


@app.patch('/api/admin/stores/{store_id}/region')
def assign_store_region(store_id: str, body: StoreRegion, admin: Annotated[str, Depends(require_admin)]):
    with org.database() as connection:
        current = org.store(connection, store_id, for_update=True)
        if body.region_id:
            org.region(connection, body.region_id)
        elif connection.execute('SELECT 1 FROM assignments WHERE store_id = %s LIMIT 1', (store_id,)).fetchone():
            raise HTTPException(409, 'Điểm bán đang có nhân viên, không thể bỏ phân khu vực.')
        if body.region_id != current['region_id']:
            kpi.guard_store_move(connection, store_id)
        connection.execute('UPDATE stores SET region_id = %s WHERE id = %s', (body.region_id, store_id))
        return org.store(connection, store_id)


@app.patch('/api/admin/regions/{region_id}')
def update_region(region_id: str, body: RegionInput, admin: Annotated[str, Depends(require_admin)]):
    with org.database() as connection:
        current = org.region(connection, region_id)
        if body.code.upper() != current['code'].upper():
            raise HTTPException(409, 'Mã khu vực được giữ nguyên. Bạn có thể sửa tên khu vực.')
        connection.execute('UPDATE regions SET name=%s WHERE id=%s', (body.name, region_id))
        logger.info('region_updated actor=%s id=%s', admin, region_id)
        return org.region(connection, region_id)


@app.delete('/api/admin/regions/{region_id}')
def delete_region(region_id: str, admin: Annotated[str, Depends(require_admin)]):
    try:
        with org.database() as connection:
            if not connection.execute('DELETE FROM regions WHERE id=%s RETURNING id', (region_id,)).fetchone():
                raise HTTPException(404, 'Không tìm thấy khu vực.')
    except psycopg.errors.ForeignKeyViolation:
        raise HTTPException(409, 'Khu vực còn điểm bán, quản lý phụ trách hoặc dữ liệu KPI nên chưa thể xóa.') from None
    logger.info('region_deleted actor=%s id=%s', admin, region_id)
    return {'deleted': True}


@app.patch('/api/admin/stores/{store_id}')
def update_store(store_id: str, body: StoreInput, admin: Annotated[str, Depends(require_admin)]):
    with org.database() as connection:
        current = org.store(connection, store_id, for_update=True)
        if body.code.upper() != current['code'].upper():
            raise HTTPException(409, 'Mã điểm bán được giữ nguyên.')
        if body.region_id:
            org.region(connection, body.region_id)
        elif connection.execute('SELECT 1 FROM assignments WHERE store_id=%s LIMIT 1', (store_id,)).fetchone():
            raise HTTPException(409, 'Điểm bán đang có nhân viên, không thể bỏ phân khu vực.')
        if body.region_id != current['region_id']:
            kpi.guard_store_move(connection, store_id)
        connection.execute('''UPDATE stores SET name=%s,address=%s,region_id=%s,
            latitude=%s,longitude=%s,attendance_radius_meters=%s WHERE id=%s''',
            (body.name, body.address, body.region_id, body.latitude, body.longitude,
             body.attendance_radius_meters, store_id))
        logger.info('store_updated actor=%s id=%s', admin, store_id)
        return org.store(connection, store_id)


@app.delete('/api/admin/stores/{store_id}')
def delete_store(store_id: str, admin: Annotated[str, Depends(require_admin)]):
    try:
        with org.database() as connection:
            if not connection.execute('DELETE FROM stores WHERE id=%s RETURNING id', (store_id,)).fetchone():
                raise HTTPException(404, 'Không tìm thấy điểm bán.')
    except psycopg.errors.ForeignKeyViolation:
        raise HTTPException(409, 'Điểm bán còn nhân viên hoặc dữ liệu KPI nên chưa thể xóa.') from None
    logger.info('store_deleted actor=%s id=%s', admin, store_id)
    return {'deleted': True}


def managed_employee(uid, admin):
    if uid == admin:
        raise HTTPException(403, 'Không thể sửa hoặc xóa tài khoản quản trị đang đăng nhập.')
    try:
        user = auth.get_user(uid, app=firebase_app())
    except (auth.UserNotFoundError, ValueError):
        raise HTTPException(404, 'Không tìm thấy nhân viên.') from None
    claims = user.custom_claims or {}
    if claims.get('admin') is True or claims.get('role') not in ('employee', 'regionalManager'):
        raise HTTPException(403, 'Chỉ được thay đổi tài khoản nhân viên hoặc quản lý khu vực.')
    return user


@app.patch('/api/admin/employees/{uid}')
def update_employee(uid: str, body: UpdateEmployee, admin: Annotated[str, Depends(require_admin)]):
    previous = None
    attempted = False
    try:
        with org.database() as connection:
            connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', (uid,))
            user = managed_employee(uid, admin)
            old = org.effective_claims(uid, user.custom_claims or {})
            if (body.role, body.region_id, body.store_id or '') != (old.get('role'), old.get('regionId', ''), old.get('storeId', '')):
                kpi.guard_person_change(connection, uid)
            previous = {'email': user.email, 'display_name': user.display_name,
                        'custom_claims': dict(user.custom_claims or {})}
            assignment = org.put_assignment(connection, uid, body.role, body.region_id, body.store_id)
            claims = {**previous['custom_claims'],
                      **{key: assignment[key] for key in ('role', 'regionId', 'storeId', 'managedRegionIds', 'orgAssigned')},
                      'admin': False, 'active': previous['custom_claims'].get('active', True)}
            attempted = True
            try:
                auth.update_user(uid, email=f'{body.username}@hrm-datn.internal', display_name=body.name,
                                 custom_claims=claims, app=firebase_app())
            except auth.EmailAlreadyExistsError:
                attempted = False  # Firebase rejects this update atomically.
                raise HTTPException(409, 'Tên đăng nhập đã tồn tại. Vui lòng chọn tên khác.') from None
    except Exception:
        if attempted and previous is not None:
            try:
                auth.update_user(uid, **previous, app=firebase_app())
            except exceptions.FirebaseError:
                logger.error('employee_update_restore_failed uid=%s', uid)
                # Keep a partially restored identity from using stale permissions.
                auth.update_user(uid, disabled=True, app=firebase_app())
        raise
    logger.info('employee_updated actor=%s uid=%s', admin, uid)
    return employee_record(auth.get_user(uid, app=firebase_app()))


@app.delete('/api/admin/employees/{uid}')
def delete_employee(uid: str, admin: Annotated[str, Depends(require_admin)]):
    with org.database() as connection:
        connection.execute('SELECT pg_advisory_xact_lock(hashtext(%s))', (uid,))
        kpi.guard_person_change(connection, uid)
        try:
            managed_employee(uid, admin)
        except HTTPException as error:
            if error.status_code != 404:
                raise
            # An interrupted earlier deletion can safely finish removing its assignment.
            if not connection.execute('SELECT 1 FROM assignments WHERE uid=%s', (uid,)).fetchone():
                raise
        else:
            auth.delete_user(uid, app=firebase_app())
        connection.execute('DELETE FROM assignments WHERE uid=%s', (uid,))
        connection.execute('DELETE FROM push_devices WHERE uid=%s', (uid,))
        connection.execute('DELETE FROM face_enrollments WHERE uid=%s', (uid,))
    logger.info('employee_deleted actor=%s uid=%s', admin, uid)
    return {'deleted': True}


@app.get('/api/employees')
def scoped_employees(user: Annotated[SimpleNamespace, Depends(require_user)],
                     page_token: Annotated[str | None, Query(max_length=2048)] = None):
    claims = org.effective_claims(user.uid, user.claims)
    if claims.get('admin') is True:
        return list_employees(user.uid, page_token)
    if claims.get('role') not in ('director', 'regionalManager'):
        raise HTTPException(403, 'Bạn không có quyền xem danh sách nhân viên.')
    result = list_employees(user.uid, page_token)
    if claims.get('role') == 'regionalManager':
        result['employees'] = [e for e in result['employees'] if e['region_id'] in claims.get('managedRegionIds', [])]
    return result


app.include_router(kpi.router_for(require_user))
app.include_router(training.router_for(require_user))
app.include_router(notifications.router_for(require_user))
app.include_router(employee_requests.router_for(require_user))
app.include_router(sales.router_for(require_user))
app.include_router(payroll.router_for(require_user))
app.include_router(reports.router_for(require_user))
app.include_router(attendance.router_for(require_user))
app.include_router(attendance_management.router_for(require_user))
