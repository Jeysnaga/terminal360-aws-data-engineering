BEGIN;

-- Reusable function to update the timestamp
CREATE OR REPLACE FUNCTION public.terminal360_set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = clock_timestamp();
    RETURN NEW;
END;
$$;

-- Apply the trigger to all 11 Terminal360 tables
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
            'CREATE TRIGGER trg_terminal360_updated_at
             BEFORE UPDATE ON public.%I
             FOR EACH ROW
             EXECUTE FUNCTION public.terminal360_set_updated_at()',
            tbl
        );
    END LOOP;
END;
$$;

COMMIT;