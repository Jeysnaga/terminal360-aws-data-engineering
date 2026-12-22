import os
import json
import uuid
import boto3

s3 = boto3.client("s3")

BUCKET = os.environ["BUCKET_NAME"]

TABLES = {
    "gold_monthly_movements",
    "gold_monthly_reported_throughput",
    "gold_monthly_finance",
    "gold_monthly_energy",
    "gold_monthly_occupancy"
}


def read_json(key):
    response = s3.get_object(
        Bucket=BUCKET,
        Key=key
    )

    return json.loads(response["Body"].read())


def lambda_handler(event, context):

    print("===== REDSHIFT MANIFEST PREPARATION =====")

    latest = read_json("audit/gold/latest.json")

    if latest["status"] != "SUCCESS":
        raise RuntimeError("Latest Gold run is not successful")

    run_id = latest["run_id"]

    if str(uuid.UUID(run_id)) != run_id:
        raise RuntimeError("Invalid Gold run ID")

    manifest_key = f"audit/gold/run_id={run_id}/manifest.json"

    if latest["manifest_key"] != manifest_key:
        raise RuntimeError("Unexpected Gold manifest path")

    gold = read_json(manifest_key)

    if gold["status"] != "SUCCESS":
        raise RuntimeError("Gold manifest is not successful")

    if gold["run_id"] != run_id:
        raise RuntimeError("Gold run ID mismatch")

    tables = gold["tables"]

    if len(tables) != len(TABLES):
        raise RuntimeError("Unexpected number of Gold tables")

    if {t["table"] for t in tables} != TABLES:
        raise RuntimeError("Gold table names do not match")

    prepared = []

    paginator = s3.get_paginator("list_objects_v2")

    for table in tables:

        name = table["table"]

        if table["status"] != "SUCCESS":
            raise RuntimeError(f"Unsuccessful dataset: {name}")

        expected_count = table["target_count"]

        if type(expected_count) is not int or expected_count < 0:
            raise RuntimeError(f"Invalid row count: {name}")

        prefix = f"gold/{name}/run_id={run_id}/"

        expected_path = f"s3://{BUCKET}/{prefix}"

        if table["target_path"] != expected_path:
            raise RuntimeError(f"Unexpected dataset path: {name}")

        entries = []

        for page in paginator.paginate(
            Bucket=BUCKET,
            Prefix=prefix
        ):

            for obj in page.get("Contents", []):

                if obj["Key"].endswith(".parquet"):

                    if obj["Size"] <= 0:
                        raise RuntimeError("Empty Parquet file")

                    entries.append({
                        "url": f"s3://{BUCKET}/{obj['Key']}",
                        "mandatory": True,
                        "meta": {
                            "content_length": obj["Size"]
                        }
                    })

        if not entries:
            raise RuntimeError(
                f"No Parquet files found: {name}"
            )

        entries.sort(key=lambda item: item["url"])

        copy_key = (
            f"gold/_redshift_manifests/automated/"
            f"run_id={run_id}/{name}.json"
        )

        s3.put_object(
            Bucket=BUCKET,
            Key=copy_key,
            Body=json.dumps({"entries": entries}),
            ContentType="application/json"
        )

        prepared.append({
            "table": name,
            "expected_count": expected_count,
            "file_count": len(entries),
            "manifest_uri": f"s3://{BUCKET}/{copy_key}"
        })

        print(
            f"PASS: {name} | "
            f"rows={expected_count} | "
            f"files={len(entries)}"
        )

    result = {
        "status": "SUCCESS",
        "gold_run_id": run_id,
        "table_count": len(prepared),
        "total_expected_rows": sum(
            t["expected_count"] for t in prepared
        ),
        "tables": prepared
    }

    print(json.dumps(result))
    print("===== MANIFEST PREPARATION COMPLETE =====")

    return result
