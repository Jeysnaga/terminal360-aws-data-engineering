"""At-least-once ingestion; immutable raw/validated objects; SNS may repeat on retries."""
import base64
import binascii
import json
import math
import os
import uuid
from datetime import datetime, timezone
import boto3
from botocore.exceptions import ClientError

TEMPERATURE_FIELDS = ("temperature_c", "target_temperature_c",
                      "min_temperature_c", "max_temperature_c")

def finite(value):
    return type(value) in (int, float) and math.isfinite(value)

def numeric(value):
    return finite(value) and value >= 0

def validate(event):
    if (not isinstance(event, dict) or event.get("schema_version") != 1
            or event.get("is_synthetic") is not True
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
        tank = event.get("tank_id")
        valid = numeric(cap) and cap > 0 and numeric(occ) and occ <= cap
        valid = valid and isinstance(tank, str) and 0 < len(tank) <= 64
        if any(k in event for k in TEMPERATURE_FIELDS):
            values = [event.get(k) for k in TEMPERATURE_FIELDS]
            valid = valid and all(finite(v) for v in values)
            if valid:
                actual, target, minimum, maximum = values
                valid = minimum <= target <= maximum and minimum < maximum
    elif kind == "ENERGY_READING":
        valid = numeric(event.get("energy_kwh"))
    else:
        valid = False
    if kind != "TANK_OCCUPANCY" and any(k in event for k in TEMPERATURE_FIELDS):
        valid = False
    if not valid:
        raise ValueError("Invalid event measures")
    return ts.astimezone(timezone.utc).date().isoformat()

def enrich(event):
    """Whitelist fields and derive analytic flags; never trust incoming derived flags."""
    row = {k: event[k] for k in (
        "schema_version", "event_id", "terminal", "event_type",
        "event_timestamp", "data_source", "is_synthetic")}
    row["event_timestamp"] = datetime.fromisoformat(row["event_timestamp"].replace("Z", "+00:00")).astimezone(timezone.utc).isoformat().replace("+00:00", "Z")
    kind = row["event_type"]
    if kind == "PRODUCT_MOVEMENT":
        row.update(movement=event["movement"], mass_mt=event["mass_mt"])
    elif kind == "ENERGY_READING":
        row["energy_kwh"] = event["energy_kwh"]
    else:
        for k in ("tank_id", "capacity_m3", "occupied_m3"):
            row[k] = event[k]
        row["occupancy_pct"] = round(100 * row["occupied_m3"] / row["capacity_m3"], 4)
        row["occupancy_status"] = "HIGH" if row["occupancy_pct"] >= 95 else "NORMAL"
        if all(k in event for k in TEMPERATURE_FIELDS):
            row.update({k: event[k] for k in TEMPERATURE_FIELDS})
            actual, low, high = (row["temperature_c"], row["min_temperature_c"],
                                 row["max_temperature_c"])
            row["temperature_status"] = ("BELOW_DEMO_RANGE" if actual < low
                                         else "ABOVE_DEMO_RANGE" if actual > high
                                         else "WITHIN_DEMO_RANGE")
    return row

def store(s3, bucket, key, body):
    try:
        s3.put_object(Bucket=bucket, Key=key, Body=body,
                      ContentType="application/json", IfNoneMatch="*")
        return True
    except ClientError as exc:
        if exc.response["Error"]["Code"] in ("PreconditionFailed", "412"):
            return False
        raise

def to_bytes(row):
    return (json.dumps(row, allow_nan=False) + "\n").encode("utf-8")

def lambda_handler(event, context):
    s3 = boto3.client("s3")
    sns = boto3.client("sns")
    bucket = os.environ["BUCKET_NAME"]
    failures = []
    for record in event["Records"]:
        kinesis = record["kinesis"]
        seq = kinesis["sequenceNumber"]
        try:
            record_id = record["eventID"].replace(":", "_")
            # Kinesis arrival timestamp is stable across retries.
            arrival = datetime.fromtimestamp(kinesis["approximateArrivalTimestamp"],
                                             timezone.utc).date().isoformat()
            envelope = {"kinesis_event_id": record["eventID"], "sequence_number": seq,
                        "raw_base64": kinesis["data"]}
            store(s3, bucket, f"bronze/streaming/events/date={arrival}/{record_id}.json",
                  to_bytes(envelope))
            try:
                original = json.loads(base64.b64decode(kinesis["data"], validate=True))
                date = validate(original)
                row = enrich(original)
            except (ValueError, KeyError, TypeError, AttributeError, binascii.Error):
                store(s3, bucket, f"quarantine/streaming/{record_id}.json",
                      to_bytes({**envelope, "reason": "invalid_event"}))
                continue
            suffix = f"date={date}/{row['event_id']}.json"
            store(s3, bucket, f"silver/streaming/events/{suffix}", to_bytes(row))
            # Keep the old Athena table and event readers working.
            store(s3, bucket, f"streaming/events/{suffix}", to_bytes(row))
            if (row.get("occupancy_status") == "HIGH"
                    or row.get("temperature_status") in ("BELOW_DEMO_RANGE", "ABOVE_DEMO_RANGE")):
                sns.publish(TopicArn=os.environ["TOPIC_ARN"],
                            Subject="SIMULATED Terminal360 tank alert",
                            Message=json.dumps(row, allow_nan=False))
        except Exception:
            failures.append({"itemIdentifier": seq})
            print("Record processing failed; sequence", seq)
            # Preserve partition ordering: retry from the first failed sequence.
            break
    return {"batchItemFailures": failures}
