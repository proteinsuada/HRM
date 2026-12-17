"""Persistent organization directory and account assignments."""
from fastapi import HTTPException

from .database import database


def can_approve_request(claims, uid, owner_id, region_id, owner_role='employee'):
    return uid != owner_id and (claims.get('role') == 'director' or claims.get('admin') is True or
        (owner_role == 'employee' and claims.get('role') == 'regionalManager' and region_id in claims.get('managedRegionIds', [])))


def region(connection, region_id):
    row = connection.execute('SELECT * FROM regions WHERE id = %s', (region_id,)).fetchone()
    if row is None:
        raise HTTPException(404, 'Không tìm thấy khu vực.')
    return dict(row)


def store(connection, store_id, *, for_update=False):
    row = connection.execute('SELECT s.*, r.name AS region_name FROM stores s LEFT JOIN regions r ON r.id = s.region_id WHERE s.id = %s' + (' FOR UPDATE OF s' if for_update else ''), (store_id,)).fetchone()
    if row is None:
        raise HTTPException(404, 'Không tìm thấy điểm bán.')
    return dict(row)


def validate_assignment(connection, role, region_id, store_id, *, lock_store=False):
    selected_region = region(connection, region_id)
    if role == 'regionalManager':
        if store_id:
            raise HTTPException(422, 'Quản lý phụ trách khu vực, không gắn với một điểm bán.')
        return {'role': role, 'regionId': region_id, 'regionName': selected_region['name'],
                'storeId': '', 'storeName': '', 'location': selected_region['name'],
                'managedRegionIds': [region_id], 'orgAssigned': True}
    if not store_id:
        raise HTTPException(422, 'Nhân viên phải được phân vào một điểm bán.')
    selected_store = store(connection, store_id, for_update=lock_store)
    if selected_store['region_id'] != region_id:
        raise HTTPException(422, 'Điểm bán không thuộc khu vực đã chọn.')
    return {'role': role, 'regionId': region_id, 'regionName': selected_region['name'],
            'storeId': store_id, 'storeName': selected_store['name'], 'location': selected_store['name'],
            'managedRegionIds': [], 'orgAssigned': True}


def save_assignment(uid, role, region_id, store_id):
    with database() as connection:
        return put_assignment(connection, uid, role, region_id, store_id)


def ensure_employee_code(connection, uid):
    existing=connection.execute('SELECT code FROM employee_identifiers WHERE uid=%s',(uid,)).fetchone()
    if existing:
        return existing['code']
    return connection.execute('''INSERT INTO employee_identifiers(uid) VALUES(%s)
        ON CONFLICT(uid) DO UPDATE SET uid=EXCLUDED.uid RETURNING code''',(uid,)).fetchone()['code']


def employee_code(uid):
    with database() as connection:
        row=connection.execute('SELECT code FROM employee_identifiers WHERE uid=%s',(uid,)).fetchone()
        return row['code'] if row else ''


def put_assignment(connection, uid, role, region_id, store_id):
    claims = validate_assignment(connection, role, region_id, store_id, lock_store=True)
    connection.execute('INSERT INTO assignments(uid,role,region_id,store_id) VALUES(%s,%s,%s,%s) ON CONFLICT(uid) DO UPDATE SET role=EXCLUDED.role, region_id=EXCLUDED.region_id, store_id=EXCLUDED.store_id',
                       (uid, role, region_id if role == 'regionalManager' else None,
                        store_id if role == 'employee' else None))
    ensure_employee_code(connection,uid)
    return claims


def effective_claims(uid, claims):
    # Store membership is resolved on the server, including after a store moves.
    with database() as connection:
        row = connection.execute('SELECT * FROM assignments WHERE uid = %s', (uid,)).fetchone()
        if row is None:
            if claims.get('orgAssigned') is True:
                raise HTTPException(403, 'Tài khoản chưa có phân công hợp lệ. Vui lòng liên hệ quản trị viên.')
            return dict(claims)
        if row['role'] != claims.get('role'):
            raise HTTPException(403, 'Phân quyền tài khoản không khớp. Vui lòng liên hệ quản trị viên.')
        region_id = row['region_id'] if row['role'] == 'regionalManager' else store(connection, row['store_id'])['region_id']
        if not region_id:
            raise HTTPException(403, 'Điểm bán chưa thuộc khu vực. Vui lòng liên hệ quản trị viên.')
        return {**claims, **validate_assignment(connection, row['role'], region_id, row['store_id'])}


def remove_assignment(uid):
    with database() as connection:
        connection.execute('DELETE FROM assignments WHERE uid = %s', (uid,))


def directory(uid, claims):
    current = effective_claims(uid, claims)
    with database() as connection:
        regions = [dict(r) for r in connection.execute('SELECT * FROM regions ORDER BY name, id')]
        stores = [dict(s) for s in connection.execute('SELECT s.*, r.name AS region_name FROM stores s LEFT JOIN regions r ON r.id = s.region_id ORDER BY s.name, s.id')]
    if current.get('admin') is True or current.get('role') == 'director':
        return {'regions': regions, 'stores': stores}
    if current.get('role') == 'regionalManager':
        allowed = current.get('managedRegionIds', [])
        return {'regions': [r for r in regions if r['id'] in allowed],
                'stores': [s for s in stores if s['region_id'] in allowed]}
    own_store = [s for s in stores if s['id'] == current.get('storeId')]
    return {'regions': [r for r in regions if any(s['region_id'] == r['id'] for s in own_store)], 'stores': own_store}
