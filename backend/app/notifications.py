"""Private inbox and durable, retryable FCM deliveries (no public topic subscriptions)."""
import asyncio
import hashlib
import logging
import os
from contextlib import asynccontextmanager
from datetime import timedelta
from types import SimpleNamespace
from typing import Annotated, Literal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query
from firebase_admin import auth, messaging
from pydantic import BaseModel, ConfigDict, Field, SecretStr

from . import organization as org
from .firebase import firebase_app

logger = logging.getLogger('hrm.notifications')


class DeviceToken(BaseModel):
    model_config = ConfigDict(extra='forbid')
    token: SecretStr = Field(min_length=20, max_length=4096)


class RegisterDevice(DeviceToken):
    platform: Literal['web', 'android']


def device_id(token):
    return hashlib.sha256(token.encode()).hexdigest()


def create_request_notification(connection,uid,request_id,title,body):
    """Request approvals appear in the private inbox only, including on push-enabled devices."""
    notification_id = str(uuid4())
    connection.execute('''INSERT INTO notifications(id,uid,kind,request_id,title,body)
        VALUES(%s,%s,'requestApproval',%s,%s,%s)''',(notification_id,uid,request_id,title,body))


def visible_query(user):
    claims = org.effective_claims(user.uid,user.claims)
    clause,params = "n.kind='training'", [user.uid]
    if claims.get('role') == 'director' or claims.get('admin') is True:
        clause += " OR (n.kind='requestApproval' AND r.owner_id<>%s)"
        params.append(user.uid)
    elif claims.get('role') == 'regionalManager':
        clause += """ OR (n.kind='requestApproval' AND r.owner_id<>%s AND r.region_id=ANY(%s)
            AND r.owner_role='employee' AND NOT EXISTS(SELECT 1 FROM assignments a WHERE a.uid=r.owner_id AND a.role='regionalManager'))"""
        params.extend([user.uid,claims.get('managedRegionIds',[])])
    report_clause='n.report_employee_uid=%s'
    report_params=[user.uid]
    if claims.get('role')=='director':
        report_clause='true'; report_params=[]
    elif claims.get('role')=='regionalManager':
        report_clause+=''' OR EXISTS(SELECT 1 FROM assignments ra JOIN stores rs ON rs.id=ra.store_id
            WHERE ra.uid=n.report_employee_uid AND ra.role='employee' AND rs.region_id=ANY(%s))'''
        report_params.append(claims.get('managedRegionIds',[]))
    clause+=" OR (n.kind IN ('reportAssigned','reportSubmitted','reportFeedback') AND ("+report_clause+'))'
    params.extend(report_params)
    return ' FROM notifications n LEFT JOIN employee_requests r ON r.id=n.request_id WHERE n.uid=%s AND ('+clause+')',params


def queue_send(row):
    if row.get('kind','training') != 'training':
        return
    return messaging.send(messaging.Message(
        fid=row['token'],
        notification=messaging.Notification(title=row['title'], body=row['body']),
        data={'course_id':row['course_id'],'notification_id':row['notification_id'],'kind':'training','uid':row['uid']},
        android=messaging.AndroidConfig(priority='high', ttl=timedelta(days=7),
            notification=messaging.AndroidNotification(tag=row['notification_id'], sound='default')),
        webpush=messaging.WebpushConfig(headers={'TTL': '604800'},
            notification=messaging.WebpushNotification(tag=row['notification_id'])),
    ), app=firebase_app())


def dispatch_pending(limit=20):
    """Lock one delivery at a time, recheck ownership and account before sending."""
    for _ in range(limit):
        with org.database() as connection:
            row = connection.execute('''SELECT d.*,n.uid,n.title,n.body,n.course_id,n.kind,p.token,p.uid AS device_uid
                FROM push_deliveries d JOIN notifications n ON n.id=d.notification_id
                JOIN push_devices p ON p.id=d.device_id
                WHERE NOT d.finished AND d.next_attempt_at<=now()
                ORDER BY d.next_attempt_at LIMIT 1 FOR UPDATE OF d,p SKIP LOCKED''').fetchone()
            if not row:
                return
            if row['kind'] != 'training':
                connection.execute('UPDATE push_deliveries SET finished=true WHERE notification_id=%s AND device_id=%s',
                                   (row['notification_id'],row['device_id']))
                continue
            try:
                user = auth.get_user(row['uid'], app=firebase_app())
                allowed = (row['uid'] == row['device_uid'] and not user.disabled
                           and (user.custom_claims or {}).get('active') is True
                           and (user.custom_claims or {}).get('role') in ('director','regionalManager','employee'))
                if allowed:
                    org.effective_claims(row['uid'], user.custom_claims or {})
                if allowed:
                    queue_send(row)
                connection.execute('''UPDATE push_deliveries SET finished=true,delivered_at=CASE WHEN %s THEN now() ELSE NULL END,
                    attempts=attempts+1 WHERE notification_id=%s AND device_id=%s''',
                    (allowed,row['notification_id'],row['device_id']))
            except (messaging.UnregisteredError, messaging.SenderIdMismatchError, auth.UserNotFoundError):
                connection.execute('DELETE FROM push_devices WHERE id=%s AND uid=%s', (row['device_id'],row['device_uid']))
            except HTTPException:
                connection.execute('UPDATE push_deliveries SET finished=true WHERE notification_id=%s AND device_id=%s', (row['notification_id'],row['device_id']))
            except Exception:
                # Never log tokens, credential responses, or provider exception bodies.
                attempts = row['attempts'] + 1
                connection.execute('''UPDATE push_deliveries SET attempts=%s,finished=%s,
                    next_attempt_at=now()+(%s * interval '1 second') WHERE notification_id=%s AND device_id=%s''',
                    (attempts,attempts>=6,min(3600,30*2**attempts),row['notification_id'],row['device_id']))
                logger.warning('push_delivery_retry notification=%s attempt=%s', row['notification_id'], attempts)


