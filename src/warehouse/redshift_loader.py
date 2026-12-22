import os
import uuid
import hashlib
import boto3

redshift = boto3.client("redshift-data")

WORKGROUP = os.environ["WORKGROUP_NAME"]
DATABASE = os.environ["DATABASE_NAME"]
BUCKET = os.environ["BUCKET_NAME"]
COPY_ROLE_ARN = os.environ["COPY_ROLE_ARN"]

TABLES = {
    "gold_monthly_movements",
    "gold_monthly_reported_throughput",
    "gold_monthly_finance",
    "gold_monthly_energy",
    "gold_monthly_occupancy"
}


BUSINESS_KEYS = {'gold_monthly_movements': ['month', 'terminal', 'customer_id', 'product'], 'gold_monthly_reported_throughput': ['month', 'terminal', 'customer_id'], 'gold_monthly_finance': ['month', 'terminal', 'metric'], 'gold_monthly_energy': ['month', 'terminal', 'site'], 'gold_monthly_occupancy': ['month', 'terminal']}

WAREHOUSE_COLUMNS = {'gold_monthly_energy': ['terminal', 'month', 'site', 'electricity_kwh', 'electricity_period_end', 'electricity_period_status', 'electricity_data_source', 'solar_kwh', 'solar_period_end', 'solar_period_status', 'solar_data_source', 'terminal_name', 'country'], 'gold_monthly_finance': ['terminal', 'month', 'metric', 'actual_sgd_million', 'budget_sgd_million', 'forecast_sgd_million', 'data_source', 'period_status', 'created_at', 'updated_at', 'actual_minus_budget_sgd_million', 'actual_budget_variance_pct', 'forecast_minus_budget_sgd_million', 'terminal_name', 'country'], 'gold_monthly_movements': ['customer_id', 'terminal', 'month', 'product', 'transaction_count', 'inbound_mt', 'outbound_mt', 'unknown_direction_mt', 'flagged_throughput_mt', 'flagged_transaction_count', 'unknown_direction_count', 'missing_mass_count', 'net_directional_mt', 'terminal_name', 'country', 'customer_name'], 'gold_monthly_occupancy': ['terminal', 'month', 'period_end', 'period_status', 'data_source', 'capacity_m3', 'occupied_m3', 'empty_m3', 'occupancy_pct', 'created_at', 'updated_at', 'calculated_occupancy_pct', 'terminal_name', 'country'], 'gold_monthly_reported_throughput': ['customer_id', 'terminal', 'month', 'source_record_count', 'unreviewed_source_sum_mt', 'unreviewed_source_sum_m3', 'source_period_end', 'source_period_status', 'source_data_source', 'reporting_quality_status', 'reported_throughput_mt', 'reported_throughput_m3', 'terminal_name', 'country', 'customer_name']}



def build_merge_sql(name, uri, expected):

    keys = BUSINESS_KEYS[name]
    columns = WAREHOUSE_COLUMNS[name]

    target = f"gold.{name}"
    stage = f"stage_{name}"
    delta = f"delta_{name}"

    column_list = ", ".join(f'"{c}"' for c in columns)

    key_list = ", ".join(f'"{c}"' for c in keys)

    # Distinguish NULL from real values when matching business keys.
    conditions = []

    for key in keys:
        left = f'{name}."{key}"'
        right = f's."{key}"'

        conditions.append(
            f"COALESCE('V:' || CAST({left} AS VARCHAR(1100)), 'N:')"
            f" = "
            f"COALESCE('V:' || CAST({right} AS VARCHAR(1100)), 'N:')"
        )

    match_condition = " AND ".join(conditions)

    update_columns = [
        column for column in columns
        if column not in keys
    ]

    update_clause = ", ".join(
        f'"{c}" = s."{c}"'
        for c in update_columns
    )

    insert_values = ", ".join(
        f's."{c}"' for c in columns
    )

    return [

        # 1. Create a session-specific staging table
        f"CREATE TEMP TABLE {stage} (LIKE {target});",

        # 2. Load the latest Gold data into staging
        (
            f"COPY {stage} FROM '{uri}' "
            f"IAM_ROLE '{COPY_ROLE_ARN}' MANIFEST FORMAT AS PARQUET;"
        ),

        # 3. Validate the staging row count
        (
            f"SELECT 1 / CASE WHEN COUNT(*) = {expected} "
            f"THEN 1 ELSE 0 END FROM {stage};"
        ),

        # 4. Reject duplicate business keys
        (
            f"SELECT 1 / CASE WHEN COUNT(*) = 0 "
            "THEN 1 ELSE 0 END FROM ("
            f"SELECT {key_list} FROM {stage} "
            f"GROUP BY {key_list} HAVING COUNT(*) > 1"
            ") duplicates;"
        ),

        # 5. Identify new or changed records only
        (
            f"CREATE TEMP TABLE {delta} AS "
            f"SELECT {column_list} FROM {stage} "
            "EXCEPT "
            f"SELECT {column_list} FROM {target};"
        ),

        # 6. Update existing rows and insert new rows
        (
            f"MERGE INTO {target} USING {delta} AS s "
            f"ON {match_condition} "
            f"WHEN MATCHED THEN UPDATE SET {update_clause} "
            f"WHEN NOT MATCHED THEN INSERT ({column_list}) "
            f"VALUES ({insert_values});"
        ),

        # 7. Validate final warehouse row count
        (
            f"SELECT 1 / CASE WHEN COUNT(*) = {expected} "
            f"THEN 1 ELSE 0 END FROM {target};"
        ),

        # 8. Confirm staging data exists in the target
        (
            "SELECT 1 / CASE WHEN COUNT(*) = 0 "
            "THEN 1 ELSE 0 END FROM ("
            f"SELECT {column_list} FROM {stage} "
            "EXCEPT "
            f"SELECT {column_list} FROM {target}"
            ") missing_rows;"
        )
    ]


