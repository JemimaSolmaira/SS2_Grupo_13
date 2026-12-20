from datetime import datetime

from airflow.sdk import dag, task


@dag(
    dag_id="fase2_verificar_job",
    start_date=datetime(2026, 12, 20),
    schedule=None,
    catchup=False,
    default_args={
        "owner": "grupo13",
        "retries": 0
    }
)
def verificar_job():

    @task
    def consultar_job():

        import json
        import requests

        from airflow.sdk.bases.hook import BaseHook

        conexion = BaseHook.get_connection(
            "databricks_default"
        )

        host = conexion.host.rstrip("/")
        token = conexion.password

        headers = {
            "Authorization": f"Bearer {token}"
        }

        respuesta = requests.get(
            f"{host}/api/2.2/jobs/get",
            headers=headers,
            params={
                "job_id": 747651829197122
            },
            timeout=30
        )

        print(f"Estado HTTP: {respuesta.status_code}")

        respuesta.raise_for_status()

        job = respuesta.json()

        print(f"Job ID: {job.get('job_id')}")

        print(
            json.dumps(
                job.get("settings", {}),
                indent=2
            )
        )

    consultar_job()


verificar_job()
