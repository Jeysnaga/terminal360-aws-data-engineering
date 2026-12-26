"""Terminal360 live sensor demo, started from GitHub Actions.

Start Flink -> send simulated readings through IoT Core -> wait for Flink's files in S3
-> load Redshift -> compare the counts -> stop Flink again.
"""
import json, os, sys, time

from demo_run import BUCKET, DATABASE, REGION, WORKGROUP, say, table

APP, SIMULATOR, LOADER = "jeya-terminal360-v2-flink", "jeya-terminal360-v2-simulator", "jeya-terminal360-v2-warehouse"
GOOD, BAD, ALERTS = 36, 6, 18  # 18 normal + 18 high readings; one faulty reading per terminal
SQL = """SELECT region || ' ' || terminal, COUNT(*), COUNT(DISTINCT event_id), SUM(CASE WHEN demo_alert THEN 1 ELSE 0 END),
SUM(CASE WHEN occupied_m3 > capacity_m3 THEN 1 ELSE 0 END) FROM streaming_v2.fact_sensor_readings GROUP BY 1 ORDER BY 1"""


def warehouse(rs):
    sid = rs.execute_statement(WorkgroupName=WORKGROUP, Database=DATABASE, Sql=SQL)["Id"]
    for _ in range(100):
        d = rs.describe_statement(Id=sid)
        if d["Status"] == "FINISHED":
            return {r[0]["stringValue"]: [c["longValue"] for c in r[1:]] for r in rs.get_statement_result(Id=sid)["Records"]}
        if d["Status"] in ("FAILED", "ABORTED"):
            raise SystemExit("Redshift: " + d.get("Error", "query failed"))
        time.sleep(3)
    raise SystemExit("Redshift did not answer in 5 minutes")


def total(rows, column=0):
    return sum(r[column] for r in rows.values())


def in_s3(s3, folder):
    """Readings in one S3 folder, each counted once: after a restart Flink may read the last 24 hours again."""
    found = {}
    for page in s3.get_paginator("list_objects_v2").paginate(Bucket=BUCKET, Prefix=f"v2/streaming/{folder}/"):
        for o in page.get("Contents", []):
            if o["Key"].endswith(".json"):
                for line in s3.get_object(Bucket=BUCKET, Key=o["Key"])["Body"].read().decode().splitlines():
                    if line.strip():
                        r = json.loads(line)
                        found[r.get("event_id") or r["raw"]] = r
    return found


def flink_status(kda):
    return kda.describe_application(ApplicationName=APP)["ApplicationDetail"]["ApplicationStatus"]


def start_flink(kda, wait=15):
    status = flink_status(kda)
    if status == "RUNNING":
        return print("Flink is already running", flush=True)
    if status != "READY":
        raise SystemExit(f"Flink is {status}. Wait a few minutes and try again.")
    kda.start_application(ApplicationName=APP, RunConfiguration={"ApplicationRestoreConfiguration": {"ApplicationRestoreType": "SKIP_RESTORE_FROM_SNAPSHOT"}})
    for _ in range(60):
        time.sleep(wait)
        status = flink_status(kda)
        print("Flink:", status, flush=True)
        if status == "RUNNING":
            return
        if status != "STARTING":
            break
    raise SystemExit(f"Flink did not start (status {status}). See its CloudWatch log.")


def call(lam, name, payload):
    r = lam.invoke(FunctionName=name, Payload=json.dumps(payload).encode())
    body = r["Payload"].read().decode()
    if r.get("FunctionError"):
        raise SystemExit(f"{name} failed: {body}")
    return json.loads(body)


def demo(s3, rs, lam, kda, pause=20):
    start_flink(kda, min(pause, 15))
    rows0, good0, bad0 = warehouse(rs), set(in_s3(s3, "processed")), set(in_s3(s3, "quarantine"))

    sent = call(lam, SIMULATOR, {})["published"]
    print("Sent", sent, "normal readings", flush=True)
    time.sleep(min(pause, 5))
    sent2 = call(lam, SIMULATOR, {"high_level": True, "invalid": True})["published"]
    print("Sent", sent2, "readings: tanks above 90 % and six faulty sensors", flush=True)

    for _ in range(30):
        time.sleep(pause)
        good, bad = in_s3(s3, "processed"), in_s3(s3, "quarantine")
        new_good, new_bad = len(set(good) - good0), len(set(bad) - bad0)
        print(f"In S3 so far: {new_good} good, {new_bad} rejected", flush=True)
        if new_good >= GOOD and new_bad >= BAD:
            break
    else:
        raise SystemExit("Flink did not write all readings to S3 within 10 minutes. See its CloudWatch log.")

    while call(lam, LOADER, {"mode": "stream"})["loaded_files"] >= 100:
        pass
    rows = warehouse(rs)

    say("## Terminal360 live sensors")
    say("### 1. What happened to the readings")
    table(["Stage", "Readings"], [
        ["Sent by the simulated sensors (IoT Core, Kinesis)", sent + sent2],
        ["Accepted by Flink (S3 processed)", new_good],
        ["Rejected by Flink (S3 quarantine)", new_bad],
        ["New rows in Redshift", total(rows) - total(rows0)]])
    example = json.loads(bad[next(iter(set(bad) - bad0))]["raw"])
    say(f"Rejected example: tank {example['tank_id']} reported {example['occupied_m3']:,.0f} m³, but it only holds {example['capacity_m3']:,.0f} m³.")
    say()
    say("### 2. Redshift by terminal")
    none = [0, 0, 0, 0]
    table(["Terminal", "Readings before", "Readings after", "New", "New alerts (tank 90 % full or more)"],
          [[t, rows0.get(t, none)[0], r[0], f"+{r[0] - rows0.get(t, none)[0]}", f"+{r[2] - rows0.get(t, none)[2]}"] for t, r in rows.items()])
    checks = [
        (total(rows) - total(rows0) >= GOOD, "All accepted readings reached Redshift"),
        (total(rows, 2) - total(rows0, 2) >= ALERTS, "High tank levels were marked as alerts"),
        (total(rows, 3) == 0, "No faulty reading reached Redshift"),
        (total(rows) == total(rows, 1), "No duplicates in Redshift")]
    for ok, text in checks:
        say(f"{'✅' if ok else '❌'} {text}")
        say()
    if not all(ok for ok, _ in checks):
        sys.exit(1)


def main():
    import boto3
    from botocore.config import Config
    s = boto3.Session(region_name=REGION)
    kda = s.client("kinesisanalyticsv2")
    try:
        demo(s.client("s3"), s.client("redshift-data"), s.client("lambda", config=Config(read_timeout=900, retries={"max_attempts": 0})), kda)
    finally:
        if os.environ.get("STOP_FLINK", "true") == "true":
            if flink_status(kda) == "RUNNING":
                kda.stop_application(ApplicationName=APP)
                print("Flink is stopping, so it no longer costs money.", flush=True)
        else:
            print("Flink was left running. Stop it when you have finished: it is charged by the hour.", flush=True)


if __name__ == "__main__":
    main()
