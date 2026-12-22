BEGIN;

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'terminal360_dim_terminal',
        'terminal360_dim_customer',
        'terminal360_dim_product',
        'terminal360_dim_date',
        'terminal360_dim_tank',
        'terminal360_fact_product_movements',
        'terminal360_fact_electricity',
        'terminal360_fact_solar',
        'terminal360_fact_finance',
        'terminal360_fact_tank_occupancy',
        'terminal360_fact_reported_throughput'
    ]
    LOOP
        EXECUTE format(
            'CREATE INDEX IF NOT EXISTS %I
             ON public.%I (updated_at)',
            'idx_' || tbl || '_updated_at',
            tbl
        );
    END LOOP;
END;
$$;

COMMIT;