@asynccontextmanager
async def lifespan(app):
    stop = asyncio.Event()

    async def worker():
        while not stop.is_set():
            try:
                await asyncio.to_thread(dispatch_pending)
            except Exception:
                logger.warning('push_worker_unavailable')
            try:
                await asyncio.wait_for(stop.wait(), timeout=15)
            except TimeoutError:
                pass

    task = asyncio.create_task(worker())
    try:
        yield
    finally:
        stop.set()
        await task


def router_for(require_user):
    router = APIRouter(prefix='/api/notifications', tags=['notifications'])
    User = Annotated[SimpleNamespace, Depends(require_user)]

    @router.get('/config')
    def config(user: User):
        return {'web_vapid_key': os.getenv('FIREBASE_WEB_VAPID_KEY', '').strip()}

    @router.get('')
    def inbox(user: User, limit: Annotated[int,Query(ge=1,le=100)]=30,
              offset: Annotated[int,Query(ge=0,le=100000)]=0):
        query,params = visible_query(user)
        with org.database() as connection:
            unread = connection.execute('SELECT count(*) AS total'+query+' AND n.read_at IS NULL',params).fetchone()['total']
            rows = connection.execute('SELECT n.id,n.kind,n.course_id,n.request_id,n.report_id,n.report_employee_uid,n.title,n.body,n.created_at,n.read_at'+query+
                ' ORDER BY n.created_at DESC,n.id DESC LIMIT %s OFFSET %s',(*params,limit+1,offset)).fetchall()
        return {'notifications': rows[:limit], 'unread': unread, 'has_more': len(rows)>limit}

    @router.patch('/read-all')
    def read_all(user: User):
        query,params = visible_query(user)
        with org.database() as connection:
            connection.execute('UPDATE notifications SET read_at=now() WHERE read_at IS NULL AND id IN (SELECT n.id'+query+')',params)
        return {'updated': True}

    @router.patch('/{notification_id}/read')
    def read(notification_id: str, user: User):
        query,params = visible_query(user)
        with org.database() as connection:
            row = connection.execute('UPDATE notifications SET read_at=COALESCE(read_at,now()) WHERE id IN (SELECT n.id'+query+
                ' AND n.id=%s) RETURNING id',(*params,notification_id)).fetchone()
            if not row:
                raise HTTPException(404, 'Không tìm thấy thông báo.')
        return {'updated': True}

    @router.post('/devices')
    def register(body: RegisterDevice, user: User):
        token = body.token.get_secret_value()
        key = device_id(token)
        with org.database() as connection:
            connection.execute('''INSERT INTO push_devices(id,uid,token,platform) VALUES(%s,%s,%s,%s)
                ON CONFLICT(id) DO UPDATE SET uid=EXCLUDED.uid,token=EXCLUDED.token,platform=EXCLUDED.platform,updated_at=now()''',
                (key,user.uid,token,body.platform))
            # A browser changing account must not receive the previous account's queued pushes.
            connection.execute('''DELETE FROM push_deliveries d USING notifications n WHERE d.notification_id=n.id
                AND d.device_id=%s AND n.uid<>%s''', (key,user.uid))
        return {'registered': True}

    @router.delete('/devices')
    def unregister(body: DeviceToken, user: User):
        with org.database() as connection:
            connection.execute('DELETE FROM push_devices WHERE id=%s AND uid=%s', (device_id(body.token.get_secret_value()),user.uid))
        return {'deleted': True}

    return router
