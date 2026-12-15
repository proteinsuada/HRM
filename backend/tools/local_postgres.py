"""Start an isolated local PostgreSQL cluster without touching installed services."""
import argparse
import json
import os
from pathlib import Path
import secrets
import subprocess

import psycopg
from psycopg import sql

ROOT = Path(__file__).resolve().parents[1]


def provision(purpose):
    binary = Path(os.getenv('POSTGRES_BIN', r'C:\Program Files\PostgreSQL\18\bin'))
    directory = ROOT / '.runtime' / f'postgres-{purpose}'
    directory.mkdir(parents=True, exist_ok=True)
    config_file = directory / 'credentials.json'
    if config_file.exists():
        config = json.loads(config_file.read_text())
    else:
        config = {'admin_password': secrets.token_urlsafe(32), 'app_password': secrets.token_urlsafe(32)}
        config_file.write_text(json.dumps(config), encoding='utf-8')
    port = 55432 if purpose == 'test' else 5433
    data = directory / 'data'

    def run(name, *arguments, check=True):
        # pg_ctl's Windows launcher may inherit stdout; a file avoids waiting for
        # EOF from a database server that deliberately remains running.
        with (directory / 'pg-tools.log').open('ab') as output:
            result = subprocess.run([str(binary / f'{name}.exe'), *map(str, arguments)],
                                    stdout=output, stderr=subprocess.STDOUT, timeout=45,
                                    creationflags=subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0)
        if check and result.returncode:
            raise RuntimeError(f'{name} failed; see {directory / "pg-tools.log"}.')
        return result

    if not (data / 'PG_VERSION').exists():
        password_file = directory / 'init-password.txt'
        try:
            password_file.write_text(config['admin_password'], encoding='utf-8')
            run('initdb', '-D', data, '-U', 'hrm_cluster_admin', '--encoding=UTF8', '--locale=C',
                '--auth-host=scram-sha-256', '--auth-local=scram-sha-256', f'--pwfile={password_file}')
        finally:
            password_file.unlink(missing_ok=True)
    if run('pg_ctl', '-D', data, 'status', check=False).returncode:
        run('pg_ctl', '-D', data, '-l', directory / 'postgres.log', '-o', f'-h 127.0.0.1 -p {port}', '-w', '-t', '30', 'start')
    dbname = 'hrm_datn_test' if purpose == 'test' else 'hrm_datn'
    username = 'hrm_test' if purpose == 'test' else 'hrm_app'
    with psycopg.connect(host='127.0.0.1', port=port, user='hrm_cluster_admin', password=config['admin_password'],
                         dbname='postgres', autocommit=True) as connection:
        if not connection.execute('SELECT 1 FROM pg_roles WHERE rolname=%s', (username,)).fetchone():
            connection.execute(sql.SQL('CREATE ROLE {} LOGIN PASSWORD {} NOSUPERUSER NOCREATEDB NOCREATEROLE').format(
                sql.Identifier(username), sql.Literal(config['app_password'])))
        if not connection.execute('SELECT 1 FROM pg_database WHERE datname=%s', (dbname,)).fetchone():
            connection.execute(sql.SQL('CREATE DATABASE {} OWNER {}').format(sql.Identifier(dbname), sql.Identifier(username)))
    url = f"postgresql://{username}:{config['app_password']}@127.0.0.1:{port}/{dbname}"
    (directory / 'connection.json').write_text(json.dumps({'url': url}), encoding='utf-8')
    print(f'Isolated PostgreSQL is ready on 127.0.0.1:{port}, database {dbname}.')
    return url


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--purpose', choices=['test', 'development'], default='test')
    provision(parser.parse_args().purpose)
