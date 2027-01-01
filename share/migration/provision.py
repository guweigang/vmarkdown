"""Run once on the application host with an admin connection in the environment."""
import os, pathlib, secrets, subprocess
os.umask(0o077)
directory=pathlib.Path.home()/'.config'/'markdocx'
directory.mkdir(mode=0o700,parents=True,exist_ok=True)
password=secrets.token_hex(32)
with (directory/'pgpass').open('x') as f:
    f.write(f"markdocx-3289.db.altare.global:26299:markdocx:mdx_share:{password}\n")
sql=f"""BEGIN;
CREATE ROLE mdx_share LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT CONNECTION LIMIT 5 PASSWORD '{password}';
GRANT CONNECT ON DATABASE markdocx TO mdx_share;
ALTER ROLE mdx_share SET search_path=mdx_live,pg_catalog;
ALTER ROLE mdx_share SET statement_timeout='8s';
ALTER ROLE mdx_share SET idle_in_transaction_session_timeout='15s';
COMMIT;"""
r=subprocess.run(['psql','-X','-w','-q','-v','ON_ERROR_STOP=1'],input=sql.encode(),stderr=subprocess.PIPE)
if r.returncode:
    (directory/'pgpass').unlink()
    raise SystemExit('Provision failed')
print('role provisioned')
