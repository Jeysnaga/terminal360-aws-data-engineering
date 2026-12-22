"""At-least-once processing with stable S3 keys; alerts may repeat on retries."""
import base64
import json
import math
import os
import uuid
from datetime import datetime
import boto3
from botocore.exceptions import ClientError

def numeric(value):
    return type(value) in (int, float) and math.isfinite(value) and value >= 0

def validate(event):
    if (event.get("schema_version") != 1 or event.get("is_synthetic") is not True
            or event.get("data_source") != "SIMULATOR"
            or event.get("terminal") not in ("TDS", "TDSC", "TDHS")):
        raise ValueError("Invalid event envelope")
    if str(uuid.UUID(event["event_id"])) != event["event_id"]:
        raise ValueError("Invalid event ID")
    ts = datetime.fromisoformat(event["event_timestamp"].replace("Z", "+00:00"))
    if ts.tzinfo is None:
        raise ValueError("Timestamp must have timezone")
    kind = event["event_type"]
    if kind == "PRODUCT_MOVEMENT":
        valid = event.get("movement") in ("IN", "OUT") and numeric(event.get("mass_mt"))
    elif kind == "TANK_OCCUPANCY":
        cap, occ = event.get("capacity_m3"), event.get("occupied_m3")
        valid = numeric(cap) and cap > 0 and numeric(occ) and occ <= cap and bool(event.get("tank_id"))
    elif kind == "ENERGY_READING":
        valid = numeric(event.get("energy_kwh"))
    else:
        valid = False
    if not valid:
        raise ValueError("Invalid event measures")
    return ts.date().isoformat()

def store(s3, bucket, key, body):
    try:
        s3.put_object(Bucket=bucket, Key=key, Body=body, ContentType="application/json", IfNoneMatch="*")
        return True
    except ClientError as exc:
        if exc.response["Error"]["Code"] in ("PreconditionFailed", "412"):
            return False
        raise

def lambda_handler(event, context):
    s3 = boto3.client("s3")
    sns = boto3.client("sns")
    bucket = os.environ["BUCKET_NAME"]
    failures = []
    for record in event["Records"]:
        seq = record["kinesis"]["sequenceNumber"]
        try:
            raw = base64.b64decode(record["kinesis"]["data"], validate=True)
            try:
                row = json.loads(raw)
                date = validate(row)
            except (ValueError, KeyError, TypeError, AttributeError):
                store(s3, bucket, "quarantine/streaming/" + record["eventID"].replace(":", "_") + ".json",
                      json.dumps({"raw_base64": record["kinesis"]["data"], "reason": "invalid_event"}).encode())
                continue
            # All streaming records remain separate from historical batch marts.
            key = f"streaming/events/date={date}/{row['event_id']}.json"
            store(s3, bucket, key, json.dumps(row).encode())
            if row["event_type"] == "TANK_OCCUPANCY" and row["occupied_m3"] / row["capacity_m3"] >= .95:
                sns.publish(TopicArn=os.environ["TOPIC_ARN"], Subject="SIMULATED Terminal360 occupancy alert",
                            Message=json.dumps(row))
        except Exception:
            failures.append({"itemIdentifier": seq})
            print("Record processing failed; sequence", seq)
    return {"batchItemFailures": failures}
