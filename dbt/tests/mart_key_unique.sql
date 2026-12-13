select order_date, city, count(*)
from {{ ref('sales_daily_city') }}
group by order_date, city
having count(*) > 1
