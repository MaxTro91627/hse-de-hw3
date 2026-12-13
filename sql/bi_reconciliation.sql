\pset footer off

\echo '== витрина, город Kazan, 2026-12-01 .. 2026-12-03 (как в дашборде с фильтром)'
SELECT sum(revenue) AS revenue,
       sum(paid_orders_cnt) AS paid,
       round(sum(revenue) / nullif(sum(paid_orders_cnt), 0), 2) AS avg_check,
       round(100.0 * sum(cancelled_orders_cnt) / nullif(sum(orders_cnt), 0), 1) AS cancel_share
FROM mart.sales_daily_city
WHERE city = 'Kazan' AND order_date BETWEEN '2026-12-01' AND '2026-12-03';

\echo '== то же по ods напрямую: город клиента на момент заказа из customers_history'
SELECT sum(o.amount) FILTER (WHERE o.status = 'paid') AS revenue,
       count(*) FILTER (WHERE o.status = 'paid') AS paid
FROM ods.orders o
JOIN LATERAL (
    SELECT h.city FROM ods.customers_history h
    WHERE h.customer_id = o.customer_id
    ORDER BY h.dbt_valid_from <= o.order_ts DESC,
             CASE WHEN h.dbt_valid_from <= o.order_ts THEN h.dbt_valid_from END DESC,
             h.dbt_valid_from
    LIMIT 1
) c ON true
WHERE c.city = 'Kazan' AND o.order_ts >= '2026-12-01' AND o.order_ts < '2026-12-04';

\echo '== витрина, все города'
SELECT sum(revenue) AS revenue,
       sum(paid_orders_cnt) AS paid,
       round(sum(revenue) / nullif(sum(paid_orders_cnt), 0), 2) AS avg_check,
       round(100.0 * sum(cancelled_orders_cnt) / nullif(sum(orders_cnt), 0), 1) AS cancel_share
FROM mart.sales_daily_city
WHERE order_date BETWEEN '2026-12-01' AND '2026-12-03';
