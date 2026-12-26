"""Terminal360 demo run, started from GitHub Actions.

Counts in Redshift -> one Step Function for all three countries -> counts again.
Read-only apart from starting that Step Function. Results also go to the job summary page.
"""
import json, os, sys, time
from datetime import datetime, timezone

ACCOUNT, REGION = "743737183475", "eu-west-2"
BUCKET = f"jeya-terminal360-itc-datalake-{ACCOUNT}"
ARN = f"arn:aws:states:{REGION}:{ACCOUNT}:stateMachine:"
ALL_COUNTRIES = ARN + "jeya-terminal360-v2-all-countries"
SINGAPORE, GLOBAL = ARN + "jeya-terminal360-itc-batch-pipeline", ARN + "jeya-terminal360-v2-global"
WORKGROUP, DATABASE = "jeya-terminal360-itc-warehouse-wg", "terminal360_dw"
TABLE = "terminal360_fact_product_movements"
NAMES = {"SG": "Singapore", "US": "USA", "MX": "Mexico"}
SQL = "SELECT region, COUNT(*), COUNT(DISTINCT event_id) FROM global360.fact_product_movements GROUP BY region"


def say(text=""):
    print(text, flush=True)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(text + "\n")


def table(head, rows):
    say()
    for r in [head, ["---"] * len(head), *rows]:
        say("| " + " | ".join(f"{v:,}" if isinstance(v, int) else str(v) for v in r) + " |")
    say()


def warehouse(rs):
    sid = rs.execute_statement(WorkgroupName=WORKGROUP, Database=DATABASE, Sql=SQL)["Id"]
    for _ in range(100):
        d = rs.describe_statement(Id=sid)
        if d["Status"] == "FINISHED":
            return {r[0]["stringValue"]: (r[1]["longValue"], r[2]["longValue"]) for r in rs.get_statement_result(Id=sid)["Records"]}
        if d["Status"] in ("FAILED", "ABORTED"):
            raise SystemExit("Redshift: " + d.get("Error", "query failed"))
        time.sleep(3)
    raise SystemExit("Redshift did not answer in 5 minutes")


def read_json(s3, key):
    return json.loads(s3.get_object(Bucket=BUCKET, Key=key)["Body"].read())


def silver_rows(s3):
    m = read_json(s3, read_json(s3, "audit/silver/latest.json")["manifest_key"])
    return next(t for t in m["tables"] if t["table"] == TABLE)


def rows_read(s3, since):
    found = [o for p in s3.get_paginator("list_objects_v2").paginate(Bucket=BUCKET, Prefix="audit/bronze/")
             for o in p.get("Contents", []) if o["LastModified"] >= since]
    if not found:
        raise SystemExit("No Bronze audit file from this run")
    m = read_json(s3, max(found, key=lambda o: o["LastModified"])["Key"])
    if m["load_type"] != "INCREMENTAL" or m["status"] != "SUCCESS":
        raise SystemExit("Unexpected Bronze audit file")
    return next(t for t in m["tables"] if t["table"] == TABLE)["source_count"]


def running(sf, arn):
    return bool(sf.list_executions(stateMachineArn=arn, statusFilter="RUNNING", maxResults=1)["executions"])


def run(sf, wait=15):
    name = f"github-{os.environ.get('GITHUB_RUN_ID', 'local')}-{os.environ.get('GITHUB_RUN_ATTEMPT', int(time.time()))}"
    ex = sf.start_execution(stateMachineArn=ALL_COUNTRIES, name=name, input="{}")["executionArn"]
    start, step = time.time(), "AcquireLock"
    while True:
        d = sf.describe_execution(executionArn=ex)
        for e in sf.get_execution_history(executionArn=ex, reverseOrder=True, maxResults=30)["events"]:
            entered = e.get("stateEnteredEventDetails", {}).get("name")
            if entered and entered not in ("ReleaseFailed", "Notify", "Failed"):
                step = entered
                break
        if d["status"] == "SUCCEEDED":
            return print("All countries: SUCCEEDED", flush=True)
        if d["status"] != "RUNNING":
            raise SystemExit(f"{step} {d['status']}: {d.get('error', '')}. Open the execution in AWS Step Functions.")
        print(f"{step}: RUNNING ({int(time.time() - start)} s)", flush=True)
        if time.time() - start > 4200:
            raise SystemExit("Still running after 70 minutes. Check AWS before retrying.")
        time.sleep(wait)


def main():
    import boto3
    s = boto3.Session(region_name=REGION)
    s3, sf, rs = s.client("s3"), s.client("stepfunctions"), s.client("redshift-data")
    for arn, label in ((ALL_COUNTRIES, "All countries"), (SINGAPORE, "Singapore"), (GLOBAL, "Global")):
        if running(sf, arn):
            raise SystemExit(f"The {label} pipeline is already running. Wait for it to finish.")

    say("## Terminal360 incremental load")
    before, silver_before = warehouse(rs), silver_rows(s3)["target_count"]
    say("### 1. Redshift before the load")
    table(["Country", "Movements"], [[n, before.get(r, (0, 0))[0]] for r, n in NAMES.items()])

    since = datetime.now(timezone.utc)
    run(sf)
    read, silver = rows_read(s3, since), silver_rows(s3)
    added = silver["target_count"] - silver_before
    say("### 2. Singapore: only changed rows were read")
    table(["Step", "Rows"], [
        ["Read from PostgreSQL by this load", read],
        ["New rows added to Silver", added],
        ["Repeats or updates of rows we already had", read - added]])
    say("### 3. Singapore: duplicates removed in Silver")
    table(["Step", "Rows"], [
        ["All copies kept in Bronze, from every load", silver["input_count"]],
        ["Older or repeated copies removed", silver["superseded_count"]],
        ["Rejected by quality checks", silver["rejected_count"]],
        ["**Unique rows in Silver**", silver["target_count"]]])

    after = warehouse(rs)
    def change(r):
        n = after.get(r, (0, 0))[0] - before.get(r, (0, 0))[0]
        return f"{n:+d}" if n else "0"

    say("### 4. Redshift after the load")
    table(["Country", "Before", "After", "Change", "Duplicates in Redshift"], [
        [n, before.get(r, (0, 0))[0], after.get(r, (0, 0))[0], change(r), after.get(r, (0, 0))[0] - after.get(r, (0, 0))[1]]
        for r, n in NAMES.items()])
    match = after.get("SG", (0, 0))[0] == silver["target_count"]
    clean = all(n == unique for n, unique in after.values())
    say(f"{'✅' if match else '❌'} Singapore: Silver has {silver['target_count']:,} rows and Redshift has {after.get('SG', (0, 0))[0]:,}")
    say()
    say(f"{'✅ No duplicates in Redshift' if clean else '❌ Duplicates found in Redshift'}")
    if not (match and clean):
        sys.exit(1)


if __name__ == "__main__":
    main()
