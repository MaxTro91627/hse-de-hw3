select
    nullif(customer_id, '')::int        as customer_id,
    nullif(full_name, '')               as full_name,
    nullif(city, '')                    as city,
    nullif(updated_at, '')::timestamp   as updated_at,
    batch_id
from {{ source('raw', 'customers') }}
where batch_id = '{{ var("batch_id") }}'::date
