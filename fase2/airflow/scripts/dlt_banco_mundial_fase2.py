import hashlib
import gzip
import json

from datetime import datetime, timezone
from pathlib import Path

import dlt
from dlt.sources.helpers import requests

from databricks_storage import guardar_jsonl, subir_archivo


API_VOLUME = "/Volumes/ss2_grupo13/bronze/api_raw"

DATA_DIR = Path("/opt/airflow/fase2/data")

DLT_DIR = DATA_DIR / "dlt_state"
STAGING_DIR = DLT_DIR / "staging"
PIPELINES_DIR = DLT_DIR / "pipelines"
CONFIRMADOS_DIR = DLT_DIR / "confirmados"

INDICADORES = {
    "NY.GDP.MKTP.KD.ZG": "pib_crecimiento_pct",
    "FP.CPI.TOTL.ZG": "inflacion_pct",
    "NE.EXP.GNFS.ZS": "exportaciones_pct_pib",
}

ANIO_INICIAL = 2015
VENTANA_REVISION = 2


@dlt.resource(
    name="indicadores_gt",
    write_disposition="append",
    primary_key=["indicador", "anio"]
)
def indicadores_gt():

    estado = dlt.current.resource_state()

    marcas = estado.setdefault(
        "ultimo_anio_por_indicador",
        {}
    )

    anio_actual = datetime.now(timezone.utc).year

    for indicador, nombre in INDICADORES.items():

        ultimo_anio = marcas.get(indicador)

        desde = (
            ANIO_INICIAL
            if ultimo_anio is None
            else max(
                ANIO_INICIAL,
                ultimo_anio - VENTANA_REVISION + 1
            )
        )

        print(
            f"Consultando indicador {indicador}: "
            f"desde {desde} hasta {anio_actual}"
        )

        url = (
            "https://api.worldbank.org/v2/"
            f"country/GTM/indicator/{indicador}"
        )

        pagina = 1
        total_paginas = 1
        maximo_anio = ultimo_anio or ANIO_INICIAL

        while pagina <= total_paginas:

            respuesta = requests.get(
                url,
                params={
                    "format": "json",
                    "per_page": 200,
                    "date": f"{desde}:{anio_actual}",
                    "page": pagina,
                },
                timeout=30,
            )

            respuesta.raise_for_status()

            payload = respuesta.json()

            if (
                not isinstance(payload, list)
                or len(payload) < 2
                or not isinstance(payload[0], dict)
            ):
                raise ValueError(
                    f"Respuesta invalida: {indicador}"
                )

            total_paginas = int(
                payload[0].get("pages", 1) or 1
            )

            for row in payload[1] or []:

                valor = row.get("value")

                if valor is None:
                    continue

                anio = int(row["date"])

                yield {
                    "indicador": indicador,
                    "indicador_nombre": nombre,
                    "pais_iso3": (
                        row.get("countryiso3code") or "GTM"
                    ),
                    "anio": anio,
                    "valor": float(valor),
                    "fuente": "Banco Mundial",
                }

                maximo_anio = max(
                    maximo_anio,
                    anio
                )

            pagina += 1

        marcas[indicador] = maximo_anio

        print(
            f"Marca incremental de {indicador}: "
            f"{maximo_anio}"
        )


def subir_archivos_pendientes():

    directorio = (
        STAGING_DIR
        / "raw_api"
        / "indicadores_gt"
    )

    total = 0
    archivos = []

    if not directorio.exists():
        return total, archivos

    for origen in sorted(
        directorio.glob("*.jsonl*")
    ):

        batch_id = hashlib.sha256(
            origen.name.encode("utf-8")
        ).hexdigest()[:20]

        confirmacion = (
            CONFIRMADOS_DIR / f"{batch_id}.ok"
        )

        if confirmacion.exists():
            continue

        abrir = (
            gzip.open
            if origen.suffix == ".gz"
            else open
        )

        registros = []

        fecha_ingesta = datetime.fromtimestamp(
            origen.stat().st_mtime,
            timezone.utc
        ).isoformat()

        with abrir(
            origen,
            "rt",
            encoding="utf-8"
        ) as archivo:

            for linea in archivo:

                if not linea.strip():
                    continue

                registro = json.loads(linea)

                registro["_batch_id"] = batch_id
                registro["_ingested_at"] = fecha_ingesta

                registros.append(registro)

        nombre = f"banco_mundial_{batch_id}.jsonl"

        archivo_local = DATA_DIR / nombre

        destino = f"{API_VOLUME}/{nombre}"

        guardar_jsonl(
            registros,
            archivo_local
        )

        subir_archivo(
            archivo_local,
            destino
        )

        confirmacion.touch()

        archivo_local.unlink(missing_ok=True)

        total += len(registros)

        archivos.append(destino)

        print(
            f"Archivo confirmado: {destino}"
        )

    return total, archivos


def cargar_banco_mundial(run_id: str) -> dict:

    inicio = datetime.now(timezone.utc)

    for directorio in (
        DATA_DIR,
        STAGING_DIR,
        PIPELINES_DIR,
        CONFIRMADOS_DIR
    ):

        directorio.mkdir(
            parents=True,
            exist_ok=True
        )

    print("Iniciando pipeline incremental dlt")
    print(f"Airflow Run ID: {run_id}")

    pipeline = dlt.pipeline(
        pipeline_name="wb_gt_fase2",
        pipelines_dir=str(PIPELINES_DIR),
        destination=dlt.destinations.filesystem(
            bucket_url=STAGING_DIR.as_uri(),
            layout="{table_name}/{load_id}.{file_id}.{ext}"
        ),
        dataset_name="raw_api"
    )

    load_info = pipeline.run(
        indicadores_gt(),
        loader_file_format="jsonl"
    )

    load_info.raise_on_failed_jobs()

    print(load_info)

    total, archivos = subir_archivos_pendientes()

    resultado = {
        "pipeline": pipeline.pipeline_name,
        "fuente": "Banco Mundial",
        "registros": total,
        "indicadores": list(INDICADORES.keys()),
        "archivos": archivos,
        "duracion_segundos": round(
            (
                datetime.now(timezone.utc) - inicio
            ).total_seconds(),
            2
        ),
        "estado": "exitoso"
    }

    print(json.dumps(
        resultado,
        indent=2,
        ensure_ascii=False
    ))

    return resultado