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


def read_json(key):
    response = s3.get_object(
        Bucket=BUCKET,
        Key=key
    )

    return json.loads(response["Body"].read())


def write_json(key, payload):
    s3.put_object(
        Bucket=BUCKET,
        Key=key,
        Body=json.dumps(payload, indent=2).encode("utf-8"),
        ContentType="application/json"
    )


def write_gold(name, df, keys):
    duplicates = (
        df.groupBy(*keys)
        .count()
        .filter(F.col("count") > 1)
    )

    if duplicates.limit(1).count() > 0:
        raise RuntimeError(
            f"Duplicate Gold business key: {name}"
        )

    count = df.count()

    path = (
        f"s3://{BUCKET}/gold/"
        f"{name}/run_id={RUN_ID}/"
    )

    df.write.mode(
        "errorifexists"
    ).parquet(path)

    verified_count = (
        spark.read.parquet(path).count()
    )

    if verified_count != count:
        raise RuntimeError(
            f"Gold reconciliation failed: {name}"
        )

    print(
        f"PASS: {name}: rows={count}",
        flush=True
    )

    return {
        "table": name,
        "grain": keys,
        "target_count": count,
        "target_path": path,
        "status": "SUCCESS"
    }


def count_when(condition):
    return F.sum(
        F.when(condition, 1).otherwise(0)
    ).cast("long")


def exclude_test_records(df):
    return df.filter(
        F.coalesce(
            F.col("data_source"),
            F.lit("")
        ) != "SIMULATOR_TEST"
    )


manifest_key = (
    f"audit/gold/run_id={RUN_ID}/manifest.json"
)

manifest = {
    "run_id": RUN_ID,
    "started_at": datetime.now(
        timezone.utc
    ).isoformat(),
    "status": "RUNNING",
    "tables": []
}

print("===== TERMINAL360 GOLD LOAD =====", flush=True)

