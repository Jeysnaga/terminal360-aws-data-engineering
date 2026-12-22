CREATE SCHEMA IF NOT EXISTS streaming;

CREATE TABLE IF NOT EXISTS streaming.fact_operational_events (
    schema_version integer NOT NULL,
    event_id varchar(36) NOT NULL,
    terminal varchar(16) NOT NULL,
    event_type varchar(32) NOT NULL,
    event_timestamp timestamptz NOT NULL,
    data_source varchar(32) NOT NULL,
    is_synthetic boolean NOT NULL,
    movement varchar(8),
    mass_mt double precision,
    tank_id varchar(64),
    capacity_m3 double precision,
    occupied_m3 double precision,
    energy_kwh double precision,
    occupancy_pct double precision,
    occupancy_status varchar(16),
    temperature_c double precision,
    target_temperature_c double precision,
    min_temperature_c double precision,
    max_temperature_c double precision,
    temperature_status varchar(32)
)
DISTSTYLE AUTO
SORTKEY(event_timestamp);

CREATE OR REPLACE VIEW streaming.v_latest_tank_telemetry AS
SELECT terminal,tank_id,event_timestamp,capacity_m3,occupied_m3,occupancy_pct,
       occupancy_status,temperature_c,target_temperature_c,min_temperature_c,
       max_temperature_c,temperature_status,is_synthetic
FROM (
    SELECT e.*, ROW_NUMBER() OVER (
        PARTITION BY terminal,tank_id ORDER BY event_timestamp DESC,event_id DESC
    ) AS rn
    FROM streaming.fact_operational_events e
    WHERE event_type = 'TANK_OCCUPANCY' AND is_synthetic = true
) x WHERE rn = 1;

CREATE OR REPLACE VIEW streaming.v_recent_product_movements AS
SELECT event_id,terminal,event_timestamp,movement,mass_mt,is_synthetic
FROM streaming.fact_operational_events
WHERE event_type = 'PRODUCT_MOVEMENT' AND is_synthetic = true;

CREATE OR REPLACE VIEW streaming.v_operational_alerts AS
SELECT event_id,terminal,tank_id,event_timestamp,occupancy_pct,occupancy_status,
       temperature_c,target_temperature_c,min_temperature_c,max_temperature_c,
       temperature_status,is_synthetic
FROM streaming.fact_operational_events
WHERE is_synthetic = true AND
    (occupancy_status = 'HIGH' OR
     temperature_status IN ('BELOW_DEMO_RANGE','ABOVE_DEMO_RANGE'));

GRANT USAGE ON SCHEMA streaming TO terminal360_bi;

GRANT SELECT ON TABLE streaming.fact_operational_events,streaming.v_latest_tank_telemetry,
streaming.v_recent_product_movements,streaming.v_operational_alerts TO terminal360_bi;
