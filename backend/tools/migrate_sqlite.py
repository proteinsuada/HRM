"""Back up SQLite and copy its organization records into PostgreSQL atomically."""
import argparse
from datetime import datetime, timezone
from pathlib import Path
import sqlite3
import sys

from psycopg import sql

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from app.database import database
from app.organization import ensure_employee_code

TABLES = {'regions': ('id', 'code', 'name'),
          'stores': ('id', 'code', 'name', 'address', 'region_id'),
          'assignments': ('uid', 'role', 'region_id', 'store_id')}


def migrate(source, backup_dir=None):
    source = Path(source).resolve()
    if not source.is_file():
        raise RuntimeError('SQLite source file does not exist.')
    backups = Path(backup_dir or ROOT / '.runtime/backups').resolve()
    backups.mkdir(parents=True, exist_ok=True)
    snapshot = backups / f"sqlite-{datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S-%f')}.sqlite3"
    with sqlite3.connect(source.as_uri() + '?mode=ro', uri=True) as original:
        with sqlite3.connect(snapshot) as backup:
            original.backup(backup)
    records = {}
    with sqlite3.connect(snapshot.as_uri() + '?mode=ro', uri=True) as backup:
        if backup.execute('PRAGMA foreign_key_check').fetchall():
            raise RuntimeError('SQLite contains invalid foreign key references.')
        for table, columns in TABLES.items():
            records[table] = backup.execute(f"SELECT {','.join(columns)} FROM {table}").fetchall()

    def read_target(connection, table, columns):
        query = sql.SQL('SELECT {} FROM {}').format(sql.SQL(',').join(map(sql.Identifier, columns)), sql.Identifier(table))
        return [tuple(row[column] for column in columns) for row in connection.execute(query)]

    def same_rows(a, b):
        return {row[0]: row for row in a} == {row[0]: row for row in b}

    with database() as connection:
        connection.execute('LOCK TABLE regions, stores, assignments IN SHARE ROW EXCLUSIVE MODE')
        existing = {table: read_target(connection, table, columns) for table, columns in TABLES.items()}
        if any(existing.values()):
            if not all(same_rows(existing[t], records[t]) for t in TABLES):
                raise RuntimeError('PostgreSQL already has different data. Nothing was overwritten.')
        else:
            for table, columns in TABLES.items():
                if not records[table]:
                    continue
                query = sql.SQL('INSERT INTO {} ({}) VALUES ({})').format(sql.Identifier(table),
                    sql.SQL(',').join(map(sql.Identifier, columns)), sql.SQL(',').join(sql.Placeholder() for _ in columns))
                with connection.cursor() as cursor:
                    cursor.executemany(query, records[table])
            if not all(same_rows(read_target(connection, t, cols), records[t]) for t, cols in TABLES.items()):
                raise RuntimeError('Data verification failed; PostgreSQL import rolled back.')
        for assignment in records['assignments']:
            ensure_employee_code(connection,assignment[0])
    counts = {table: len(rows) for table, rows in records.items()}
    print('Verified PostgreSQL data:', ', '.join(f'{table}={count}' for table, count in counts.items()))
    print(f'SQLite backup retained at: {snapshot}')
    return counts


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--source', type=Path, default=ROOT / '.runtime/hrm.sqlite3')
    migrate(parser.parse_args().source)
