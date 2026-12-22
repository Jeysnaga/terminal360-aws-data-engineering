BEGIN;

-- 1. Check the original record
SELECT event_id, mass_mt, created_at, updated_at
FROM public.terminal360_fact_product_movements
WHERE event_id = 'EVT0000001';

-- 2. Simulate an application updating a transaction
UPDATE public.terminal360_fact_product_movements
SET mass_mt = mass_mt + 10
WHERE event_id = 'EVT0000001';

-- 3. Check whether the timestamp changed
SELECT event_id, mass_mt, created_at, updated_at
FROM public.terminal360_fact_product_movements
WHERE event_id = 'EVT0000001';

-- 4. Undo the test changes
ROLLBACK;