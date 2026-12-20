
import hashlib
from datetime import datetime, timezone
from pathlib import Path

from databricks_storage import (
    guardar_jsonl,
    subir_archivo
)


BITACORA_VOLUME = (
    "/Volumes/ss2_grupo13/bronze/bitacora_raw"
)

DIRECTORIO_LOCAL = Path(
    "/opt/airflow/fase2/data"
)


def registrar_bitacora(
    resultado,
    dag_run_id,
    job_id,
    job_run_id=None,
    estado_job="desconocido",
    duracion_job=None,
    mensaje_error=None,
    latencia=None,
    fin_job_ms=None
):

    resultado = resultado or {}

    batch_id = resultado.get("batch_id")

    operaciones = resultado.get("operaciones", {})

    archivos = resultado.get("archivos", [])

    timestamps_origen = resultado.get(
        "timestamps_origen",
        {}
    )

    estado_ingesta = resultado.get(
        "estado",
        "fallido"
    )

    fecha = datetime.now(timezone.utc).isoformat()

    registros = []

    # Registrar incluso ejecuciones sin eventos

    if not operaciones:
        operaciones = {"sin_topic": {}}

    for topic, conteo in operaciones.items():

        archivo = next(
            (
                ruta for ruta in archivos
                if Path(ruta).name.startswith(f"{topic}_")
            ),
            None
        )

        # Calcular latencia maxima por topic

        timestamp_origen = timestamps_origen.get(topic)

        latencia_topic = None

        if (
            estado_job == "exitoso"
            and timestamp_origen
            and fin_job_ms
            and fin_job_ms >= timestamp_origen
        ):

            latencia_topic = round(
                (fin_job_ms - timestamp_origen) / 1000,
                2
            )

        registro = {
            "batch_id": batch_id,
            "dag_run_id": dag_run_id,
            "fecha_procesamiento": fecha,
            "topic": topic,
            "eventos_total": sum(
                conteo.get(op, 0)
                for op in ("r", "c", "u", "d")
            ),
            "inserts": conteo.get("c", 0),
            "updates": conteo.get("u", 0),
            "deletes": conteo.get("d", 0),
            "snapshots": conteo.get("r", 0),
            "tombstones": conteo.get("tombstone", 0),
            "archivo": archivo,
            "job_id": job_id,
            "job_run_id": job_run_id,
            "estado_ingesta": estado_ingesta,
            "estado_job": estado_job,
            "duracion_ingesta_segundos": resultado.get(
                "duracion_segundos"
            ),
            "duracion_job_segundos": duracion_job,
            "latencia_segundos": latencia_topic,
            "mensaje_error": mensaje_error
        }

        registros.append(registro)

        print(
            f"Topic: {topic} | "
            f"Latencia: {latencia_topic} segundos"
        )

    identificador = hashlib.sha256(
        dag_run_id.encode("utf-8")
    ).hexdigest()[:20]

    nombre = f"bitacora_{identificador}.jsonl"

    archivo_local = DIRECTORIO_LOCAL / nombre

    destino = f"{BITACORA_VOLUME}/{nombre}"

    guardar_jsonl(
        registros,
        archivo_local
    )

    subir_archivo(
        archivo_local,
        destino
    )

    archivo_local.unlink(missing_ok=True)

    print("Bitacora registrada correctamente")
    print(f"Registros generados: {len(registros)}")
    print(f"Archivo: {destino}")

    return {
        "registros": len(registros),
        "archivo": destino
    }
