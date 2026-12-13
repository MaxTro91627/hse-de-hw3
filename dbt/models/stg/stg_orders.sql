select
    nullif(order_id, '')::int           as order_id,
    nullif(customer_id, '')::int        as customer_id,
    nullif(order_ts, '')::timestamp     as order_ts,
    nullif(amount, '')::numeric(12, 2)  as amount,
    nullif(status, '')                  as status,
    nullif(updated_at, '')::timestamp   as updated_at,
    batch_id
from {{ source('raw', 'orders') }}
where batch_id = '{{ var("batch_id") }}'::date
