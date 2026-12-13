CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS meta;

CREATE TABLE IF NOT EXISTS raw.customers (
    customer_id text,
    full_name   text,
    city        text,
    updated_at  text,
    batch_id    date        NOT NULL,
    source_file text        NOT NULL,
    loaded_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS raw.orders (
    order_id    text,
    customer_id text,
    order_ts    text,
    amount      text,
    status      text,
    updated_at  text,
    batch_id    date        NOT NULL,
    source_file text        NOT NULL,
    loaded_at   timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS raw_customers_batch_idx ON raw.customers (batch_id);
CREATE INDEX IF NOT EXISTS raw_orders_batch_idx ON raw.orders (batch_id);

CREATE TABLE IF NOT EXISTS meta.batch_log (
    batch_id           date PRIMARY KEY,
    source_dir         text        NOT NULL,
    raw_customers_rows int         NOT NULL,
    raw_orders_rows    int         NOT NULL,
    ods_orders_rows    int,
    ods_customers_rows int,
    run_id             text        NOT NULL,
    finished_at        timestamptz NOT NULL DEFAULT now()
);
