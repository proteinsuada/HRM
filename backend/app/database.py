"""PostgreSQL configuration and transaction boundaries."""
import os
import re
from contextlib import contextmanager
from pathlib import Path

import psycopg
from dotenv import load_dotenv
from psycopg.rows import dict_row

BACKEND_ROOT = Path(__file__).resolve().parents[1]
load_dotenv(BACKEND_ROOT / '.env')


def database_url():
    value = os.getenv('DATABASE_URL', '').strip()
    if not value or not value.startswith(('postgresql://', 'postgresql+psycopg://', 'postgres://')):
        raise RuntimeError('Set a PostgreSQL DATABASE_URL in backend/.env.')
    return value.replace('postgresql+psycopg://', 'postgresql://', 1)


def schema_name():
    value = os.getenv('HRM_DATABASE_SCHEMA', 'public')
    if not re.fullmatch(r'[a-z_][a-z0-9_]{0,62}', value):
        raise RuntimeError('Invalid HRM_DATABASE_SCHEMA.')
    return value


@contextmanager
def database():
    with psycopg.connect(database_url(), row_factory=dict_row, connect_timeout=5,
                         options=f'-c search_path={schema_name()} -c timezone=UTC') as connection:
        yield connection
