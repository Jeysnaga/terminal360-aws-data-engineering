"""Manually triggered, idempotent demonstration microbatch; no Gold writes."""
import argparse
from pathlib import Path
import time
import uuid
import boto3

ACCOUNT = "743737183475"
REGION = "eu-west-2"
PROJECT = "jeya-terminal360-itc"
BUCKET = f"{PROJECT}-datalake-{ACCOUNT}"
PREFIX = "silver/streaming/events/"
WORKGROUP = f"{PROJECT}-warehouse-wg"
NAMESPACE = f"{PROJECT}-warehouse"
DATABASE = "terminal360_dw"
COPY_ROLE = f"arn:aws:iam::{ACCOUNT}:role/{PROJECT}-redshift-role"
COLUMNS = ("schema_version,event_id,terminal,event_type,event_timestamp,data_source,"
           "is_synthetic,movement,mass_mt,tank_id,capacity_m3,occupied_m3,energy_kwh,"
           "occupancy_pct,occupancy_status,temperature_c,target_temperature_c,"
           "min_temperature_c,max_temperature_c,temperature_status")
TARGET = "streaming.fact_operational_events"

def wait(api, statement_id):
    deadline = time.monotonic() + 600
    while time.monotonic() < deadline:
        result = api.describe_statement(Id=statement_id)
        if result["Status"] == "FINISHED":
            return result
        if result["Status"] in {"FAILED", "ABORTED"}:
            # Do not print the full query or credentials.
            raise RuntimeError(f"Redshift {result['Status']}; inspect statement {statement_id}: "
                               f"{result.get('Error', 'No error text')}")
        time.sleep(5)
    raise TimeoutError(f"Check statement {statement_id} before retrying")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", default="aws-data-engineering-jeya")
    parser.add_argument("--confirm", action="store_true")
    args = parser.parse_args()
    if not args.confirm:
        parser.error("--confirm is required: this starts Redshift compute")
    session = boto3.Session(profile_name=args.profile, region_name=REGION)
    if session.client("sts").get_caller_identity()["Account"] != ACCOUNT:
        raise RuntimeError("Wrong AWS account")
    s3 = session.client("s3")
    objects = s3.list_objects_v2(Bucket=BUCKET, Prefix=PREFIX, MaxKeys=1)
    if not objects.get("KeyCount"):
        raise RuntimeError("No Silver streaming events. Generate events first.")
    namespace = session.client("redshift-serverless").get_namespace(
        namespaceName=NAMESPACE)["namespace"]
    api = session.client("redshift-data")
    auth = dict(WorkgroupName=WORKGROUP, Database=DATABASE,
                SecretArn=namespace["adminPasswordSecretArn"])

    def batch(sqls, label):
        sid = api.batch_execute_statement(
            **auth, Sqls=sqls, ClientToken=str(uuid.uuid4()),
            StatementName=label)["Id"]
        print(label, sid, flush=True)
        return wait(api, sid)

    ddl = (Path(__file__).resolve().parents[1] /
           "sql/streaming/02_create_streaming_warehouse.sql").read_text(encoding="utf-8")
    batch([s.strip() for s in ddl.split(";") if s.strip()], "streaming-schema")
    # Serialize concurrent loaders; only append event IDs not already present.
    # Full prefix replay is fine for a small demo, not a high-volume production stream.
    selected = ",".join("s." + col for col in COLUMNS.split(","))
    sqls = [
        f"LOCK TABLE {TARGET}",
        f"CREATE TEMP TABLE stream_stage (LIKE {TARGET})",
        f"COPY stream_stage ({COLUMNS}) FROM 's3://{BUCKET}/{PREFIX}' "
        f"IAM_ROLE '{COPY_ROLE}' FORMAT AS JSON 'auto' TIMEFORMAT 'auto'",
        f"INSERT INTO {TARGET} ({COLUMNS}) SELECT {selected} FROM "
        "(SELECT st.*, ROW_NUMBER() OVER (PARTITION BY event_id "
        "ORDER BY event_timestamp DESC) AS rn FROM stream_stage st "
        "WHERE is_synthetic = true) s WHERE s.rn = 1 "
        f"AND NOT EXISTS (SELECT 1 FROM {TARGET} t WHERE t.event_id = s.event_id)",
    ]
    batch(sqls, "streaming-microbatch")
    sid = api.execute_statement(**auth, Sql=f"SELECT COUNT(*) FROM {TARGET}")
    wait(api, sid["Id"])
    result = api.get_statement_result(Id=sid["Id"])
    print("Verified streaming warehouse events:", result["Records"][0][0]["longValue"])
    print("Gold batch data was not modified.")

if __name__ == "__main__":
    main()
