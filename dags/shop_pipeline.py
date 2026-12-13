from pathlib import Path

import pendulum
from airflow.providers.postgres.hooks.postgres import PostgresHook
from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import Param, dag, get_current_context, task

AIRFLOW_HOME = Path("/opt/airflow")
DBT_DIR = AIRFLOW_HOME / "dbt"
RAW_COLUMNS = {
    "customers": ["customer_id", "full_name", "city", "updated_at"],
    "orders": ["order_id", "customer_id", "order_ts", "amount", "status", "updated_at"],
}
DBT_VARS = "--vars '{\"batch_id\": \"{{ params.batch_date }}\"}'"


def dbt(command):
    return f"cd {DBT_DIR} && dbt {command} {DBT_VARS} --target-path /tmp/dbt_target --log-path /tmp/dbt_logs"


@dag(
    dag_id="shop_pipeline",
    schedule=None,
    start_date=pendulum.datetime(2026, 12, 1, tz="UTC"),
    catchup=False,
    max_active_runs=1,
    default_args={"retries": 2, "retry_delay": pendulum.duration(seconds=30)},
    params={
        "batch_date": Param("2026-12-01", type="string", pattern=r"^\d{4}-\d{2}-\d{2}$"),
        "source_dir": Param("sample_data", type="string", enum=["sample_data", "sample_data/bad"]),
    },
    tags=["hw2"],
)
def shop_pipeline():
    @task
    def find_batch():
        params = get_current_context()["params"]
        folder = AIRFLOW_HOME / params["source_dir"] / f"batch_{params['batch_date']}"
        files = {name: folder / f"{name}.csv" for name in RAW_COLUMNS}
        missing = [str(path) for path in files.values() if not path.exists()]
        if missing:
            raise FileNotFoundError(f"batch files not found: {missing}")
        return {name: str(path) for name, path in files.items()}

    @task
    def create_raw_tables():
        PostgresHook(postgres_conn_id="dwh").run((AIRFLOW_HOME / "sql" / "raw_ddl.sql").read_text())

    @task
    def load_raw(table, files):
        batch_date = get_current_context()["params"]["batch_date"]
        path = files[table]
        columns = ", ".join(RAW_COLUMNS[table])
        conn = PostgresHook(postgres_conn_id="dwh").get_conn()
        with conn, conn.cursor() as cur:
            cur.execute(f"DELETE FROM raw.{table} WHERE batch_id = %s", (batch_date,))
            deleted = cur.rowcount
            cur.execute(f"CREATE TEMP TABLE incoming ({', '.join(c + ' text' for c in RAW_COLUMNS[table])}) ON COMMIT DROP")
            with open(path) as f, cur.copy(f"COPY incoming ({columns}) FROM STDIN WITH (FORMAT csv, HEADER true)") as copy:
                copy.write(f.read())
            cur.execute(
                f"INSERT INTO raw.{table} ({columns}, batch_id, source_file) "
                f"SELECT {columns}, %s, %s FROM incoming",
                (batch_date, Path(path).relative_to(AIRFLOW_HOME).as_posix()),
            )
            inserted = cur.rowcount
        conn.close()
        print(f"raw.{table}: batch {batch_date}, replaced {deleted} rows, inserted {inserted} rows")
        return inserted

    stg = BashOperator(task_id="dbt_build_stg", retries=0, bash_command=dbt("build --select path:models/stg"))
    snapshot = BashOperator(task_id="dbt_snapshot_customers", retries=0, bash_command=dbt("snapshot"))
    ods = BashOperator(task_id="dbt_build_ods", retries=0, bash_command=dbt("build --select path:models/ods --indirect-selection cautious"))
    mart = BashOperator(task_id="dbt_build_mart", retries=0, bash_command=dbt("build --select path:models/mart"))

    @task
    def register_batch(raw_customers_rows, raw_orders_rows):
        context = get_current_context()
        params = context["params"]
        hook = PostgresHook(postgres_conn_id="dwh")
        ods_orders = hook.get_first("SELECT count(*) FROM ods.orders")[0]
        ods_customers = hook.get_first("SELECT count(*) FROM ods.customers")[0]
        hook.run(
            """
            INSERT INTO meta.batch_log
                (batch_id, source_dir, raw_customers_rows, raw_orders_rows,
                 ods_orders_rows, ods_customers_rows, run_id, finished_at)
            VALUES (%s, %s, %s, %s, %s, %s, %s, now())
            ON CONFLICT (batch_id) DO UPDATE SET
                source_dir = EXCLUDED.source_dir,
                raw_customers_rows = EXCLUDED.raw_customers_rows,
                raw_orders_rows = EXCLUDED.raw_orders_rows,
                ods_orders_rows = EXCLUDED.ods_orders_rows,
                ods_customers_rows = EXCLUDED.ods_customers_rows,
                run_id = EXCLUDED.run_id,
                finished_at = EXCLUDED.finished_at
            """,
            parameters=(
                params["batch_date"], params["source_dir"], raw_customers_rows, raw_orders_rows,
                ods_orders, ods_customers, context["run_id"],
            ),
        )
        print(f"batch {params['batch_date']}: ods.orders={ods_orders}, ods.customers={ods_customers}")

    files = find_batch()
    ddl = create_raw_tables()
    customers = load_raw.override(task_id="load_raw_customers")("customers", files)
    orders = load_raw.override(task_id="load_raw_orders")("orders", files)
    [files, ddl] >> customers
    [files, ddl] >> orders
    [customers, orders] >> stg >> snapshot >> ods >> mart >> register_batch(customers, orders)


shop_pipeline()
