{{ config(
    materialized='incremental',
    unique_key=['order_date', 'city'],
    incremental_strategy='delete+insert'
) }}

{% if is_incremental() %}
with batch_days as (
    select distinct order_ts::date as order_date
    from {{ ref('orders') }}
    where last_batch_id = '{{ var("batch_id") }}'::date
),

orders_scope as (
    select o.*
    from batch_days d
    join {{ ref('orders') }} o on o.order_ts >= d.order_date and o.order_ts < d.order_date + 1
),
{% else %}
with orders_scope as (
    select * from {{ ref('orders') }}
),
{% endif %}

orders as (
    select
        o.order_id,
        o.order_ts::date as order_date,
        o.amount,
        o.status,
        o.last_batch_id,
        c.city
    from orders_scope o
    left join lateral (
        select h.city
        from {{ ref('customers_history') }} h
        where h.customer_id = o.customer_id
        order by h.dbt_valid_from <= o.order_ts desc,
                 case when h.dbt_valid_from <= o.order_ts then h.dbt_valid_from end desc,
                 h.dbt_valid_from
        limit 1
    ) c on true
)

{% if is_incremental() %}
, affected as (
    select distinct order_date, city
    from orders
    where last_batch_id = '{{ var("batch_id") }}'::date
)
{% endif %}

select
    o.order_date,
    o.city,
    count(*) as orders_cnt,
    count(*) filter (where o.status = 'paid') as paid_orders_cnt,
    count(*) filter (where o.status = 'cancelled') as cancelled_orders_cnt,
    coalesce(sum(o.amount) filter (where o.status = 'paid'), 0)::numeric(14, 2) as revenue,
    max(o.last_batch_id) as last_batch_id,
    now() as updated_at
from orders o
{% if is_incremental() %}
join affected a on a.order_date = o.order_date and a.city = o.city
{% endif %}
group by o.order_date, o.city
