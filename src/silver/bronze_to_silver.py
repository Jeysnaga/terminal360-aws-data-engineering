import sys
import json
import uuid
from datetime import datetime, timezone

import boto3

from awsglue.utils import getResolvedOptions
from awsglue.context import GlueContext
from awsglue.job import Job
from pyspark.context import SparkContext
from pyspark.sql import functions as F
from pyspark.sql.window import Window
from pyspark.sql.types import StringType, TimestampType

args = getResolvedOptions(sys.argv, ["JOB_NAME", "bucket"])

BUCKET = args["bucket"]
RUN_ID = str(uuid.uuid4())

s3 = boto3.client("s3")

sc = SparkContext.getOrCreate()
glue_context = GlueContext(sc)
spark = glue_context.spark_session

spark.conf.set("spark.sql.session.timeZone", "UTC")

job = Job(glue_context)
job.init(args["JOB_NAME"], args)

PRIMARY_KEYS = {
    "terminal360_dim_customer": ["customer_id"],
    "terminal360_dim_date": ["date"],
    "terminal360_dim_product": ["product"],
    "terminal360_dim_tank": ["tank_id"],
    "terminal360_dim_terminal": ["terminal_id"],
    "terminal360_fact_electricity": [
        "month", "terminal", "site"
    ],
    "terminal360_fact_finance": [
        "month", "terminal", "metric"
    ],
    "terminal360_fact_product_movements": ["event_id"],
    "terminal360_fact_reported_throughput": ["throughput_id"],
    "terminal360_fact_solar": [
        "month", "terminal", "site"
    ],
    "terminal360_fact_tank_occupancy": [
        "month", "terminal"
    ]
}


def write_json(key, payload):
    s3.put_object(
        Bucket=BUCKET,
        Key=key,
        Body=json.dumps(payload, indent=2).encode("utf-8"),
        ContentType="application/json"
    )


def discover_bronze_manifests():
    sources = {table: [] for table in PRIMARY_KEYS}
    manifest_keys = []

    paginator = s3.get_paginator("list_objects_v2")

    for page in paginator.paginate(
        Bucket=BUCKET,
        Prefix="audit/bronze/"
    ):
        for obj in page.get("Contents", []):
            key = obj["Key"]

            if not key.endswith("/manifest.json"):
                continue

            response = s3.get_object(
                Bucket=BUCKET,
                Key=key
            )

            manifest = json.loads(
                response["Body"].read()
            )

            if manifest.get("status") != "SUCCESS":
                continue

            entries = manifest["tables"]

            if (
                len(entries) != len(PRIMARY_KEYS)
                or {e["table"] for e in entries}
                != set(PRIMARY_KEYS)
            ):
                raise RuntimeError(
                    f"Invalid table list in {key}"
                )

            for entry in entries:
                table = entry["table"]
                source_count = int(entry["source_count"])
                target_count = int(entry["target_count"])

                if (
                    entry["status"] != "SUCCESS"
                    or source_count != target_count
                    or target_count < 0
                ):
                    raise RuntimeError(
                        f"Invalid reconciliation: {table}"
                    )

                if target_count == 0:
                    continue

                path = entry.get("target_path")

                expected_prefix = (
                    f"s3://{BUCKET}/bronze/{table}/"
                )

                if (
                    not path
                    or not path.startswith(expected_prefix)
                ):
                    raise RuntimeError(
                        f"Invalid Bronze path: {table}"
                    )

                sources[table].append({
                    "path": path,
                    "count": target_count
                })

            manifest_keys.append(key)

    if not manifest_keys:
        raise RuntimeError("No successful Bronze manifests")

    return sources, manifest_keys


def schema_signature(df):
    return {
        field.name: field.dataType.simpleString()
        for field in df.schema.fields
    }


