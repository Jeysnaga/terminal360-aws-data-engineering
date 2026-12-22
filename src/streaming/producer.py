import json
import os
import random
import uuid
from datetime import datetime, timezone
import boto3

def lambda_handler(event, context):
    terminal = random.choice(["TDS", "TDSC", "TDHS"])
    kind = random.choice(["PRODUCT_MOVEMENT", "TANK_OCCUPANCY", "ENERGY_READING"])
    record = {
        "schema_version": 1, "event_id": str(uuid.uuid4()),
        "terminal": terminal, "event_type": kind,
        "event_timestamp": datetime.now(timezone.utc).isoformat(),
        "data_source": "SIMULATOR", "is_synthetic": True
    }
    if kind == "PRODUCT_MOVEMENT":
        record.update(movement=random.choice(["IN", "OUT"]), mass_mt=round(random.uniform(10, 500), 4))
    elif kind == "TANK_OCCUPANCY":
        capacity = 10000
        occupied = round(random.uniform(6500, 9900), 2)
        record.update(tank_id="SIM-" + terminal, capacity_m3=capacity, occupied_m3=occupied)
    else:
        record.update(energy_kwh=round(random.uniform(10, 200), 4))
    result = boto3.client("kinesis").put_record(
        StreamName=os.environ["STREAM_NAME"], Data=json.dumps(record).encode("utf-8"),
        PartitionKey=terminal)
    return {"event_id": record["event_id"], "shard_id": result["ShardId"]}
