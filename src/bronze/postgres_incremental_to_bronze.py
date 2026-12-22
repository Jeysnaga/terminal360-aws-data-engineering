import sys
import json
import boto3
import psycopg2
import tempfile

from pathlib import Path
from datetime import datetime, timezone, timedelta
from pyspark.context import SparkContext
from pyspark import StorageLevel
from awsglue.context import GlueContext
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(
    sys.argv,
    [
        "bucket", "connection_name", "secret_arn",
        "ca_key", "lookback_seconds"
    ]
)

sc = SparkContext.getOrCreate()
glue_context = GlueContext(sc)
spark = glue_context.spark_session

spark.conf.set("spark.sql.session.timeZone", "UTC")

BUCKET = args["bucket"]
RUN_ID = args["JOB_RUN_ID"]
CONNECTION = args["connection_name"]
LOOKBACK = int(args["lookback_seconds"])
INGESTION_DATE = datetime.now(timezone.utc).date().isoformat()

if LOOKBACK < 0:
    raise ValueError("Lookback must not be negative")

TABLES = [
    "terminal360_dim_customer",
    "terminal360_dim_date",
    "terminal360_dim_product",
    "terminal360_dim_tank",
    "terminal360_dim_terminal",
    "terminal360_fact_electricity",
    "terminal360_fact_finance",
    "terminal360_fact_product_movements",
    "terminal360_fact_reported_throughput",
    "terminal360_fact_solar",
    "terminal360_fact_tank_occupancy"
]

s3 = boto3.client("s3")
secrets = boto3.client("secretsmanager")

manifest = {
    "run_id": RUN_ID,
    "ingestion_date": INGESTION_DATE,
    "load_type": "INCREMENTAL",
    "lookback_seconds": LOOKBACK,
    "status": "RUNNING",
    "tables": []
}


def save_audit():
    s3.put_object(
        Bucket=BUCKET,
        Key=f"audit/bronze/run_id={RUN_ID}/manifest.json",
        Body=json.dumps(manifest, indent=2, default=str),
        ContentType="application/json"
    )


def extract_table(cursor, table, watermark, cutoff):

    lower_bound = watermark - timedelta(seconds=LOOKBACK)
    operator = ">=" if LOOKBACK > 0 else ">"

    cursor.execute(
        f"""
        SELECT COUNT(*)
        FROM public.{table}
        WHERE updated_at {operator} %s
          AND updated_at <= %s
        """,
        (lower_bound, cutoff)
    )

    expected_count = cursor.fetchone()[0]

    result = {
        "table": table,
        "previous_watermark": watermark,
        "lower_bound": lower_bound,
        "new_watermark": cutoff,
        "source_count": expected_count,
        "target_count": 0,
        "target_path": None,
        "status": "SUCCESS"
    }

    if expected_count == 0:
        print(f"NO CHANGES: {table}", flush=True)
        return result

    query = f"""
        SELECT *
        FROM public.{table}
        WHERE updated_at {operator}
            TIMESTAMPTZ '{lower_bound.isoformat()}'
          AND updated_at <=
            TIMESTAMPTZ '{cutoff.isoformat()}'
    """

    source = glue_context.create_dynamic_frame.from_options(
        connection_type="postgresql",
        connection_options={
            "useConnectionProperties": "true",
            "connectionName": CONNECTION,
            "dbtable": f"public.{table}",
            "sampleQuery": query
        }
    )

    df = source.toDF().persist(StorageLevel.MEMORY_AND_DISK)

    try:
        extracted_count = df.count()

        if extracted_count != expected_count:
            raise RuntimeError(f"Source count mismatch: {table}")

        target_path = (
            f"s3://{BUCKET}/bronze/{table}/"
            f"ingestion_date={INGESTION_DATE}/"
            f"run_id={RUN_ID}/"
        )

        df.write.mode("errorifexists") \
            .option("compression", "snappy") \
            .parquet(target_path)

        target_count = spark.read.parquet(target_path).count()

        if target_count != extracted_count:
            raise RuntimeError(f"Target count mismatch: {table}")

        result["target_count"] = target_count
        result["target_path"] = target_path

        print(
            f"PASS: {table}: {target_count} records",
            flush=True
        )

        return result

    finally:
        df.unpersist()


credentials = json.loads(
    secrets.get_secret_value(
        SecretId=args["secret_arn"]
    )["SecretString"]
)

audit_saved = False

with tempfile.TemporaryDirectory() as temp_dir:

    ca_file = str(Path(temp_dir) / "rds-ca-bundle.pem")

    s3.download_file(BUCKET, args["ca_key"], ca_file)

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

                cursor.execute("""
                    SELECT table_name, last_watermark, last_run_status
                    FROM public.terminal360_etl_watermark
                    ORDER BY table_name
                    FOR UPDATE
                """)

                checkpoint_rows = cursor.fetchall()

                watermarks = {
                    row[0]: row[1]
                    for row in checkpoint_rows
                    if row[2] == "SUCCESS"
                }

                if set(watermarks) != set(TABLES):
                    raise RuntimeError("Watermarks not initialised")

                cursor.execute("SELECT clock_timestamp()")
                cutoff = cursor.fetchone()[0]

                manifest["cutoff"] = cutoff

                for table in TABLES:

                    if cutoff < watermarks[table]:
                        raise RuntimeError("Invalid watermark range")

                    result = extract_table(
                        cursor,
                        table,
                        watermarks[table],
                        cutoff
                    )

                    manifest["tables"].append(result)

                manifest["total_rows"] = sum(
                    t["target_count"] for t in manifest["tables"]
                )

                manifest["status"] = "SUCCESS"

                save_audit()
                audit_saved = True

                for result in manifest["tables"]:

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
                          AND last_watermark = %s
                        """,
                        (
                            cutoff,
                            RUN_ID,
                            result["target_count"],
                            result["table"],
                            result["previous_watermark"]
                        )
                    )

                    if cursor.rowcount != 1:
                        raise RuntimeError("Watermark update conflict")

        print("SUCCESS: All watermarks committed", flush=True)
        print(f"TOTAL ROWS: {manifest['total_rows']}", flush=True)
        print("===== INCREMENTAL LOAD COMPLETE =====", flush=True)

    except Exception as error:

        if not audit_saved:
            manifest["status"] = "FAILED"
            manifest["error_type"] = type(error).__name__

            try:
                save_audit()
            except Exception:
                print("Could not write failure audit", flush=True)

        raise

    finally:
        conn.close()
