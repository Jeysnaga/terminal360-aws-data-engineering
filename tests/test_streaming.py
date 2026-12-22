import unittest
from src.streaming.consumer import validate

class ValidationTest(unittest.TestCase):
    def setUp(self):
        self.event={"schema_version":1,"is_synthetic":True,"data_source":"SIMULATOR",
          "terminal":"TDS","event_id":"6b97de12-879a-4d64-b861-e14e245e739a",
          "event_timestamp":"2026-12-21T14:10:00+00:00","event_type":"PRODUCT_MOVEMENT",
          "movement":"IN","mass_mt":12.5}
    def test_valid(self):
        self.assertEqual(validate(self.event),"2026-12-21")
    def test_negative(self):
        self.event["mass_mt"]=-1
        with self.assertRaises(ValueError): validate(self.event)
    def test_non_synthetic(self):
        self.event["is_synthetic"]=False
        with self.assertRaises(ValueError): validate(self.event)
    def test_invalid_occupancy(self):
        self.event.update(event_type="TANK_OCCUPANCY",tank_id="SIM",capacity_m3=100,occupied_m3=101)
        with self.assertRaises(ValueError): validate(self.event)
    def test_nan(self):
        self.event["mass_mt"]=float("nan")
        with self.assertRaises(ValueError): validate(self.event)