try:
    latest = read_json("audit/silver/latest.json")

    silver_manifest = read_json(
        latest["manifest_key"]
    )

    quality = silver_manifest.get(
        "quality_summary", {}
    )

    if (
        silver_manifest.get("status") != "SUCCESS"
        or silver_manifest.get("run_id") != latest["run_id"]
        or quality.get("failed_checks") != 0
        or quality.get("total_checks", 0) == 0
    ):
        raise RuntimeError(
            "Validated Silver snapshot required"
        )

    manifest["source_silver_run_id"] = latest["run_id"]
    manifest["source_manifest"] = latest["manifest_key"]

    datasets = {}

    for entry in silver_manifest["tables"]:
        table = entry["table"]

        expected_path = (
            f"s3://{BUCKET}/silver/{table}/"
            f"run_id={latest['run_id']}/"
        )

        if (
            entry["status"] != "SUCCESS"
            or entry["target_path"] != expected_path
        ):
            raise RuntimeError(
                f"Invalid Silver manifest entry: {table}"
            )

        df = spark.read.parquet(
            entry["target_path"]
        )

        if df.count() != entry["target_count"]:
            raise RuntimeError(
                f"Silver count mismatch: {table}"
            )

        datasets[table] = df

    terminals = datasets[
        "terminal360_dim_terminal"
    ].select(
        F.col("terminal_id").alias("terminal"),
        "terminal_name",
        "country"
    )

    customers = datasets[
        "terminal360_dim_customer"
    ].select(
        "customer_id",
        "customer_name"
    )

    def add_terminal(df):
        return df.join(
            F.broadcast(terminals),
            "terminal",
            "left"
        )

    def add_customer(df):
        return df.join(
            F.broadcast(customers),
            "customer_id",
            "left"
        )

    # 1. Monthly product movement performance.
    movement_source = datasets[
        "terminal360_fact_product_movements"
    ]

    movements = exclude_test_records(
        movement_source
    )

    excluded_test_records = (
        movement_source.count() - movements.count()
    )

    inbound = F.col("movement") == "IN"
    outbound = F.col("movement") == "OUT"

    unknown = ~F.coalesce(
        F.col("movement").isin("IN", "OUT"),
        F.lit(False)
    )

    flagged = F.col("throughput_flag") == 1

    mass = F.abs(F.col("mass_mt"))

    zero = F.lit(0).cast("decimal(20,4)")

    monthly_movements = (
        movements.withColumnRenamed(
            "report_month", "month"
        )
        .groupBy(
            "month", "terminal",
            "customer_id", "product"
        )
        .agg(
            F.count("*").alias("transaction_count"),

            F.sum(
                F.when(inbound, mass).otherwise(zero)
            ).alias("inbound_mt"),

            F.sum(
                F.when(outbound, mass).otherwise(zero)
            ).alias("outbound_mt"),

            F.sum(
                F.when(unknown, mass).otherwise(zero)
            ).alias("unknown_direction_mt"),

            F.sum(
                F.when(flagged, mass).otherwise(zero)
            ).alias("flagged_throughput_mt"),

            count_when(flagged)
                .alias("flagged_transaction_count"),

            count_when(unknown)
                .alias("unknown_direction_count"),

            count_when(F.col("mass_mt").isNull())
                .alias("missing_mass_count")
        )
        .withColumn(
            "net_directional_mt",
            F.col("inbound_mt") - F.col("outbound_mt")
        )
    )

    movement_count = monthly_movements.agg(
        F.sum("transaction_count")
    ).first()[0]

    if movement_count != movements.count():
        raise RuntimeError(
            "Movement aggregation reconciliation failed"
        )

    monthly_movements = add_customer(
        add_terminal(monthly_movements)
    )

    manifest["tables"].append(
        write_gold(
            "gold_monthly_movements",
            monthly_movements,
            ["month", "terminal", "customer_id", "product"]
        )
    )

    # 2. Reported customer throughput.
    throughput = exclude_test_records(
        datasets["terminal360_fact_reported_throughput"]
    )

    reported = (
        throughput.groupBy(
            "month", "terminal", "customer_id"
        )
        .agg(
            F.count("*").alias("source_record_count"),

            F.sum("throughput_mt")
                .alias("unreviewed_source_sum_mt"),

            F.sum("throughput_m3")
                .alias("unreviewed_source_sum_m3"),

            F.max("period_end").alias("source_period_end"),
            F.max("period_status").alias("source_period_status"),
            F.max("data_source").alias("source_data_source")
        )
    )

    unambiguous = (
        (F.col("source_record_count") == 1)
        & F.col("customer_id").isNotNull()
    )

    reported = (
        reported.withColumn(
            "reporting_quality_status",
            F.when(
                F.col("source_record_count") > 1,
                "REVIEW_MULTIPLE_ROWS"
            ).when(
                F.col("customer_id").isNull(),
                "REVIEW_REPORTING_LEVEL"
            ).otherwise("SINGLE_SOURCE_RECORD")
        )
        .withColumn(
            "reported_throughput_mt",
            F.when(
                unambiguous,
                F.col("unreviewed_source_sum_mt")
            )
        )
        .withColumn(
            "reported_throughput_m3",
            F.when(
                unambiguous,
                F.col("unreviewed_source_sum_m3")
            )
        )
    )

    review_groups = reported.filter(
        F.col("reporting_quality_status")
        != "SINGLE_SOURCE_RECORD"
    ).count()

    source_count = reported.agg(
        F.sum("source_record_count")
    ).first()[0]

    if source_count != throughput.count():
        raise RuntimeError(
            "Reported throughput reconciliation failed"
        )

    reported = add_customer(
        add_terminal(reported)
    )

    manifest["reported_throughput_review_groups"] = (
        review_groups
    )

    manifest["tables"].append(
        write_gold(
            "gold_monthly_reported_throughput",
            reported,
            ["month", "terminal", "customer_id"]
        )
    )

    # 3. Financial performance.
    finance = exclude_test_records(
        datasets["terminal360_fact_finance"]
    )

    finance = (
        finance.withColumn(
            "actual_minus_budget_sgd_million",
            F.col("actual_sgd_million")
            - F.col("budget_sgd_million")
        )
        .withColumn(
            "actual_budget_variance_pct",
            F.when(
                F.col("budget_sgd_million") != 0,
                F.round(
                    F.col("actual_minus_budget_sgd_million")
                    / F.abs(F.col("budget_sgd_million"))
                    * 100,
                    4
                )
            )
        )
        .withColumn(
            "forecast_minus_budget_sgd_million",
            F.col("forecast_sgd_million")
            - F.col("budget_sgd_million")
        )
    )

    manifest["tables"].append(
        write_gold(
            "gold_monthly_finance",
            add_terminal(finance),
            ["month", "terminal", "metric"]
        )
    )

    # 4. Electricity and solar performance.
    energy_keys = ["month", "terminal", "site"]

    electricity = exclude_test_records(
        datasets["terminal360_fact_electricity"]
    ).select(
        *energy_keys,
        F.col("energy_kwh").alias("electricity_kwh"),
        F.col("period_end").alias("electricity_period_end"),
        F.col("period_status").alias("electricity_period_status"),
        F.col("data_source").alias("electricity_data_source")
    )

    solar = exclude_test_records(
        datasets["terminal360_fact_solar"]
    ).select(
        *energy_keys,
        "solar_kwh",
        F.col("period_end").alias("solar_period_end"),
        F.col("period_status").alias("solar_period_status"),
        F.col("data_source").alias("solar_data_source")
    )

    energy = electricity.join(
        solar,
        energy_keys,
        "full_outer"
    )

    manifest["tables"].append(
        write_gold(
            "gold_monthly_energy",
            add_terminal(energy),
            energy_keys
        )
    )

    # 5. Tank capacity and utilisation.
    occupancy = exclude_test_records(
        datasets["terminal360_fact_tank_occupancy"]
    )

    occupancy = occupancy.withColumn(
        "calculated_occupancy_pct",
        F.when(
            F.col("capacity_m3") > 0,
            F.round(
                F.col("occupied_m3")
                / F.col("capacity_m3") * 100,
                4
            )
        )
    )

    manifest["tables"].append(
        write_gold(
            "gold_monthly_occupancy",
            add_terminal(occupancy),
            ["month", "terminal"]
        )
    )

    manifest["excluded_simulator_test_records"] = (
        excluded_test_records
    )

    manifest["completed_at"] = datetime.now(
        timezone.utc
    ).isoformat()

    job.commit()

except Exception as error:
    manifest["status"] = "FAILED"
    manifest["error_type"] = type(error).__name__

    write_json(manifest_key, manifest)

    raise

manifest["status"] = "SUCCESS"

write_json(manifest_key, manifest)

write_json(
    "audit/gold/latest.json",
    {
        "run_id": RUN_ID,
        "manifest_key": manifest_key,
        "status": "SUCCESS"
    }
)

print(
    f"SIMULATOR TEST RECORDS EXCLUDED: "
    f"{excluded_test_records}",
    flush=True
)

print(
    f"REPORTED THROUGHPUT REVIEW GROUPS: "
    f"{review_groups}",
    flush=True
)

print(
    f"GOLD DATASETS CREATED: {len(manifest['tables'])}",
    flush=True
)

print("===== GOLD LOAD COMPLETE =====", flush=True)

# Terminal360 GitHub Actions CD deployment verification
