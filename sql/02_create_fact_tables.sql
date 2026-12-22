BEGIN;

-- 1. Product Movements
CREATE TABLE public.terminal360_fact_product_movements (
    event_id VARCHAR(30) PRIMARY KEY,
    report_month DATE NOT NULL,
    event_date DATE,
    terminal VARCHAR(20) NOT NULL,
    site TEXT,
    customer_id VARCHAR(30),
    tank_id VARCHAR(30),
    order_id VARCHAR(50),
    transport_id VARCHAR(50),
    product TEXT,
    activity TEXT,
    movement VARCHAR(20),
    mass_mt NUMERIC(20,4),
    throughput_flag SMALLINT,
    data_source VARCHAR(50),
    date_precision VARCHAR(20),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (terminal)
        REFERENCES public.terminal360_dim_terminal(terminal_id),
    FOREIGN KEY (customer_id)
        REFERENCES public.terminal360_dim_customer(customer_id),
    FOREIGN KEY (tank_id)
        REFERENCES public.terminal360_dim_tank(tank_id),
    FOREIGN KEY (product)
        REFERENCES public.terminal360_dim_product(product),
    FOREIGN KEY (report_month)
        REFERENCES public.terminal360_dim_date(date)
);


-- 2. Electricity
CREATE TABLE public.terminal360_fact_electricity (
    month DATE NOT NULL,
    period_end DATE,
    period_status VARCHAR(30),
    data_source VARCHAR(50),
    terminal VARCHAR(20) NOT NULL,
    site TEXT NOT NULL,
    energy_kwh NUMERIC(20,4),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (month, terminal, site),

    FOREIGN KEY (terminal)
        REFERENCES public.terminal360_dim_terminal(terminal_id),
    FOREIGN KEY (month)
        REFERENCES public.terminal360_dim_date(date)
);


-- 3. Solar Energy
CREATE TABLE public.terminal360_fact_solar (
    month DATE NOT NULL,
    period_end DATE,
    period_status VARCHAR(30),
    data_source VARCHAR(50),
    terminal VARCHAR(20) NOT NULL,
    site TEXT NOT NULL,
    solar_kwh NUMERIC(20,4),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (month, terminal, site),

    FOREIGN KEY (terminal)
        REFERENCES public.terminal360_dim_terminal(terminal_id),
    FOREIGN KEY (month)
        REFERENCES public.terminal360_dim_date(date)
);


-- 4. Finance
CREATE TABLE public.terminal360_fact_finance (
    month DATE NOT NULL,
    terminal VARCHAR(20) NOT NULL,
    metric VARCHAR(30) NOT NULL,
    actual_sgd_million NUMERIC(20,4),
    budget_sgd_million NUMERIC(20,4),
    forecast_sgd_million NUMERIC(20,4),
    data_source VARCHAR(50),
    period_status VARCHAR(30),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (month, terminal, metric),

    FOREIGN KEY (terminal)
        REFERENCES public.terminal360_dim_terminal(terminal_id),
    FOREIGN KEY (month)
        REFERENCES public.terminal360_dim_date(date)
);


-- 5. Tank Occupancy
CREATE TABLE public.terminal360_fact_tank_occupancy (
    month DATE NOT NULL,
    period_end DATE,
    period_status VARCHAR(30),
    data_source VARCHAR(50),
    terminal VARCHAR(20) NOT NULL,
    capacity_m3 NUMERIC(20,4),
    occupied_m3 NUMERIC(20,4),
    empty_m3 NUMERIC(20,4),
    occupancy_pct NUMERIC(10,4),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (month, terminal),

    FOREIGN KEY (terminal)
        REFERENCES public.terminal360_dim_terminal(terminal_id),
    FOREIGN KEY (month)
        REFERENCES public.terminal360_dim_date(date)
);


-- 6. Reported Throughput
CREATE TABLE public.terminal360_fact_reported_throughput (
    throughput_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    month DATE NOT NULL,
    period_end DATE,
    period_status VARCHAR(30),
    data_source VARCHAR(50),
    terminal VARCHAR(20) NOT NULL,
    customer_id VARCHAR(30),
    throughput_mt NUMERIC(20,4),
    throughput_m3 NUMERIC(20,4),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (terminal)
        REFERENCES public.terminal360_dim_terminal(terminal_id),
    FOREIGN KEY (customer_id)
        REFERENCES public.terminal360_dim_customer(customer_id),
    FOREIGN KEY (month)
        REFERENCES public.terminal360_dim_date(date)
);

COMMIT;