def start_load(event):

    manifest = event["manifest"]

    if manifest["status"] != "SUCCESS":
        raise RuntimeError("Manifest preparation failed")

    run_id = manifest["gold_run_id"]

    if str(uuid.UUID(run_id)) != run_id:
        raise RuntimeError("Invalid Gold run ID")

    tables = manifest["tables"]

    if len(tables) != len(TABLES):
        raise RuntimeError("Incorrect table count")

    if {t["table"] for t in tables} != TABLES:
        raise RuntimeError("Unexpected warehouse tables")

    sqls = []

    for table in tables:

        name = table["table"]
        expected = table["expected_count"]
        uri = table["manifest_uri"]

        if type(expected) is not int or expected < 0:
            raise RuntimeError("Invalid expected count")

        expected_uri = (
            f"s3://{BUCKET}/gold/_redshift_manifests/"
            f"automated/run_id={run_id}/{name}.json"
        )

        if uri != expected_uri:
            raise RuntimeError("Unexpected manifest URI")

        sqls.extend(build_merge_sql(name, uri, expected))

    request_id = event["request_id"]

    token = hashlib.sha256(
        f"{request_id}:{run_id}".encode()
    ).hexdigest()

    response = redshift.batch_execute_statement(
        WorkgroupName=WORKGROUP,
        Database=DATABASE,
        StatementName=f"Terminal360-{run_id}",
        ClientToken=token,
        Sqls=sqls
    )

    print(f"Warehouse load submitted: {response['Id']}")

    return {
        "statement_id": response["Id"],
        "gold_run_id": run_id,
        "status": "SUBMITTED"
    }


def check_load(event):

    response = redshift.describe_statement(
        Id=event["statement_id"]
    )

    result = {
        "statement_id": response["Id"],
        "status": response["Status"],
        "error": response.get("Error"),
        "statements": [
            {
                "status": item["Status"],
                "error": item.get("Error")
            }
            for item in response.get("SubStatements", [])
        ]
    }

    if (
        response["Status"] == "FINISHED"
        and response.get("HasResultSet")
        and not response.get("SubStatements")
    ):
        query_result = redshift.get_statement_result(
            Id=response["Id"]
        )

        result["records"] = query_result["Records"]

    print(result)

    return result


def lambda_handler(event, context):

    operation = event["operation"]

    if operation == "start":
        return start_load(event)

    if operation == "check":
        return check_load(event)

    if operation == "cancel":

        response = redshift.cancel_statement(
            Id=event["statement_id"]
        )

        return {
            "cancel_requested": response["Status"]
        }

    if operation == "identity":

        response = redshift.execute_statement(
            WorkgroupName=WORKGROUP,
            Database=DATABASE,
            Sql="SELECT CURRENT_USER;",
            StatementName="Terminal360-Identity-Test"
        )

        return {
            "statement_id": response["Id"]
        }

    raise ValueError("Unsupported operation")
