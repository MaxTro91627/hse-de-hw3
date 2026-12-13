FROM apache/airflow:3.3.1-python3.13

COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

RUN python -m venv /home/airflow/dbt-venv \
    && /home/airflow/dbt-venv/bin/pip install --no-cache-dir "dbt-core==1.12.8" "dbt-postgres==1.11.0"

ENV PATH="${PATH}:/home/airflow/dbt-venv/bin"
