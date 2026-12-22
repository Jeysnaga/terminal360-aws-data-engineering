BEGIN;

DO $$
BEGIN
    IF current_database() <> 'testdb'
       OR current_user <> 'team_user' THEN
        RAISE EXCEPTION 'Incorrect database or user. Cleanup cancelled.';
    END IF;
END;
$$;

-- Drop fact tables first
DROP TABLE IF EXISTS public.terminal360_fact_product_movements;
DROP TABLE IF EXISTS public.terminal360_fact_reported_throughput;
DROP TABLE IF EXISTS public.terminal360_fact_electricity;
DROP TABLE IF EXISTS public.terminal360_fact_solar;
DROP TABLE IF EXISTS public.terminal360_fact_finance;
DROP TABLE IF EXISTS public.terminal360_fact_tank_occupancy;

-- Drop dimension tables
DROP TABLE IF EXISTS public.terminal360_dim_tank;
DROP TABLE IF EXISTS public.terminal360_dim_customer;
DROP TABLE IF EXISTS public.terminal360_dim_product;
DROP TABLE IF EXISTS public.terminal360_dim_date;
DROP TABLE IF EXISTS public.terminal360_dim_terminal;

-- Drop watermark control table
DROP TABLE IF EXISTS public.terminal360_etl_watermark;

-- Drop timestamp trigger function
DROP FUNCTION IF EXISTS public.terminal360_set_updated_at();

COMMIT;
