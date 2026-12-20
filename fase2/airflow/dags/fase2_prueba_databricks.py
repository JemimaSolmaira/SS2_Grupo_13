from datetime import datetime, timedelta

from airflow.sdk import dag, task


@dag(
    dag_id="fase2_prueba_databricks",
    start_date=datetime(2026, 12, 20),
    schedule=None,
    catchup=False,
    default_args={
        "owner": "grupo13",
        "retries": 0
    }
)
def prueba_databricks():

    @task(execution_timeout=timedelta(minutes=5))
    def validar_conexion():
        from pathlib import Path

        import requests

        from databricks_storage import (
            guardar_jsonl,
            subir_archivo,
            obtener_conexion,
            CDC_VOLUME
        )

        # 1. Obtener credenciales de Airflow
        host, token = obtener_conexion()

        print(f"Host configurado: {host}")
        print(f"Longitud del token: {len(token)}")

        # 2. Validar autenticacion con Unity Catalog
        respuesta = requests.get(
            f"{host}/api/2.1/unity-catalog/catalogs",
            headers={
                "Authorization": f"Bearer {token}"
            },
            timeout=30
        )

        print(
            f"Estado consulta catalogos: "
            f"{respuesta.status_code}"
        )

        if not respuesta.ok:
            print(f"Error Databricks: {respuesta.text}")

        respuesta.raise_for_status()

        print("Autenticacion con Databricks exitosa")

        # 3. Preparar archivo de prueba
        archivo = "/opt/airflow/fase2/data/prueba_airflow.jsonl"

        eventos = [
            {
                "origen": "airflow",
                "fase": 2,
                "estado": "ok"
            }
        ]

        guardar_jsonl(eventos, archivo)

        # 4. Subir archivo a Unity Catalog
        try:
            subir_archivo(
                archivo,
                f"{CDC_VOLUME}/prueba_airflow.jsonl"
            )

            print("Prueba de integracion exitosa")

        except requests.exceptions.HTTPError as error:
            if error.response is not None:
                print(
                    f"Codigo HTTP: "
                    f"{error.response.status_code}"
                )
                print(
                    f"Respuesta Databricks: "
                    f"{error.response.text}"
                )

            raise

        finally:
            Path(archivo).unlink(missing_ok=True)

    validar_conexion()


prueba_databricks()