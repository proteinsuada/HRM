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

app = FastAPI(title='HRM Employee Administration')
app.add_middleware(
    CORSMiddleware,
    allow_origins=[v.strip() for v in os.getenv('HRM_CORS_ORIGINS', '').split(',') if v.strip()],
    allow_origin_regex=r'http://(localhost|127\.0\.0\.1)(:\d+)?',
    allow_methods=['GET', 'POST', 'PATCH'], allow_headers=['Authorization', 'Content-Type'],
)
logger = logging.getLogger('hrm.audit')
bearer = HTTPBearer(auto_error=False)


@app.exception_handler(RequestValidationError)
async def validation_error(request, exc):
    # Do not echo password inputs from Pydantic validation errors.
    return JSONResponse(status_code=422, content={'detail': 'Thông tin không hợp lệ. Kiểm tra tên đăng nhập, họ tên, mật khẩu và khu vực.'})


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
        decoded = auth.verify_id_token(credential.credentials, app=firebase_app(), check_revoked=True)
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
        decoded = auth.verify_id_token(credential.credentials, app=firebase_app(), check_revoked=True)
        user = auth.get_user(decoded['uid'], app=firebase_app())
    except (auth.InvalidIdTokenError, auth.ExpiredIdTokenError, auth.RevokedIdTokenError,
            auth.UserDisabledError, auth.UserNotFoundError, ValueError):
        raise HTTPException(401, 'Phiên đăng nhập hết hạn hoặc tài khoản đã bị khóa.') from None
    claims = user.custom_claims or {}
    if user.disabled or claims.get('active') is not True:
        raise HTTPException(403, 'Tài khoản chưa được cấp quyền hoặc đã bị khóa.')
    return SimpleNamespace(uid=user.uid, claims=claims)


class CreateEmployee(BaseModel):
    model_config = ConfigDict(extra='forbid')
    username: str = Field(min_length=3, max_length=40, pattern=r'^[a-z0-9][a-z0-9._-]*$')
    name: str = Field(min_length=2, max_length=80)
    password: SecretStr = Field(min_length=6, max_length=128)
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


class EmployeeStatus(BaseModel):
    model_config = ConfigDict(extra='forbid')
    enabled: bool


def employee_record(user):
    claims = org.effective_claims(user.uid, user.custom_claims or {})
    return {
        'uid': user.uid, 'username': (user.email or '').split('@')[0],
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
        assignment = org.save_assignment(user.uid, body.role, body.region_id, body.store_id)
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


class StoreRegion(BaseModel):
    model_config = ConfigDict(extra='forbid')
    region_id: str | None = Field(min_length=1, max_length=40)


@app.get('/api/me')
def my_assignment(user: Annotated[SimpleNamespace, Depends(require_user)]):
    return org.effective_claims(user.uid, user.claims)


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
            connection.execute('INSERT INTO stores(id,code,name,address,region_id) VALUES(%s,%s,%s,%s,%s)',
                               (body.code.lower(), body.code.upper(), body.name, body.address, body.region_id))
            return org.store(connection, body.code.lower())
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, 'Mã điểm bán đã tồn tại.') from None


@app.patch('/api/admin/stores/{store_id}/region')
def assign_store_region(store_id: str, body: StoreRegion, admin: Annotated[str, Depends(require_admin)]):
    with org.database() as connection:
        org.store(connection, store_id, for_update=True)
        if body.region_id:
            org.region(connection, body.region_id)
        elif connection.execute('SELECT 1 FROM assignments WHERE store_id = %s LIMIT 1', (store_id,)).fetchone():
            raise HTTPException(409, 'Điểm bán đang có nhân viên, không thể bỏ phân khu vực.')
        connection.execute('UPDATE stores SET region_id = %s WHERE id = %s', (body.region_id, store_id))
        return org.store(connection, store_id)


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
