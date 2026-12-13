{{ config(materialized='table') }}

select
    customer_id,
    full_name,
    city,
    updated_at,
    dbt_valid_from as valid_from
from {{ ref('customers_history') }}
where dbt_valid_to is null
