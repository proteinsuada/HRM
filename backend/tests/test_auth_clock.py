"""Exercise the real Firebase JWT verifier with signed tokens and a fixed clock."""
import json
from datetime import datetime, timezone
from types import SimpleNamespace

import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from firebase_admin import auth, _token_gen
from google.auth import _helpers, crypt, jwt

from app import main
from test_employees import api


@pytest.fixture(scope='module')
def signing_keys():
    key=rsa.generate_private_key(public_exponent=65537,key_size=2048)
    private=key.private_bytes(serialization.Encoding.PEM,serialization.PrivateFormat.PKCS8,serialization.NoEncryption())
    public=key.public_key().public_bytes(serialization.Encoding.PEM,serialization.PublicFormat.SubjectPublicKeyInfo)
    return crypt.RSASigner.from_string(private,key_id='test-key'),public.decode()


@pytest.fixture
def signed_api(api,monkeypatch,signing_keys):
    client,users=api
    signer,public=signing_keys
    clock=datetime(2026,12,16,12,0,0,tzinfo=timezone.utc)
    monkeypatch.setattr(_helpers,'utcnow',lambda: clock)
    verifier=_token_gen.TokenVerifier(SimpleNamespace(options={},project_id='test-project'))
    verifier.request=lambda *args,**kwargs: SimpleNamespace(status=200,data=json.dumps({'test-key':public}).encode())
    def verify(token,**kwargs):
        assert kwargs['check_revoked'] is True
        return verifier.verify_id_token(token,clock_skew_seconds=kwargs.get('clock_skew_seconds',0))
    monkeypatch.setattr(auth,'verify_id_token',verify)
    def token(uid='admin',*,iat_offset=0,expires_offset=3600,project='test-project',invalid_signature=False):
        epoch=int(clock.timestamp())
        data={**users[uid].custom_claims,'sub':uid,'aud':project,'iss':'https://securetoken.google.com/'+project,
              'iat':epoch+iat_offset,'exp':epoch+expires_offset,'auth_time':epoch}
        value=jwt.encode(signer,data).decode()
        if invalid_signature:
            parts=value.split('.')
            parts[2]=('A' if parts[2][0]!='A' else 'B')+parts[2][1:]
            value='.'.join(parts)
        return value
    return client,users,token


@pytest.mark.parametrize('path',['/api/me','/api/admin/employees'])
@pytest.mark.parametrize('options,expected',[
    ({'iat_offset':0},200),({'iat_offset':1},200),({'iat_offset':5},200),
    ({'iat_offset':6},401),({'iat_offset':-3600,'expires_offset':-6},401),
    ({'project':'another-project'},401),({'invalid_signature':True},401),
])
def test_small_clock_drift_is_tolerated_but_invalid_tokens_are_rejected(signed_api,path,options,expected):
    client,_,token=signed_api
    response=client.get(path,headers={'Authorization':'Bearer '+token(**options)})
    assert response.status_code==expected


@pytest.mark.parametrize('path',['/api/me','/api/admin/employees'])
@pytest.mark.parametrize('blocked',['revoked','disabled','inactive'])
def test_clock_allowance_never_reenables_blocked_accounts(signed_api,monkeypatch,path,blocked):
    client,users,token=signed_api
    encoded=token(iat_offset=1)
    if blocked=='revoked':
        def revoked(*args,**kwargs):
            assert kwargs['check_revoked'] is True
            raise auth.RevokedIdTokenError('Revoked for test')
        monkeypatch.setattr(auth,'verify_id_token',revoked)
    elif blocked=='disabled':
        users['admin'].disabled=True
    else:
        users['admin'].custom_claims['active']=False
    response=client.get(path,headers={'Authorization':'Bearer '+encoded})
    assert response.status_code in (401,403)
