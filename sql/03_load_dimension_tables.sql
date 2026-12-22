BEGIN;

\copy public.terminal360_dim_terminal (terminal_id, terminal_name, country) FROM 'data/source/dim_terminal.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

\copy public.terminal360_dim_customer (customer_id, customer_name) FROM 'data/source/dim_customer.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

\copy public.terminal360_dim_product (product) FROM 'data/source/dim_product.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

\copy public.terminal360_dim_date (date, year, month) FROM 'data/source/dim_date.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

\copy public.terminal360_dim_tank (tank_id, terminal) FROM 'data/source/dim_tank.csv' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8');

COMMIT;