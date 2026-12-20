from pathlib import Path

from databricks_storage import (
    guardar_jsonl,
    subir_archivo,
    CDC_VOLUME
)


archivo = "/opt/airflow/fase2/data/prueba_airflow.jsonl"

eventos = [
    {
        "origen": "airflow",
        "fase": 2,
        "estado": "ok"
    }
]

guardar_jsonl(eventos, archivo)

subir_archivo(
    archivo,
    f"{CDC_VOLUME}/prueba_airflow.jsonl"
)

Path(archivo).unlink()

print("Prueba de integracion exitosa")