BEGIN;

CREATE TABLE public.terminal360_etl_watermark (
    table_name TEXT PRIMARY KEY,
    last_watermark TIMESTAMPTZ NOT NULL
        DEFAULT '1900-01-01 00:00:00+00',
    last_run_id TEXT,
    last_run_status VARCHAR(20) DEFAULT 'PENDING',
    last_rows_extracted BIGINT DEFAULT 0,
    last_successful_run TIMESTAMPTZ,
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO public.terminal360_etl_watermark (table_name)
VALUES
    ('terminal360_dim_terminal'),
    ('terminal360_dim_customer'),
    ('terminal360_dim_product'),
    ('terminal360_dim_date'),
    ('terminal360_dim_tank'),
    ('terminal360_fact_product_movements'),
    ('terminal360_fact_electricity'),
    ('terminal360_fact_solar'),
    ('terminal360_fact_finance'),
    ('terminal360_fact_tank_occupancy'),
    ('terminal360_fact_reported_throughput');

COMMIT;

SELECT *
FROM public.terminal360_etl_watermark
ORDER BY table_name;