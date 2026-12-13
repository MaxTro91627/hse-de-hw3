\pset footer off
\timing off

DROP SCHEMA IF EXISTS bench CASCADE;
CREATE SCHEMA bench;

SELECT setseed(0.42);

CREATE TABLE bench.orders AS
SELECT
    g AS order_id,
    1 + (random() * 19999)::int AS customer_id,
    ts AS order_ts,
    round((300 + random() * 14700)::numeric, 2) AS amount,
    (ARRAY['created', 'paid', 'cancelled'])[1 + (random() * 2)::int] AS status,
    ts::date AS last_batch_id
FROM (
    SELECT g, timestamp '2026-09-01' + (g % 100) * interval '1 day' + random() * interval '23 hours' AS ts
    FROM generate_series(1, 1000000) g
) s;

CREATE TABLE bench.customers_history AS
SELECT
    c AS customer_id,
    (ARRAY['Moscow', 'Saint Petersburg', 'Kazan', 'Novosibirsk', 'Yekaterinburg', 'Nizhny Novgorod', 'Samara'])[1 + (random() * 6)::int] AS city,
    timestamp '2026-08-01' + v * interval '30 days' AS dbt_valid_from
FROM generate_series(1, 20000) c, generate_series(0, 2) v;

CREATE INDEX ON bench.customers_history (customer_id, dbt_valid_from);
ANALYZE bench.orders;
ANALYZE bench.customers_history;

CREATE VIEW bench.mart_before AS
WITH orders AS (
    SELECT o.order_id, o.order_ts::date AS order_date, o.amount, o.status, o.last_batch_id, c.city
    FROM bench.orders o
    LEFT JOIN LATERAL (
        SELECT h.city FROM bench.customers_history h
        WHERE h.customer_id = o.customer_id
        ORDER BY h.dbt_valid_from <= o.order_ts DESC,
                 CASE WHEN h.dbt_valid_from <= o.order_ts THEN h.dbt_valid_from END DESC,
                 h.dbt_valid_from
        LIMIT 1
    ) c ON true
),
affected AS (
    SELECT DISTINCT order_date, city FROM orders WHERE last_batch_id = date '2026-11-15'
)
SELECT o.order_date, o.city, count(*) AS orders_cnt, sum(o.amount) FILTER (WHERE o.status = 'paid') AS revenue
FROM orders o
JOIN affected a ON a.order_date = o.order_date AND a.city = o.city
GROUP BY o.order_date, o.city;

CREATE VIEW bench.mart_after AS
WITH batch_days AS (
    SELECT DISTINCT order_ts::date AS order_date
    FROM bench.orders
    WHERE last_batch_id = date '2026-11-15'
),
orders AS (
    SELECT o.order_id, o.order_ts::date AS order_date, o.amount, o.status, o.last_batch_id, c.city
    FROM batch_days d
    JOIN bench.orders o ON o.order_ts >= d.order_date AND o.order_ts < d.order_date + 1
    LEFT JOIN LATERAL (
        SELECT h.city FROM bench.customers_history h
        WHERE h.customer_id = o.customer_id
        ORDER BY h.dbt_valid_from <= o.order_ts DESC,
                 CASE WHEN h.dbt_valid_from <= o.order_ts THEN h.dbt_valid_from END DESC,
                 h.dbt_valid_from
        LIMIT 1
    ) c ON true
),
affected AS (
    SELECT DISTINCT order_date, city FROM orders WHERE last_batch_id = date '2026-11-15'
)
SELECT o.order_date, o.city, count(*) AS orders_cnt, sum(o.amount) FILTER (WHERE o.status = 'paid') AS revenue
FROM orders o
JOIN affected a ON a.order_date = o.order_date AND a.city = o.city
GROUP BY o.order_date, o.city;

\echo '== объём'
SELECT (SELECT count(*) FROM bench.orders) AS orders,
       (SELECT count(*) FROM bench.orders WHERE last_batch_id = date '2026-11-15') AS orders_in_batch,
       pg_size_pretty(pg_relation_size('bench.orders')) AS orders_size;

\echo '== до: город для всех заказов, потом отбор групп пакета; индексов на orders нет'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY ON) SELECT * FROM bench.mart_before;

CREATE INDEX ON bench.orders (last_batch_id);
CREATE INDEX ON bench.orders (order_ts);
ANALYZE bench.orders;

\echo '== после: заказы пакета по индексу, пересчёт только затронутых дней'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY ON) SELECT * FROM bench.mart_after;

\echo '== результаты совпадают: строк, которые есть только в одном варианте'
SELECT (SELECT count(*) FROM (SELECT * FROM bench.mart_before EXCEPT SELECT * FROM bench.mart_after) x)
     + (SELECT count(*) FROM (SELECT * FROM bench.mart_after EXCEPT SELECT * FROM bench.mart_before) y) AS diff_rows,
       (SELECT count(*) FROM bench.mart_after) AS groups;

DROP SCHEMA bench CASCADE;
