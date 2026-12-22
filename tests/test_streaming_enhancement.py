import base64
import json
import os
import unittest
from unittest.mock import patch
from src.streaming.producer import make_event
from src.streaming.consumer import validate, enrich, lambda_handler

class StreamingEnhancementTest(unittest.TestCase):
    def tank(self):
        return make_event({"event_type": "TANK_OCCUPANCY", "terminal": "TDS", "tank_number": 1})

    def test_tank(self):
        e = self.tank()
        self.assertEqual(e["tank_id"], "SIM-TDS-01")
        validate(e)
        self.assertIn("temperature_status", enrich(e))

    def test_old_occupancy(self):
        e = self.tank()
        for k in ("temperature_c", "target_temperature_c", "min_temperature_c", "max_temperature_c"):
            del e[k]
        validate(e)
        self.assertNotIn("temperature_status", enrich(e))

    def test_partial_temperature_rejected(self):
        e = self.tank()
        del e["max_temperature_c"]
        with self.assertRaises(ValueError):
            validate(e)

    def test_bad_range_rejected(self):
        e = self.tank()
        e["min_temperature_c"] = e["max_temperature_c"] + 1
        with self.assertRaises(ValueError):
            validate(e)

    def test_derived_status(self):
        e = self.tank()
        e["temperature_c"] = e["max_temperature_c"] + 1
        e["occupied_m3"] = e["capacity_m3"]
        validate(e)
        row = enrich(e)
        self.assertEqual(row["temperature_status"], "ABOVE_DEMO_RANGE")
        self.assertEqual(row["occupancy_status"], "HIGH")

    def test_medallion_and_compatibility(self):
        e = self.tank()
        rec = {"eventID": "shard:1", "kinesis": {
            "sequenceNumber": "1", "approximateArrivalTimestamp": 1797965442,
            "data": base64.b64encode(json.dumps(e).encode()).decode()}}
        with patch.dict(os.environ, {"BUCKET_NAME": "bucket", "TOPIC_ARN": "topic"}), \
             patch("src.streaming.consumer.boto3.client"), \
             patch("src.streaming.consumer.store") as put:
            self.assertEqual(lambda_handler({"Records": [rec]}, None), {"batchItemFailures": []})
            keys = [call.args[2] for call in put.call_args_list]
            self.assertTrue(any(x.startswith("bronze/streaming/") for x in keys))
            self.assertTrue(any(x.startswith("silver/streaming/") for x in keys))
            self.assertTrue(any(x.startswith("streaming/events/") for x in keys))

if __name__ == "__main__":
    unittest.main()
