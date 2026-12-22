import sys
import json
import boto3
import psycopg2
import tempfile

from pathlib import Path
from datetime import datetime, timezone
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(
    sys.argv,
    ["bucket", "manifest_key", "secret_arn", "ca_key"]
)

s3 = boto3.client("s3")
secrets = boto3.client("secretsmanager")

manifest = json.loads(
    s3.get_object(
        Bucket=args["bucket"],
        Key=args["manifest_key"]
    )["Body"].read()
)

tables = manifest["tables"]

if manifest["status"] != "SUCCESS":
    raise RuntimeError("Bronze load was not successful")

if manifest["load_type"] != "FULL":
    raise RuntimeError("Expected a full load manifest")

if len(tables) != 11 or len({t["table"] for t in tables}) != 11:
    raise RuntimeError("Expected 11 unique tables")

for table in tables:
    if (
        table["status"] != "SUCCESS"
        or table["source_count"] != table["target_count"]
        or not table["max_updated_at"]
    ):
        raise RuntimeError("Manifest validation failed")

if sum(t["target_count"] for t in tables) != manifest["total_rows"]:
    raise RuntimeError("Manifest total does not match")

credentials = json.loads(
    secrets.get_secret_value(
        SecretId=args["secret_arn"]
    )["SecretString"]
)

with tempfile.TemporaryDirectory() as temp_dir:

    ca_file = str(Path(temp_dir) / "rds-ca-bundle.pem")

    s3.download_file(
        args["bucket"],
        args["ca_key"],
        ca_file
    )

    conn = psycopg2.connect(
        host=credentials["host"],
        port=credentials["port"],
        dbname=credentials["dbname"],
        user=credentials["username"],
        password=credentials["password"],
        sslmode="verify-full",
        sslrootcert=ca_file,
        connect_timeout=10
    )

    try:
        with conn:
            with conn.cursor() as cursor:

                for table in tables:

                    watermark = datetime.fromisoformat(
                        table["max_updated_at"]
                    )

                    if watermark.tzinfo is None:
                        watermark = watermark.replace(
                            tzinfo=timezone.utc
                        )

                    cursor.execute(
                        """
                        UPDATE public.terminal360_etl_watermark
                        SET last_watermark = %s,
                            last_run_id = %s,
                            last_run_status = 'SUCCESS',
                            last_rows_extracted = %s,
                            last_successful_run = CURRENT_TIMESTAMP,
                            updated_at = CURRENT_TIMESTAMP
                        WHERE table_name = %s
                          AND last_run_status = 'PENDING'
                          AND last_watermark =
                              TIMESTAMPTZ '1900-01-01 00:00:00+00'
                        """,
                        (
                            watermark,
                            manifest["run_id"],
                            table["target_count"],
                            table["table"]
                        )
                    )

                    if cursor.rowcount != 1:
                        raise RuntimeError(
                            f"Unexpected watermark state: {table['table']}"
                        )

        print("SUCCESS: All 11 watermarks initialised", flush=True)

    finally:
        conn.close()