def read_bronze(table, inputs):
    combined = None
    expected_schema = None
    input_count = 0
    seen_paths = set()

    if not inputs:
        raise RuntimeError(
            f"No Bronze records available: {table}"
        )

    for item in inputs:
        path = item["path"]

        if path in seen_paths:
            raise RuntimeError(
                f"Duplicate manifest reference: {path}"
            )

        seen_paths.add(path)

        df = spark.read.parquet(path)

        actual_count = df.count()

        if actual_count != item["count"]:
            raise RuntimeError(
                f"Bronze count mismatch: {table}"
            )

        signature = schema_signature(df)

        if combined is None:
            combined = df
            expected_schema = signature
        else:
            if signature != expected_schema:
                raise RuntimeError(
                    f"Schema drift detected: {table}"
                )

            combined = combined.unionByName(df)

        input_count += actual_count

    return combined, input_count


def transform_table(table, inputs):
    keys = PRIMARY_KEYS[table]

    df, input_count = read_bronze(
        table,
        inputs
    )

    required = keys + ["created_at", "updated_at"]

    missing = [
        column for column in required
        if column not in df.columns
    ]

    if missing:
        raise RuntimeError(
            f"Missing columns in {table}: {missing}"
        )

    for column in ["created_at", "updated_at"]:
        if not isinstance(
            df.schema[column].dataType,
            TimestampType
        ):
            raise RuntimeError(
                f"Invalid timestamp type: {table}.{column}"
            )

    invalid = (
        F.col("created_at").isNull()
        | F.col("updated_at").isNull()
        | (
            F.col("updated_at")
            < F.col("created_at")
        )
    )

    for key in keys:
        invalid = invalid | F.col(key).isNull()

        if isinstance(
            df.schema[key].dataType,
            StringType
        ):
            invalid = invalid | (
                F.length(F.trim(F.col(key))) == 0
            )

    rejected = df.filter(invalid)
    rejected_count = rejected.count()

    quarantine_path = (
        f"s3://{BUCKET}/quarantine/silver/"
        f"{table}/run_id={RUN_ID}/"
    )

    if rejected_count > 0:
        rejected.withColumn(
            "_dq_error",
            F.lit("INVALID_PRIMARY_KEY_OR_TIMESTAMP")
        ).write.mode(
            "errorifexists"
        ).parquet(quarantine_path)

        raise RuntimeError(
            f"Critical data quality failure: "
            f"{table}, rejected={rejected_count}"
        )

    payload_columns = [
        F.col(c) for c in sorted(df.columns)
    ]

    hashed = df.withColumn(
        "_record_hash",
        F.sha2(
            F.to_json(
                F.struct(*payload_columns),
                {"ignoreNullFields": "false"}
            ),
            256
        )
    )

    conflicts = (
        hashed.groupBy(*(keys + ["updated_at"]))
        .agg(
            F.countDistinct("_record_hash")
            .alias("versions")
        )
        .filter(F.col("versions") > 1)
    )

    if conflicts.limit(1).count() > 0:
        (
            df.join(
                conflicts.select(
                    *(keys + ["updated_at"])
                ),
                keys + ["updated_at"],
                "inner"
            )
            .withColumn(
                "_dq_error",
                F.lit("CONFLICTING_RECORD_VERSIONS")
            )
            .write.mode("errorifexists")
            .parquet(quarantine_path)
        )

        raise RuntimeError(
            f"Conflicting versions detected: {table}"
        )

    window = Window.partitionBy(
        *keys
    ).orderBy(
        F.col("updated_at").desc(),
        F.col("_record_hash").desc()
    )

    silver = (
        hashed.withColumn(
            "_row_number",
            F.row_number().over(window)
        )
        .filter(F.col("_row_number") == 1)
        .drop("_row_number", "_record_hash")
    )

    target_count = silver.count()

    superseded_count = (
        input_count
        - target_count
        - rejected_count
    )

    target_path = (
        f"s3://{BUCKET}/silver/"
        f"{table}/run_id={RUN_ID}/"
    )

    silver.write.mode(
        "errorifexists"
    ).parquet(target_path)

    verified_count = (
        spark.read.parquet(target_path).count()
    )

    if verified_count != target_count:
        raise RuntimeError(
            f"Silver reconciliation failed: {table}"
        )

    result = {
        "table": table,
        "primary_keys": keys,
        "input_count": input_count,
        "superseded_count": superseded_count,
        "rejected_count": rejected_count,
        "target_count": target_count,
        "target_path": target_path,
        "status": "SUCCESS"
    }

    print(
        f"PASS: {table}: "
        f"input={input_count}, "
        f"superseded={superseded_count}, "
        f"silver={target_count}",
        flush=True
    )

    return result


