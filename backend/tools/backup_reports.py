"""Back up PostgreSQL and all referenced private report images as one archive."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from zipfile import ZipFile, ZIP_STORED

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from app.database import database, database_url, schema_name
from app.reports import image_path
from psycopg.conninfo import conninfo_to_dict


def backup(destination=None):
    folder=Path(destination or ROOT/'.runtime/backups').resolve()
    folder.mkdir(parents=True,exist_ok=True)
    binary=shutil.which('pg_dump') or str(Path(os.getenv('POSTGRES_BIN',r'C:\Program Files\PostgreSQL\18\bin'))/'pg_dump.exe')
    params=conninfo_to_dict(database_url())
    env=os.environ.copy()
    for field,key in [('host','PGHOST'),('port','PGPORT'),('user','PGUSER'),('password','PGPASSWORD'),('dbname','PGDATABASE'),('sslmode','PGSSLMODE')]:
        if params.get(field): env[key]=params[field]
    name='hrm-'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    archive=folder/(name+'.zip')
    try:
        with database() as connection, tempfile.TemporaryDirectory(prefix='hrm-backup-') as temp:
            connection.execute("SELECT pg_advisory_xact_lock(hashtext('report-media-backup'))")
            present=connection.execute("SELECT to_regclass('report_images') AS t").fetchone()['t']
            images=connection.execute('SELECT id,storage_key FROM report_images ORDER BY id').fetchall() if present else []
            dump=Path(temp)/'database.dump'
            result=subprocess.run([binary,'--format=custom','--no-owner','--no-acl','--schema='+schema_name(),'--file='+str(dump)],
                env=env,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,timeout=180,
                creationflags=subprocess.CREATE_NO_WINDOW if os.name=='nt' else 0)
            if result.returncode:
                raise RuntimeError('pg_dump failed. Check PostgreSQL availability, credentials and version.')
            with ZipFile(archive,'x',compression=ZIP_STORED) as output:
                output.write(dump,'database.dump')
                key_file=Path(os.getenv('HRM_BIOMETRIC_KEY_FILE',str(ROOT/'.runtime/biometric.key')))
                has_biometrics=bool(connection.execute("SELECT to_regclass('face_enrollments') AS t").fetchone()['t'])
                face_count=connection.execute('SELECT count(*) AS n FROM face_enrollments').fetchone()['n'] if has_biometrics else 0
                if face_count and not key_file.is_file():
                    raise RuntimeError('Cannot back up encrypted faces without the biometric vault key.')
                if key_file.is_file():
                    output.write(key_file,'biometrics/biometric.key')
                for image in images:
                    # Only referenced images belong to this database snapshot.
                    # image_path also checks path traversal and configured root.
                    output.write(image_path(image['storage_key']),'report-images/'+image['storage_key'])
                output.writestr('manifest.json',json.dumps({'format':1,'schema':schema_name(),
                    'created_at':datetime.now(timezone.utc).isoformat(),'images':len(images),
                    'biometric_key_included':key_file.is_file()},indent=2))
        return archive
    except Exception:
        archive.unlink(missing_ok=True)
        raise


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--destination',help='Backup output folder (default: backend/.runtime/backups).')
    try:
        print('Created backup:',backup(parser.parse_args().destination))
    except Exception:
        print('Backup failed. Check PostgreSQL tools and private image storage. No incomplete archive was kept.',file=sys.stderr)
        raise SystemExit(1)
