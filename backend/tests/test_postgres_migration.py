import sqlite3
import hashlib
import pytest
import psycopg

from app.database import database
from tools.migrate_sqlite import migrate


def old_database(tmp_path):
    source = tmp_path / 'original.sqlite3'
    with sqlite3.connect(source) as connection:
        connection.executescript('''
          CREATE TABLE regions(id TEXT PRIMARY KEY,code TEXT,name TEXT);
          CREATE TABLE stores(id TEXT PRIMARY KEY,code TEXT,name TEXT,address TEXT,region_id TEXT REFERENCES regions(id));
          CREATE TABLE assignments(uid TEXT PRIMARY KEY,role TEXT,region_id TEXT REFERENCES regions(id),store_id TEXT REFERENCES stores(id));
        ''')
        connection.execute('INSERT INTO regions VALUES(?,?,?)', ('south', 'SOUTH', 'Miền Nam'))
        connection.execute('INSERT INTO stores VALUES(?,?,?,?,?)', ('q7', 'Q7', 'Điện máy Quận 7', 'Đường Nguyễn Thị Thập', 'south'))
        connection.execute('INSERT INTO assignments VALUES(?,?,?,?)', ('firebase-uid-existing', 'employee', None, 'q7'))
    return source


def test_import_preserves_ids_unicode_assignments_and_sqlite_backup(tmp_path):
    source = old_database(tmp_path)
    before = hashlib.sha256(source.read_bytes()).digest()
    assert migrate(source, tmp_path / 'backups') == {'regions': 1, 'stores': 1, 'assignments': 1}
    assert hashlib.sha256(source.read_bytes()).digest() == before
    assert len(list((tmp_path / 'backups').glob('*.sqlite3'))) == 1
    with database() as connection:
        assert connection.execute('SELECT name FROM stores').fetchone()['name'] == 'Điện máy Quận 7'
        assert connection.execute('SELECT uid FROM assignments').fetchone()['uid'] == 'firebase-uid-existing'
    # Re-running exactly the same import neither duplicates nor overwrites data.
    assert migrate(source, tmp_path / 'backups')['assignments'] == 1


def test_import_refuses_to_overwrite_different_postgres_records(tmp_path):
    source = old_database(tmp_path)
    with database() as connection:
        connection.execute("INSERT INTO regions VALUES('existing','EXISTING','Existing')")
    with pytest.raises(RuntimeError, match='Nothing was overwritten'):
        migrate(source, tmp_path / 'backups')
    with database() as connection:
        assert connection.execute('SELECT id FROM regions').fetchall() == [{'id': 'existing'}]
        assert not connection.execute('SELECT * FROM stores').fetchall()


def test_postgres_enforces_case_insensitive_codes_and_foreign_keys():
    with database() as connection:
        connection.execute("INSERT INTO regions VALUES('a','CODE','Region A')")
    with pytest.raises(psycopg.errors.UniqueViolation):
        with database() as connection:
            connection.execute("INSERT INTO regions VALUES('b','code','Region B')")
    with pytest.raises(psycopg.errors.ForeignKeyViolation):
        with database() as connection:
            connection.execute("INSERT INTO stores VALUES('x','X1','Store X','Address','missing')")


def test_failed_import_rolls_back_all_inserted_tables(tmp_path):
    source = old_database(tmp_path)
    # Original SQLite table lacks the new PostgreSQL scope check.
    with sqlite3.connect(source) as connection:
        connection.execute("UPDATE assignments SET role='invalid-role'")
    with pytest.raises(psycopg.errors.CheckViolation):
        migrate(source, tmp_path / 'backups')
    with database() as connection:
        assert not connection.execute('SELECT * FROM regions').fetchall()
        assert not connection.execute('SELECT * FROM stores').fetchall()
