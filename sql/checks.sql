\pset footer off

\echo '== raw: строки по пакетам'
SELECT 'raw.customers' AS tbl, batch_id, count(*) AS rows FROM raw.customers GROUP BY batch_id
UNION ALL
SELECT 'raw.orders', batch_id, count(*) FROM raw.orders GROUP BY batch_id
ORDER BY tbl, batch_id;

\echo '== ods.orders: строки и уникальность ключа'
SELECT count(*) AS rows,
       count(DISTINCT order_id) AS distinct_order_id,
       count(*) - count(DISTINCT order_id) AS duplicates,
       min(order_ts)::date AS min_order_date,
       max(order_ts)::date AS max_order_date
FROM ods.orders;

\echo '== ods.orders: статусы'
SELECT status, count(*) FROM ods.orders GROUP BY status ORDER BY status;

\echo '== ods.customers_history: версии'
SELECT count(*) AS versions,
       count(DISTINCT customer_id) AS customers,
       count(*) FILTER (WHERE dbt_valid_to IS NULL) AS current_versions
FROM ods.customers_history;

\echo '== ods.customers_history: клиенты с историей'
SELECT customer_id, city, dbt_valid_from, dbt_valid_to, dbt_valid_to IS NULL AS is_current
FROM ods.customers_history
WHERE customer_id IN (SELECT customer_id FROM ods.customers_history GROUP BY customer_id HAVING count(*) > 1)
   OR customer_id = 33
ORDER BY customer_id, dbt_valid_from;

\echo '== ods.customers: текущий срез'
SELECT count(*) AS rows, count(DISTINCT customer_id) AS distinct_customer_id FROM ods.customers;

\echo '== meta.batch_log: прогресс'
SELECT batch_id, source_dir, raw_customers_rows, raw_orders_rows, ods_orders_rows, ods_customers_rows, run_id, finished_at
FROM meta.batch_log ORDER BY batch_id;
