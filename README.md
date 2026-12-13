# ДЗ3. Витрина продаж и дашборд

## Задача

Потребитель: руководитель продаж интернет-магазина.

Вопросы:

1. Сколько выручки и оплаченных заказов было за период, какой средний чек?
2. Как выручка меняется по дням?
3. Какие города дают больше выручки и где выше средний чек?

## Связь с ДЗ2

Проект продолжает ДЗ2 (https://github.com/MaxTro91627/hse-de-hw2, тег `hw2`). Здесь его копия: тот же генератор данных, те же слои raw, stg и ods, тот же DAG. В ДЗ3 добавлены:

- dbt-модель `mart.sales_daily_city` и её проверки;
- задача `dbt_build_mart` в DAG, после `dbt_build_ods`;
- Grafana в docker-compose, источник данных и дашборд заданы файлами;
- индексы на `ods.orders` и `ods.customers_history` (post_hook в dbt) для инкремента витрины.

## Источник и выборка

Вход: CSV из `sample_data/`. Их создаёт детерминированный генератор `sample_data/generate.py` (seed 42), файлы лежат в репозитории.

| Пакет | Что в нём |
|---|---|
| 2026-12-01 | 40 клиентов, 200 заказов |
| 2026-12-02 | 10 новых клиентов, 3 клиента сменили город, 200 новых заказов, 20 смен статуса у заказов 01.12 |
| 2026-12-03 | клиент 5 снова сменил город, 150 новых заказов, 5 опоздавших заказов за 01.12 |

Витрина строится из `ods.orders` (текущее состояние заказа) и `ods.customers_history` (SCD2 по клиентам).

## Витрина `mart.sales_daily_city`

Гранулярность: одна строка на дату заказа и город клиента. Ключ: `(order_date, city)`, уникальность проверяется тестом.

| Поле | Тип | Правило |
|---|---|---|
| order_date | date | `order_ts::date` |
| city | text | город клиента на момент заказа: версия из `customers_history` с наибольшим `dbt_valid_from <= order_ts`; если заказ раньше первой версии, берётся первая версия |
| orders_cnt | bigint | все заказы, любой статус |
| paid_orders_cnt | bigint | заказы со статусом `paid` |
| cancelled_orders_cnt | bigint | заказы со статусом `cancelled` |
| revenue | numeric(14,2), ₽ | сумма `amount` по заказам `paid`; 0, если таких нет |
| last_batch_id | date | последний пакет, менявший заказы группы |
| updated_at | timestamptz | время пересчёта строки |

Фильтры: в витрину попадают все заказы из `ods.orders`. Плохие строки отсекаются раньше, тестами stg из ДЗ2. В выручку идут только оплаченные заказы, `created` и `cancelled` её не увеличивают.

Город берётся на момент заказа: если клиент переехал из Казани в Новосибирск, его старые заказы остаются в Казани.

Средний чек и долю отмен дашборд считает из сумм по выбранным строкам:

- средний чек = `sum(revenue) / sum(paid_orders_cnt)`;
- доля отмен = `sum(cancelled_orders_cnt) / sum(orders_cnt)`.

Поэтому в витрине хранятся только аддитивные счётчики и суммы.

Физическое представление: таблица PostgreSQL, dbt incremental, стратегия `delete+insert`, ключ `(order_date, city)`. Выбрана таблица: Grafana читает её при каждом открытии дашборда и смене фильтра, а пересчёт со SCD-соединением по всем заказам будет расти с историей. Таблица обновляется после каждого пакета.

## Путь данных

```mermaid
flowchart LR
    csv[sample_data CSV] --> raw[raw.customers / raw.orders]
    raw --> stg[stg views + тесты]
    stg --> hist[ods.customers_history SCD2]
    stg --> orders[ods.orders incremental]
    hist --> mart[mart.sales_daily_city]
    orders --> mart
    mart --> grafana[Grafana: дашборд]
```

DAG `shop_pipeline`: `find_batch`, `create_raw_tables` → `load_raw_customers`, `load_raw_orders` → `dbt_build_stg` → `dbt_snapshot_customers` → `dbt_build_ods` → `dbt_build_mart` → `register_batch`.

Код витрины: `dbt/models/mart/sales_daily_city.sql`, тесты: `dbt/models/mart/mart.yml`, `dbt/tests/mart_key_unique.sql`, `dbt/tests/mart_matches_ods.sql`.

## Обновление

Первый запуск (или `--full-refresh`) строит витрину по всем заказам.

Дальше каждый пакет пересчитывает только затронутые группы:

1. берутся дни, в которых есть заказы с `last_batch_id` текущего пакета. Сюда попадают и новые заказы, и смены статуса, и опоздавшие заказы за прошлые дни;
2. по всем заказам этих дней определяется город и собираются группы `(order_date, city)`, где есть заказы пакета;
3. эти группы считаются заново по всем их заказам, `delete+insert` заменяет старые строки.

Повтор пакета меняет те же группы на те же значения, число строк и суммы не растут.

## Запуск

Нужны Docker и Docker Compose.

```bash
cp .env.example .env
```

В `.env` задать пароли, `AIRFLOW_JWT_SECRET` и `AIRFLOW_FERNET_KEY`. Fernet-ключ:

```bash
python3 -c "import base64, os; print(base64.urlsafe_b64encode(os.urandom(32)).decode())"
```

```bash
docker compose up -d --build
```

```bash
./run_batch.sh 2026-12-01
```

```bash
./run_batch.sh 2026-12-02
```

```bash
./run_batch.sh 2026-12-03
```

`run_batch.sh` запускает DAG с параметром `batch_date`, ждёт конца и печатает статусы задач. Airflow: http://localhost:8091.

Проверки витрины:

```bash
docker compose exec -T postgres bash -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB -f -' < sql/mart_checks.sql
```

## BI

Grafana 13.3.3 поднимается в том же compose: http://localhost:3001. Анонимный вход с ролью Viewer, логин `admin` с паролем `GRAFANA_ADMIN_PASSWORD` из `.env` нужен для правки.

Подключение и дашборд создаются из файлов при старте:

- `grafana/provisioning/datasources/dwh.yml`: источник PostgreSQL `postgres:5432`, база и пользователь из `.env`;
- `grafana/provisioning/dashboards/dashboards.yml` и `grafana/dashboards/sales.json`: дашборд «Продажи по дням и городам».


Карточки (все запросы к `mart.sales_daily_city`, тексты SQL в `sales.json`):

| Карточка | Единица | Расчёт |
|---|---|---|
| Выручка | ₽ | `sum(revenue)` |
| Оплаченные заказы | шт. | `sum(paid_orders_cnt)` |
| Средний чек | ₽ | `sum(revenue) / sum(paid_orders_cnt)` |
| Доля отмен | % | `100 * sum(cancelled_orders_cnt) / sum(orders_cnt)` |
| Выручка по дням | ₽ | `sum(revenue)` по `order_date` |
| Города | шт., ₽ | заказы, оплаченные, выручка, средний чек по городу |

Фильтры:

- `Город` (несколько значений или All) меняет все шесть карточек;
- период Grafana применяется к `order_date` во всех карточках, по умолчанию 2026-12-01 .. 2026-12-04 UTC.

Скриншоты: `evidence/dashboard_all_cities.png` (все города) и `evidence/dashboard_filter_kazan.png` (фильтр Kazan, изменились все карточки).

## Проверки

Автоматические, dbt-тесты в задаче `dbt_build_mart`. При падении задача красная и `register_batch` не выполняется.

- `mart_key_unique`: нет повторов `(order_date, city)`;
- `not_null` на `order_date`, `city`, `orders_cnt`, `revenue`;
- `non_negative` на `revenue`;
- `mart_matches_ods`: суммы заказов, оплаченных, отменённых и выручки в витрине равны независимому расчёту по `ods.orders`.

Сверка BI с SQL (`sql/bi_reconciliation.sql`, вывод `evidence/08_bi_reconciliation.txt`), период с 01.12 по 03.12:

| Фильтр | Метрика | Дашборд | SQL по витрине | SQL по ods |
|---|---|---:|---:|---:|
| Kazan | выручка, ₽ | 388 060,27 | 388 060,27 | 388 060,27 |
| Kazan | оплаченные, шт. | 52 | 52 | 52 |
| Kazan | средний чек, ₽ | 7 462,70 | 7 462,70 | |
| все | выручка, ₽ | 2 051 346,08 | 2 051 346,08 | |
| все | средний чек, ₽ | 7 326,24 | 7 326,24 | |
| все | доля отмен, % | 2,3 | 2,3 | |

## Подтверждения

Прогон с пустой базы (`docker compose down -v`, затем `up`), после каждого шага `sql/mart_checks.sql`:

| Шаг | Файл | Строк витрины | Дублей ключа | Заказы | Выручка, ₽ | Сверка с ods |
|---|---|---:|---:|---:|---:|---|
| пакет 01.12 | `evidence/01_batch_2026-12-01.txt` | 7 | 0 | 200 | 703 752,40 | совпадает |
| пакет 02.12 | `evidence/02_batch_2026-12-02.txt` | 14 | 0 | 400 | 1 471 314,75 | совпадает |
| повтор 02.12 | `evidence/03_batch_2026-12-02_repeat.txt` | 14 | 0 | 400 | 1 471 314,75 | совпадает |
| пакет 03.12 | `evidence/04_batch_2026-12-03.txt` | 21 | 0 | 555 | 2 051 346,08 | совпадает |
| повтор 03.12 | `evidence/05_batch_2026-12-03_repeat.txt` | 21 | 0 | 555 | 2 051 346,08 | совпадает |

Логи `dbt_build_mart` в `evidence/logs/`: пакет 02.12 заменил 14 групп (7 за 01.12 из-за смены статусов и 7 за 02.12), его повтор те же 14, пакет 03.12 заменил 11 (7 за 03.12 и 4 группы за 01.12 с опоздавшими заказами).

## Дополнительно: инкрементальное обновление

Правила описаны в разделе «Обновление». Проверка `evidence/06_full_refresh_compare.txt`:

1. после пакета 03.12 инкрементальная витрина копируется в `mart_compare.incremental`;
2. витрина строится заново `dbt run --full-refresh`;
3. `sql/mart_full_refresh_compare.sql` сравнивает обе версии через `EXCEPT`.

Результат: 0 различающихся строк, 21 строка в каждой версии.

## Дополнительно: оптимизация

Первая версия инкремента определяла город для всех заказов `ods.orders`, а потом отбирала группы пакета. Её стоимость росла вместе со всей историей заказов, даже если пакет маленький. Новая версия сначала находит дни пакета по индексу на `last_batch_id`, берёт заказы только этих дней по индексу на `order_ts` и ищет город только для них. Индексы создаются post_hook в `dbt/models/ods/orders.sql` и `dbt/snapshots/customers_history.yml`.

На 555 заказах разницы не видно, поэтому `bench/optimization.sql` строит синтетические таблицы той же структуры: 1 000 000 заказов за 100 дней (63 MB), 20 000 клиентов по 3 версии. Пакет: 10 000 заказов за один день. Оба запроса выполняются на одном входе, `EXPLAIN (ANALYZE, BUFFERS)`, вывод в `evidence/07_optimization.txt`.

| | До | После |
|---|---:|---:|
| доступ к orders | Seq Scan, 1 000 000 строк | Bitmap Index Scan по `last_batch_id` + Index Scan по `order_ts`, 10 000 строк |
| поиск города (loops) | 1 000 000 | 10 000 |
| shared buffers (hit + read) | 5 008 069 | 68 076 |
| temp buffers (read + written) | 12 214 | 0 |
| Execution Time | 9 940 ms | 1 167 ms |
| групп в результате | 7 | 7 |

Результаты совпадают: `diff_rows = 0`.

```bash
docker compose exec -T postgres bash -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB -f -' < bench/optimization.sql
```

Скрипт создаёт схему `bench` и удаляет её в конце.
