CREATE SCHEMA IF NOT EXISTS gold;

CREATE TABLE IF NOT EXISTS gold.gold_monthly_energy (
    "terminal" VARCHAR(1024),
    "month" DATE,
    "site" VARCHAR(1024),
    "electricity_kwh" DECIMAL(20,4),
    "electricity_period_end" DATE,
    "electricity_period_status" VARCHAR(1024),
    "electricity_data_source" VARCHAR(1024),
    "solar_kwh" DECIMAL(20,4),
    "solar_period_end" DATE,
    "solar_period_status" VARCHAR(1024),
    "solar_data_source" VARCHAR(1024),
    "terminal_name" VARCHAR(1024),
    "country" VARCHAR(1024)
) DISTSTYLE AUTO;

CREATE TABLE IF NOT EXISTS gold.gold_monthly_finance (
    "terminal" VARCHAR(1024),
    "month" DATE,
    "metric" VARCHAR(1024),
    "actual_sgd_million" DECIMAL(20,4),
    "budget_sgd_million" DECIMAL(20,4),
    "forecast_sgd_million" DECIMAL(20,4),
    "data_source" VARCHAR(1024),
    "period_status" VARCHAR(1024),
    "created_at" TIMESTAMP,
    "updated_at" TIMESTAMP,
    "actual_minus_budget_sgd_million" DECIMAL(21,4),
    "actual_budget_variance_pct" DECIMAL(30,4),
    "forecast_minus_budget_sgd_million" DECIMAL(21,4),
    "terminal_name" VARCHAR(1024),
    "country" VARCHAR(1024)
) DISTSTYLE AUTO;

CREATE TABLE IF NOT EXISTS gold.gold_monthly_movements (
    "customer_id" VARCHAR(1024),
    "terminal" VARCHAR(1024),
    "month" DATE,
    "product" VARCHAR(1024),
    "transaction_count" BIGINT,
    "inbound_mt" DECIMAL(30,4),
    "outbound_mt" DECIMAL(30,4),
    "unknown_direction_mt" DECIMAL(30,4),
    "flagged_throughput_mt" DECIMAL(30,4),
    "flagged_transaction_count" BIGINT,
    "unknown_direction_count" BIGINT,
    "missing_mass_count" BIGINT,
    "net_directional_mt" DECIMAL(31,4),
    "terminal_name" VARCHAR(1024),
    "country" VARCHAR(1024),
    "customer_name" VARCHAR(1024)
) DISTSTYLE AUTO;

CREATE TABLE IF NOT EXISTS gold.gold_monthly_occupancy (
    "terminal" VARCHAR(1024),
    "month" DATE,
    "period_end" DATE,
    "period_status" VARCHAR(1024),
    "data_source" VARCHAR(1024),
    "capacity_m3" DECIMAL(20,4),
    "occupied_m3" DECIMAL(20,4),
    "empty_m3" DECIMAL(20,4),
    "occupancy_pct" DECIMAL(10,4),
    "created_at" TIMESTAMP,
    "updated_at" TIMESTAMP,
    "calculated_occupancy_pct" DECIMAL(29,4),
    "terminal_name" VARCHAR(1024),
    "country" VARCHAR(1024)
) DISTSTYLE AUTO;

CREATE TABLE IF NOT EXISTS gold.gold_monthly_reported_throughput (
    "customer_id" VARCHAR(1024),
    "terminal" VARCHAR(1024),
    "month" DATE,
    "source_record_count" BIGINT,
    "unreviewed_source_sum_mt" DECIMAL(30,4),
    "unreviewed_source_sum_m3" DECIMAL(30,4),
    "source_period_end" DATE,
    "source_period_status" VARCHAR(1024),
    "source_data_source" VARCHAR(1024),
    "reporting_quality_status" VARCHAR(1024),
    "reported_throughput_mt" DECIMAL(30,4),
    "reported_throughput_m3" DECIMAL(30,4),
    "terminal_name" VARCHAR(1024),
    "country" VARCHAR(1024),
    "customer_name" VARCHAR(1024)
) DISTSTYLE AUTO;
