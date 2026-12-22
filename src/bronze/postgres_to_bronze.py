import sys
import json
import boto3

from datetime import datetime, timezone
from pyspark.context import SparkContext
from pyspark import StorageLevel
from pyspark.sql import functions as F
from awsglue.context import GlueContext
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(
    sys.argv,
    ["bucket", "connection_name"]
)

sc = SparkContext.getOrCreate()
glue_context = GlueContext(sc)
spark = glue_context.spark_session

spark.conf.set("spark.sql.session.timeZone", "UTC")

BUCKET = args["bucket"]
CONNECTION = args["connection_name"]
RUN_ID = args["JOB_RUN_ID"]
INGESTION_DATE = datetime.now(timezone.utc).date().isoformat()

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

manifest = {
    "run_id": RUN_ID,
    "ingestion_date": INGESTION_DATE,
    "load_type": "FULL",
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


def extract_table(table_name):

    print(f"EXTRACTING: {table_name}", flush=True)

    source = glue_context.create_dynamic_frame.from_options(
        connection_type="postgresql",
        connection_options={
            "useConnectionProperties": "true",
            "connectionName": CONNECTION,
            "dbtable": f"public.{table_name}"
        }
    )

    df = source.toDF().persist(StorageLevel.MEMORY_AND_DISK)

    try:
        stats = df.agg(
            F.count("*").alias("row_count"),
            F.max("updated_at").alias("max_updated_at")
        ).first()

        source_count = stats["row_count"]

        target_path = (
            f"s3://{BUCKET}/bronze/{table_name}/"
            f"ingestion_date={INGESTION_DATE}/"
            f"run_id={RUN_ID}/"
        )

        df.write.mode("errorifexists") \
            .option("compression", "snappy") \
            .parquet(target_path)

        target_count = spark.read.parquet(target_path).count()

        if source_count != target_count:
            raise RuntimeError(
                f"Record count mismatch for {table_name}"
            )

        print(
            f"PASS: {table_name}: "
            f"source={source_count}, target={target_count}",
            flush=True
        )

        return {
            "table": table_name,
            "source_count": source_count,
            "target_count": target_count,
            "max_updated_at": stats["max_updated_at"],
            "target_path": target_path,
            "status": "SUCCESS"
        }

    finally:
        df.unpersist()


try:
    print("===== TERMINAL360 BRONZE FULL LOAD =====", flush=True)

    for table_name in TABLES:
        manifest["tables"].append(extract_table(table_name))

    manifest["status"] = "SUCCESS"
    manifest["total_rows"] = sum(
        table["target_count"] for table in manifest["tables"]
    )

    save_audit()

    print(f"TABLES EXTRACTED: {len(TABLES)}", flush=True)
    print(f"TOTAL ROWS: {manifest['total_rows']}", flush=True)
    print("===== BRONZE FULL LOAD COMPLETE =====", flush=True)

except Exception as error:
    manifest["status"] = "FAILED"
    manifest["error_type"] = type(error).__name__

    try:
        save_audit()
    except Exception as audit_error:
        print(f"AUDIT ERROR: {type(audit_error).__name__}", flush=True)

    raise

