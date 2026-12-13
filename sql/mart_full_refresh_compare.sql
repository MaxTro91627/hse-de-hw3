\pset footer off

\echo '== строки, которые отличаются у инкрементальной витрины и полного пересчёта'
SELECT 'only_incremental' AS side, order_date, city, orders_cnt, paid_orders_cnt, cancelled_orders_cnt, revenue
FROM (
    SELECT order_date, city, orders_cnt, paid_orders_cnt, cancelled_orders_cnt, revenue FROM mart_compare.incremental
    EXCEPT
    SELECT order_date, city, orders_cnt, paid_orders_cnt, cancelled_orders_cnt, revenue FROM mart.sales_daily_city
) d
UNION ALL
SELECT 'only_full_refresh', order_date, city, orders_cnt, paid_orders_cnt, cancelled_orders_cnt, revenue
FROM (
    SELECT order_date, city, orders_cnt, paid_orders_cnt, cancelled_orders_cnt, revenue FROM mart.sales_daily_city
    EXCEPT
    SELECT order_date, city, orders_cnt, paid_orders_cnt, cancelled_orders_cnt, revenue FROM mart_compare.incremental
) d;

\echo '== число строк'
SELECT (SELECT count(*) FROM mart_compare.incremental) AS incremental_rows,
       (SELECT count(*) FROM mart.sales_daily_city) AS full_refresh_rows;
