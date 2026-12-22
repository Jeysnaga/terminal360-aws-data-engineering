-- Athena, database terminal360_itc_streaming, workgroup jeya-terminal360-itc-streaming
-- Synthetic records are separate from historical business data.
SELECT terminal, movement, COUNT(*) AS events, SUM(mass_mt) AS mass_mt
FROM terminal360_itc_streaming.events
WHERE event_type = 'PRODUCT_MOVEMENT' AND is_synthetic = true
GROUP BY terminal, movement;
SELECT terminal, tank_id, event_timestamp,
       100.0 * occupied_m3 / NULLIF(capacity_m3, 0) AS occupancy_pct
FROM terminal360_itc_streaming.events
WHERE event_type = 'TANK_OCCUPANCY' AND is_synthetic = true
ORDER BY event_timestamp DESC;
SELECT terminal, event_timestamp, energy_kwh
FROM terminal360_itc_streaming.events
WHERE event_type = 'ENERGY_READING' AND is_synthetic = true
ORDER BY event_timestamp DESC;
