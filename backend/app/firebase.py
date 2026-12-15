import json
import os
import subprocess
from datetime import datetime, timedelta
from functools import lru_cache
from pathlib import Path

import firebase_admin
from firebase_admin import credentials
from google.auth.credentials import Credentials
from google.auth.exceptions import RefreshError


class LocalCliCredentials(Credentials):
    """Explicit local-development credentials; never exposed through HTTP."""

    def refresh(self, request):
        helper = Path(__file__).resolve().parents[1] / 'tools/firebase_cli_token.cjs'
        result = subprocess.run(
            ['node', str(helper)], capture_output=True, text=True, timeout=40,
            creationflags=subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0,
        )
        if result.returncode:
            raise RefreshError('Firebase CLI authentication unavailable.')
        try:
            data = json.loads(result.stdout)
            self.token = data['token']
            self.expiry = datetime.utcnow() + timedelta(seconds=int(data['expires_in']) - 60)
        except (ValueError, KeyError) as error:
            raise RefreshError('Firebase CLI credentials unavailable.') from error


class LocalCliCertificate(credentials.Base):
    def __init__(self):
        self._credential = LocalCliCredentials()

    def get_credential(self):
        return self._credential


@lru_cache
def firebase_app():
    credential = (LocalCliCertificate() if os.getenv('HRM_USE_FIREBASE_CLI') == 'true'
                  else credentials.ApplicationDefault())
    return firebase_admin.initialize_app(
        credential, {'projectId': os.getenv('FIREBASE_PROJECT_ID', 'hrm-datn-640d8')},
        name='hrm-api',
    )
