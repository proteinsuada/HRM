import pytest
import json
import os
from pathlib import Path
from uuid import uuid4
import psycopg
from psycopg import sql
from alembic import command
from alembic.config import Config


@pytest.fixture(autouse=True)
def isolated_directory(monkeypatch):
    root = Path(__file__).resolve().parents[1]
    url = os.getenv('TEST_DATABASE_URL')
    if not url:
        config_file = root / '.runtime/postgres-test/connection.json'
        if not config_file.exists():
            pytest.fail('Set TEST_DATABASE_URL or run python tools/local_postgres.py --purpose test.')
        url = json.loads(config_file.read_text())['url']
    schema = 'test_' + uuid4().hex
    monkeypatch.setenv('DATABASE_URL', url)
    monkeypatch.setenv('HRM_DATABASE_SCHEMA', schema)
    with psycopg.connect(url, autocommit=True) as connection:
        connection.execute(sql.SQL('CREATE SCHEMA {}').format(sql.Identifier(schema)))
    try:
        command.upgrade(Config(str(root / 'alembic.ini')), 'head')
        yield
    finally:
        with psycopg.connect(url, autocommit=True) as connection:
            connection.execute(sql.SQL('DROP SCHEMA {} CASCADE').format(sql.Identifier(schema)))
