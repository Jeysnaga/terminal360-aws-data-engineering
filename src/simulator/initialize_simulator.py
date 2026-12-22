import sys
import json
import boto3
import psycopg2
import tempfile
import secrets as secure_random

from pathlib import Path
from contextlib import closing
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(
    sys.argv,
    [
        "bucket", "ca_key", "admin_secret_arn",
        "simulator_secret_arn", "db_host",
        "db_port", "db_name"
    ]
)

s3 = boto3.client("s3")
sm = boto3.client("secretsmanager")

admin = json.loads(
    sm.get_secret_value(
        SecretId=args["admin_secret_arn"]
    )["SecretString"]
)

try:
    simulator = json.loads(
        sm.get_secret_value(
            SecretId=args["simulator_secret_arn"]
        )["SecretString"]
    )

except sm.exceptions.ResourceNotFoundException:
    simulator = {
        "username": "terminal360_simulator",
        "password": secure_random.token_urlsafe(32),
        "host": args["db_host"],
        "port": int(args["db_port"]),
        "dbname": args["db_name"],
        "engine": "postgres"
    }

    sm.put_secret_value(
        SecretId=args["simulator_secret_arn"],
        SecretString=json.dumps(simulator)
    )

if simulator["username"] != "terminal360_simulator":
    raise RuntimeError("Unexpected simulator username")


def connect(credentials, ca_file):
    return psycopg2.connect(
        host=args["db_host"],
        port=args["db_port"],
        dbname=args["db_name"],
        user=credentials["username"],
        password=credentials["password"],
        sslmode="verify-full",
        sslrootcert=ca_file,
        connect_timeout=10
    )


with tempfile.TemporaryDirectory() as temp_dir:

    ca_file = str(Path(temp_dir) / "rds-ca-bundle.pem")

    s3.download_file(args["bucket"], args["ca_key"], ca_file)

    with closing(connect(admin, ca_file)) as conn:
        with conn:
            with conn.cursor() as cursor:

                cursor.execute("""
                    SELECT 1 FROM pg_roles
                    WHERE rolname = 'terminal360_simulator'
                """)

                if cursor.fetchone() is None:
                    cursor.execute("""
                        CREATE ROLE terminal360_simulator
                        LOGIN NOINHERIT PASSWORD %s
                    """, (simulator["password"],))
                else:
                    cursor.execute("""
                        ALTER ROLE terminal360_simulator
                        LOGIN PASSWORD %s
                    """, (simulator["password"],))

                cursor.execute("""
                    GRANT CONNECT ON DATABASE terminal360_db
                    TO terminal360_simulator
                """)

                cursor.execute("""
                    GRANT USAGE ON SCHEMA public
                    TO terminal360_simulator
                """)

                cursor.execute("""
                    GRANT SELECT, INSERT
                    ON public.terminal360_fact_product_movements
                    TO terminal360_simulator
                """)

                cursor.execute("""
                    GRANT UPDATE (mass_mt)
                    ON public.terminal360_fact_product_movements
                    TO terminal360_simulator
                """)

    print("SUCCESS: Restricted simulator user configured", flush=True)

    with closing(connect(simulator, ca_file)) as conn:
        with conn:
            with conn.cursor() as cursor:

                cursor.execute("""
                    SELECT updated_at
                    FROM public.terminal360_fact_product_movements
                    WHERE event_id = 'EVT0000001'
                    FOR UPDATE
                """)

                original = cursor.fetchone()

                if original is None:
                    raise RuntimeError("Template event not found")

                cursor.execute("""
                    INSERT INTO public.terminal360_fact_product_movements (
                        event_id, report_month, event_date,
                        terminal, site, customer_id, tank_id,
                        order_id, transport_id, product,
                        activity, movement, mass_mt,
                        throughput_flag, data_source, date_precision
                    )
                    SELECT
                        'SIM_TEST_0000001',
                        report_month, event_date,
                        terminal, site, customer_id, tank_id,
                        'SIM_ORDER_0001', 'SIM_TRANSPORT_0001',
                        product, activity, movement, mass_mt,
                        throughput_flag, 'SIMULATOR_TEST', date_precision
                    FROM public.terminal360_fact_product_movements
                    WHERE event_id = 'EVT0000001'
                """)

                if cursor.rowcount != 1:
                    raise RuntimeError("Expected one inserted record")

                cursor.execute("""
                    UPDATE public.terminal360_fact_product_movements
                    SET mass_mt = mass_mt
                    WHERE event_id = 'EVT0000001'
                    RETURNING updated_at
                """)

                updated = cursor.fetchone()

                if updated is None or updated[0] <= original[0]:
                    raise RuntimeError("Timestamp trigger did not advance")

    print("SUCCESS: 1 synthetic record inserted", flush=True)
    print("SUCCESS: 1 existing record timestamp updated", flush=True)
    print("===== SIMULATOR TEST COMPLETE =====", flush=True)