def validate_business_quality(manifest):
    print("===== BUSINESS DATA QUALITY =====", flush=True)

    datasets = {
        entry["table"]: spark.read.parquet(
            entry["target_path"]
        )
        for entry in manifest["tables"]
    }

    results = []
    manifest["quality_checks"] = results

    def check(table, rule, bad_rows, severity="CRITICAL"):
        count = bad_rows.count()

        result = {
            "table": table,
            "rule": rule,
            "severity": severity,
            "failed_rows": count,
            "status": (
                "PASS" if count == 0 else
                "WARN" if severity == "WARNING" else
                "FAIL"
            )
        }

        results.append(result)

        if count > 0 and severity == "CRITICAL":
            path = (
                f"s3://{BUCKET}/quarantine/silver/"
                f"{table}/run_id={RUN_ID}/rule={rule}/"
            )

            bad_rows.withColumn(
                "_dq_error",
                F.lit(rule)
            ).write.mode(
                "errorifexists"
            ).parquet(path)

            result["quarantine_path"] = path

        print(
            f"DQ {result['status']}: "
            f"{table} | {rule} | failed={count}",
            flush=True
        )

    def foreign_key(
        child, child_column, parent, parent_column,
        required=True
    ):
        source = datasets[child]

        if not required:
            source = source.filter(
                F.col(child_column).isNotNull()
            )

        reference = datasets[parent].select(
            F.col(parent_column).alias("_reference_key")
        ).distinct()

        invalid = source.join(
            F.broadcast(reference),
            source[child_column]
            == reference["_reference_key"],
            "left_anti"
        )

        check(
            child,
            f"FK_{child_column}_{parent}",
            invalid
        )

    def required_text(table, columns):
        for column in columns:
            check(
                table,
                f"REQUIRED_{column}",
                datasets[table].filter(
                    F.col(column).isNull()
                    | (
                        F.length(
                            F.trim(F.col(column))
                        ) == 0
                    )
                )
            )

    # Validate required dimension attributes.
    required_text(
        "terminal360_dim_terminal",
        ["terminal_name", "country"]
    )

    required_text(
        "terminal360_dim_customer",
        ["customer_name"]
    )

    # Validate calendar attributes.
    date_table = "terminal360_dim_date"

    check(
        date_table,
        "CALENDAR_ATTRIBUTES",
        datasets[date_table].filter(
            F.col("year").isNull()
            | F.col("month").isNull()
            | (
                F.col("year")
                != F.year("date")
            )
            | (
                F.col("month")
                != F.month("date")
            )
        )
    )

    # Tank-to-terminal integrity.
    foreign_key(
        "terminal360_dim_tank",
        "terminal",
        "terminal360_dim_terminal",
        "terminal_id"
    )

    # All fact tables reference terminal and date.
    for table in datasets:
        if not table.startswith("terminal360_fact_"):
            continue

        foreign_key(
            table,
            "terminal",
            "terminal360_dim_terminal",
            "terminal_id"
        )

        date_column = (
            "report_month"
            if table == "terminal360_fact_product_movements"
            else "month"
        )

        foreign_key(
            table,
            date_column,
            "terminal360_dim_date",
            "date"
        )

    # Optional product movement relationships.
    movements = "terminal360_fact_product_movements"

    for column, parent, parent_key in [
        (
            "customer_id",
            "terminal360_dim_customer",
            "customer_id"
        ),
        (
            "tank_id",
            "terminal360_dim_tank",
            "tank_id"
        ),
        (
            "product",
            "terminal360_dim_product",
            "product"
        )
    ]:
        foreign_key(
            movements,
            column,
            parent,
            parent_key,
            required=False
        )

    foreign_key(
        "terminal360_fact_reported_throughput",
        "customer_id",
        "terminal360_dim_customer",
        "customer_id",
        required=False
    )

    # Operational warnings.
    for table, column in [
        (movements, "mass_mt"),
        ("terminal360_fact_electricity", "energy_kwh"),
        ("terminal360_fact_solar", "solar_kwh"),
        ("terminal360_fact_reported_throughput", "throughput_mt"),
        ("terminal360_fact_reported_throughput", "throughput_m3")
    ]:
        check(
            table,
            f"NEGATIVE_{column}",
            datasets[table].filter(
                F.col(column) < 0
            ),
            severity="WARNING"
        )

    check(
        movements,
        "UNEXPECTED_THROUGHPUT_FLAG",
        datasets[movements].filter(
            F.col("throughput_flag").isNotNull()
            & ~F.col("throughput_flag").isin(0, 1)
        ),
        severity="WARNING"
    )

    # Tank occupancy diagnostics.
    occupancy = "terminal360_fact_tank_occupancy"

    check(
        occupancy,
        "OCCUPIED_EXCEEDS_CAPACITY",
        datasets[occupancy].filter(
            F.col("occupied_m3") > F.col("capacity_m3")
        ),
        severity="WARNING"
    )

    check(
        occupancy,
        "CAPACITY_RECONCILIATION",
        datasets[occupancy].filter(
            F.abs(
                F.col("capacity_m3")
                - F.col("occupied_m3")
                - F.col("empty_m3")
            ) > 0.01
        ),
        severity="WARNING"
    )

    occupancy_range = datasets[occupancy].agg(
        F.min("occupancy_pct").alias("minimum"),
        F.max("occupancy_pct").alias("maximum")
    ).first()

    manifest["occupancy_range"] = {
        "minimum": str(occupancy_range["minimum"]),
        "maximum": str(occupancy_range["maximum"])
    }

    print(
        f"OCCUPANCY RANGE: {manifest['occupancy_range']}",
        flush=True
    )

    failures = [
        r for r in results
        if r["status"] == "FAIL"
    ]

    warnings = [
        r for r in results
        if r["status"] == "WARN"
    ]

    manifest["quality_summary"] = {
        "total_checks": len(results),
        "failed_checks": len(failures),
        "warning_checks": len(warnings)
    }

    print(
        f"DQ SUMMARY: {manifest['quality_summary']}",
        flush=True
    )

    if failures:
        raise RuntimeError(
            "Critical business data quality checks failed"
        )

    print("===== BUSINESS DATA QUALITY PASSED =====", flush=True)


