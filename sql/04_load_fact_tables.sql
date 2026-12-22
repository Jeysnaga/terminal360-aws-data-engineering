BEGIN;

-- 1. Product Movements
\copy public.terminal360_fact_product_movements (report_month, event_date, terminal, site, customer_id, tank_id, order_id, transport_id, product, activity, movement, mass_mt, throughput_flag, data_source, date_precision, event_id) FROM 'data/source/fact_product_movements.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

-- 2. Electricity
\copy public.terminal360_fact_electricity (month, period_end, period_status, data_source, terminal, site, energy_kwh) FROM 'data/source/fact_electricity.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

-- 3. Solar
\copy public.terminal360_fact_solar (month, period_end, period_status, data_source, terminal, site, solar_kwh) FROM 'data/source/fact_solar.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

-- 4. Finance
\copy public.terminal360_fact_finance (month, terminal, metric, actual_sgd_million, budget_sgd_million, forecast_sgd_million, data_source, period_status) FROM 'data/source/fact_finance.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

-- 5. Tank Occupancy
\copy public.terminal360_fact_tank_occupancy (month, period_end, period_status, data_source, terminal, capacity_m3, occupied_m3, empty_m3, occupancy_pct) FROM 'data/source/fact_tank_occupancy.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

-- 6. Reported Throughput
\copy public.terminal360_fact_reported_throughput (month, period_end, period_status, data_source, terminal, customer_id, throughput_mt, throughput_m3) FROM 'data/source/fact_reported_throughput.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

COMMIT;