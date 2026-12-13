\pset footer off

\echo '== mart.sales_daily_city: строки и ключ'
SELECT count(*) AS rows,
       count(DISTINCT (order_date, city)) AS distinct_keys,
       count(*) - count(DISTINCT (order_date, city)) AS duplicates
FROM mart.sales_daily_city;

\echo '== сверка с ods.orders'
SELECT 'mart' AS source, sum(orders_cnt) AS orders, sum(paid_orders_cnt) AS paid,
       sum(cancelled_orders_cnt) AS cancelled, sum(revenue) AS revenue
FROM mart.sales_daily_city
UNION ALL
SELECT 'ods', count(*), count(*) FILTER (WHERE status = 'paid'),
       count(*) FILTER (WHERE status = 'cancelled'), sum(amount) FILTER (WHERE status = 'paid')
FROM ods.orders;

\echo '== витрина по дням'
SELECT order_date, count(*) AS cities, sum(orders_cnt) AS orders, sum(paid_orders_cnt) AS paid,
       sum(cancelled_orders_cnt) AS cancelled, sum(revenue) AS revenue,
       max(last_batch_id) AS last_batch_id, max(updated_at) AS updated_at
FROM mart.sales_daily_city
GROUP BY order_date
ORDER BY order_date;

\echo '== строки витрины'
SELECT order_date, city, orders_cnt, paid_orders_cnt, cancelled_orders_cnt, revenue, last_batch_id, updated_at
FROM mart.sales_daily_city
ORDER BY order_date, city;