print("===== TERMINAL360 SILVER LOAD =====", flush=True)

manifest_key = (
    f"audit/silver/run_id={RUN_ID}/manifest.json"
)

manifest = {
    "run_id": RUN_ID,
    "started_at": datetime.now(
        timezone.utc
    ).isoformat(),
    "status": "RUNNING",
    "tables": []
}

try:
    sources, bronze_manifests = (
        discover_bronze_manifests()
    )

    manifest["bronze_manifests"] = bronze_manifests

    for table in PRIMARY_KEYS:
        result = transform_table(
            table,
            sources[table]
        )

        manifest["tables"].append(result)

    manifest["total_input_rows"] = sum(
        t["input_count"]
        for t in manifest["tables"]
    )

    manifest["total_silver_rows"] = sum(
        t["target_count"]
        for t in manifest["tables"]
    )

    manifest["total_superseded_rows"] = sum(
        t["superseded_count"]
        for t in manifest["tables"]
    )

    manifest["completed_at"] = datetime.now(
        timezone.utc
    ).isoformat()

    validate_business_quality(manifest)

    job.commit()

except Exception as error:
    manifest["status"] = "FAILED"
    manifest["error_type"] = type(error).__name__

    write_json(manifest_key, manifest)

    raise

manifest["status"] = "SUCCESS"

write_json(manifest_key, manifest)

write_json(
    "audit/silver/latest.json",
    {
        "run_id": RUN_ID,
        "manifest_key": manifest_key,
        "status": "SUCCESS"
    }
)

print(
    f"TOTAL BRONZE ROWS: "
    f"{manifest['total_input_rows']}",
    flush=True
)

print(
    f"TOTAL SUPERSEDED ROWS: "
    f"{manifest['total_superseded_rows']}",
    flush=True
)

print(
    f"TOTAL SILVER ROWS: "
    f"{manifest['total_silver_rows']}",
    flush=True
)

print("===== SILVER LOAD COMPLETE =====", flush=True)

