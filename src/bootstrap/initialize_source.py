"""One-time private Glue bootstrap; only run with approved CSVs in bootstrap/input."""
import io
import json
import re
import secrets
import sys
import tempfile
from pathlib import Path
import boto3
import psycopg2
from psycopg2 import sql
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(sys.argv, ["bucket", "admin_secret", "glue_secret",
                                     "host", "port", "database", "ca_key"])
s3 = boto3.client("s3")
sm = boto3.client("secretsmanager")
bucket = args["bucket"]
def read(key):
    return s3.get_object(Bucket=bucket, Key=key)["Body"].read().decode("utf-8-sig")
def ddl(name):
    # Existing SQL scripts wrap DDL in BEGIN/COMMIT. Own the transaction here.
    return re.sub(r"(?im)^\s*(BEGIN|COMMIT);\s*$", "", read("bootstrap/sql/" + name))
def load(cursor, name):
    statements = read("bootstrap/sql/" + name)
    pattern = r"(?im)^\\copy (public\.terminal360_\w+ \([^\n]+?\)) FROM 'data/source/([\w.]+\.csv)' WITH \(FORMAT CSV, HEADER TRUE, ENCODING 'UTF8'\);"
    matches = re.findall(pattern, statements)
    expected = 5 if name.startswith("03_") else 6
    if len(matches) != expected:
        raise ValueError("Unexpected COPY script shape")
    for target, filename in matches:
        source = read("bootstrap/input/" + filename)
        cursor.copy_expert("COPY " + target + " FROM STDIN WITH (FORMAT CSV, HEADER TRUE)", io.StringIO(source))
        if cursor.rowcount <= 0:
            raise ValueError("Empty source CSV: " + filename)
        print("Loaded", filename, cursor.rowcount, flush=True)

admin = json.loads(sm.get_secret_value(SecretId=args["admin_secret"])["SecretString"])
password = secrets.token_urlsafe(36)
with tempfile.TemporaryDirectory() as temp:
    ca = str(Path(temp) / "ca.pem")
    s3.download_file(bucket, args["ca_key"], ca)
    with psycopg2.connect(host=args["host"], port=args["port"], dbname=args["database"],
                          user=admin["username"], password=admin["password"],
                          sslmode="verify-full", sslrootcert=ca, connect_timeout=15) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT pg_advisory_xact_lock(3602026)")
            cur.execute("SELECT to_regclass('public.terminal360_dim_terminal')")
            if cur.fetchone()[0] is not None:
                raise RuntimeError("Source already exists; do not rerun initial load. Inspect existing data.")
            for filename in ["01_create_dimension_tables.sql","02_create_fact_tables.sql"]:
                cur.execute(ddl(filename))
            for filename in ["03_load_dimension_tables.sql","04_load_fact_tables.sql"]:
                load(cur, filename)
            for filename in ["06_create_timestamp_triggers.sql","08_create_watermark_table.sql","09_create_incremental_indexes.sql"]:
                cur.execute(ddl(filename))
            cur.execute("SELECT 1 FROM pg_roles WHERE rolname = 'terminal360_glue'")
            if cur.fetchone():
                cur.execute(sql.SQL("ALTER ROLE terminal360_glue LOGIN PASSWORD %s"), (password,))
            else:
                cur.execute(sql.SQL("CREATE ROLE terminal360_glue LOGIN NOINHERIT PASSWORD %s"), (password,))
            cur.execute(sql.SQL("GRANT CONNECT ON DATABASE {} TO terminal360_glue").format(sql.Identifier(args["database"])))
            cur.execute("GRANT USAGE ON SCHEMA public TO terminal360_glue")
            cur.execute("SELECT table_name FROM public.terminal360_etl_watermark")
            tables = [row[0] for row in cur.fetchall()]
            if len(tables) != 11:
                raise RuntimeError("Expected eleven source tables")
            for table in tables:
                cur.execute(sql.SQL("GRANT SELECT ON public.{} TO terminal360_glue").format(sql.Identifier(table)))
            cur.execute("GRANT SELECT, UPDATE ON public.terminal360_etl_watermark TO terminal360_glue")
            # Write before commit: a failed DB commit leaves an unusable secret, but a subsequent
            # clean bootstrap can replace it. No secret value is stored in Terraform state.
            sm.put_secret_value(SecretId=args["glue_secret"], SecretString=json.dumps({
                "username": "terminal360_glue", "password": password, "host": args["host"],
                "port": int(args["port"]), "dbname": args["database"], "engine": "postgres"}))
    conn.close()
print("SOURCE BOOTSTRAP COMPLETE", flush=True)
