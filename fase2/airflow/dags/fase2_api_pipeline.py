from datetime import datetime, timedelta

from airflow.sdk import dag, task, get_current_context


@dag(
    dag_id="fase2_api_pipeline",
    start_date=datetime(2026, 12, 20),
    schedule="@daily",
    catchup=False,
    max_active_runs=1,
    default_args={
        "owner": "grupo13",
        "retries": 2,
        "retry_delay": timedelta(minutes=1),
    },
    tags=["fase2", "dlt", "banco-mundial"],
)
def fase2_api_pipeline():

    @task(execution_timeout=timedelta(minutes=10))
    def ingesta_banco_mundial():

        from dlt_banco_mundial_fase2 import (
            cargar_banco_mundial
        )

        contexto = get_current_context()

        return cargar_banco_mundial(
            contexto["run_id"]
        )

    ingesta_banco_mundial()


fase2_api_pipeline()