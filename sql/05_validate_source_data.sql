SELECT 'dim_terminal' AS table_name, COUNT(*) AS row_count
FROM public.terminal360_dim_terminal

UNION ALL
SELECT 'dim_customer', COUNT(*)
FROM public.terminal360_dim_customer

UNION ALL
SELECT 'dim_product', COUNT(*)
FROM public.terminal360_dim_product

UNION ALL
SELECT 'dim_date', COUNT(*)
FROM public.terminal360_dim_date

UNION ALL
SELECT 'dim_tank', COUNT(*)
FROM public.terminal360_dim_tank

UNION ALL
SELECT 'fact_product_movements', COUNT(*)
FROM public.terminal360_fact_product_movements

UNION ALL
SELECT 'fact_electricity', COUNT(*)
FROM public.terminal360_fact_electricity

UNION ALL
SELECT 'fact_solar', COUNT(*)
FROM public.terminal360_fact_solar

UNION ALL
SELECT 'fact_finance', COUNT(*)
FROM public.terminal360_fact_finance

UNION ALL
SELECT 'fact_tank_occupancy', COUNT(*)
FROM public.terminal360_fact_tank_occupancy

UNION ALL
SELECT 'fact_reported_throughput', COUNT(*)
FROM public.terminal360_fact_reported_throughput

ORDER BY table_name;