{{ config(
    materialized='incremental',
    unique_key='order_id',
    incremental_strategy='delete+insert',
    post_hook=[
        "create index if not exists orders_last_batch_id_idx on {{ this }} (last_batch_id)",
        "create index if not exists orders_order_ts_idx on {{ this }} (order_ts)"
    ]
) }}

select
    s.order_id,
    s.customer_id,
    s.order_ts,
    s.amount,
    s.status,
    s.updated_at,
    s.batch_id as last_batch_id,
    now() as processed_at
from {{ ref('stg_orders') }} s
{% if is_incremental() %}
left join {{ this }} t on t.order_id = s.order_id
where t.order_id is null or s.updated_at >= t.updated_at
{% endif %}
