"""Synthetic Terminal360 events; temperatures are demo values, not operating limits."""
import json
import os
import random
import uuid
from datetime import datetime, timezone
import boto3

TERMINALS = ("TDS", "TDSC", "TDHS")
KINDS = ("PRODUCT_MOVEMENT", "TANK_OCCUPANCY", "ENERGY_READING")
# Arbitrary simulated profile for each tank number, NOT a physical operating limit.
DEMO_PROFILES = {1: (18.0, 16.0, 20.0), 2: (22.0, 20.0, 24.0), 3: (26.0, 24.0, 28.0)}

def make_event(request):
    terminal = request.get("terminal") or random.choice(TERMINALS)
    kind = request.get("event_type") or random.choice(KINDS)
    if terminal not in TERMINALS or kind not in KINDS:
        raise ValueError("Unknown synthetic terminal or event type")
    record = {
        "schema_version": 1,
        "event_id": str(uuid.uuid4()),
        "terminal": terminal,
        "event_type": kind,
        "event_timestamp": datetime.now(timezone.utc).isoformat(),
        "data_source": "SIMULATOR",
        "is_synthetic": True,
    }
    if kind == "PRODUCT_MOVEMENT":
        record.update(movement=random.choice(("IN", "OUT")),
                      mass_mt=round(random.uniform(10, 500), 4))
    elif kind == "TANK_OCCUPANCY":
        number = request.get("tank_number", random.randint(1, 3))
        if type(number) is not int or number not in DEMO_PROFILES:
            raise ValueError("Synthetic tank_number must be 1, 2 or 3")
        target, minimum, maximum = DEMO_PROFILES[number]
        record.update(
            tank_id=f"SIM-{terminal}-{number:02d}",
            capacity_m3=10000.0,
            occupied_m3=round(random.uniform(6500, 9900), 2),
            temperature_c=round(target + random.uniform(-5, 5), 2),
            target_temperature_c=target,
            min_temperature_c=minimum,
            max_temperature_c=maximum,
        )
    else:
        record.update(energy_kwh=round(random.uniform(10, 200), 4))
    return record

def lambda_handler(event, context):
    record = make_event(event or {})
    result = boto3.client("kinesis").put_record(
        StreamName=os.environ["STREAM_NAME"],
        Data=json.dumps(record).encode("utf-8"),
        PartitionKey=record["terminal"],
    )
    return {"event_id": record["event_id"], "shard_id": result["ShardId"],
            "event_type": record["event_type"], "terminal": record["terminal"],
            "tank_id": record.get("tank_id")}
