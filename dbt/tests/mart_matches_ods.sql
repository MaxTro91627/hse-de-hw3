with mart as (
    select
        sum(orders_cnt) as orders_cnt,
        sum(paid_orders_cnt) as paid_orders_cnt,
        sum(cancelled_orders_cnt) as cancelled_orders_cnt,
        sum(revenue) as revenue
    from {{ ref('sales_daily_city') }}
),
ods as (
    select
        count(*) as orders_cnt,
        count(*) filter (where status = 'paid') as paid_orders_cnt,
        count(*) filter (where status = 'cancelled') as cancelled_orders_cnt,
        coalesce(sum(amount) filter (where status = 'paid'), 0) as revenue
    from {{ ref('orders') }}
)
select mart.*, ods.*
from mart, ods
where mart.orders_cnt <> ods.orders_cnt
   or mart.paid_orders_cnt <> ods.paid_orders_cnt
   or mart.cancelled_orders_cnt <> ods.cancelled_orders_cnt
   or mart.revenue <> ods.revenue
