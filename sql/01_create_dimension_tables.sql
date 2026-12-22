BEGIN;

-- 1. Terminal dimension
CREATE TABLE public.terminal360_dim_terminal (
    terminal_id VARCHAR(20) PRIMARY KEY,
    terminal_name TEXT NOT NULL,
    country VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 2. Customer dimension
CREATE TABLE public.terminal360_dim_customer (
    customer_id VARCHAR(30) PRIMARY KEY,
    customer_name TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 3. Product dimension
CREATE TABLE public.terminal360_dim_product (
    product TEXT PRIMARY KEY,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 4. Date dimension
CREATE TABLE public.terminal360_dim_date (
    date DATE PRIMARY KEY,
    year INTEGER NOT NULL,
    month INTEGER NOT NULL CHECK (month BETWEEN 1 AND 12),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 5. Tank dimension
CREATE TABLE public.terminal360_dim_tank (
    tank_id VARCHAR(30) PRIMARY KEY,
    terminal VARCHAR(20) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT terminal360_fk_tank_terminal
        FOREIGN KEY (terminal)
        REFERENCES public.terminal360_dim_terminal(terminal_id)
);

COMMIT;