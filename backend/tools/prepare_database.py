"""Create the configured PostgreSQL database when permitted, then apply migrations."""
from pathlib import Path
import sys

from alembic import command
from alembic.config import Config
import psycopg
from psycopg import sql
from psycopg.conninfo import conninfo_to_dict, make_conninfo
from sqlalchemy.exc import SQLAlchemyError

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from app.database import database_url


def prepare():
    url = database_url()
    local = ROOT / '.runtime/postgres-development/connection.json'
    if local.exists():
        import json
        if json.loads(local.read_text())['url'] == url:
            from local_postgres import provision
            provision('development')
    try:
        with psycopg.connect(url, connect_timeout=5):
            pass
    except psycopg.OperationalError as original_error:
        params = conninfo_to_dict(url)
        dbname = params.get('dbname')
        if not dbname:
            raise RuntimeError('DATABASE_URL must specify the target database.') from None
        with psycopg.connect(make_conninfo(url, dbname='postgres'), autocommit=True, connect_timeout=5) as connection:
            if connection.execute('SELECT 1 FROM pg_database WHERE datname=%s', (dbname,)).fetchone():
                raise original_error
            connection.execute(sql.SQL('CREATE DATABASE {}').format(sql.Identifier(dbname)))
        print('Created the configured PostgreSQL database.')
    command.upgrade(Config(str(ROOT / 'alembic.ini')), 'head')
    print('PostgreSQL schema is up to date.')


if __name__ == '__main__':
    try:
        prepare()
    except (psycopg.Error, SQLAlchemyError, RuntimeError):
        print('PostgreSQL setup failed. Check DATABASE_URL, server availability and database permissions.', file=sys.stderr)
        raise SystemExit(1)
