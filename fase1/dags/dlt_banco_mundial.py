
"""Carga incremental de indicadores del Banco Mundial."""

from __future__ import annotations

import os
from datetime import datetime, timezone
from urllib.parse import quote


INDICADORES = {
    "NY.GDP.MKTP.KD.ZG": "pib_crecimiento_pct",
    "FP.CPI.TOTL.ZG": "inflacion_pct",
    "NE.EXP.GNFS.ZS": "exportaciones_pct_pib",
}

ANIO_INICIAL = 2015
VENTANA_REVISION = 2


def _credenciales_postgres() -> str:

    user = quote(os.environ["DW_USER"], safe="")
    password = quote(os.environ["DW_PASSWORD"], safe="")
    database = quote(os.environ["DW_DATABASE"], safe="")

    host = os.environ.get("DW_HOST", "dw-db")
    port = os.environ.get("DW_PORT_INTERNO", "5432")

    return (
        f"postgresql://{user}:{password}"
        f"@{host}:{port}/{database}"
    )


def cargar_indicadores_banco_mundial() -> dict:

    import dlt
    from dlt.sources.helpers import requests

    conteos = {
        "extraidas": 0,
        "cargadas": 0,
        "rechazadas": 0,
    }

    @dlt.resource(
        name="indicadores_gt",
        write_disposition="merge",
        primary_key=["indicador", "anio"],
    )
    def indicadores_gt():

        estado = dlt.current.resource_state()

        marcas = estado.setdefault(
            "ultimo_anio_por_indicador", {}
        )

        anio_actual = datetime.now(timezone.utc).year

        for indicador, nombre in INDICADORES.items():

            ultimo_anio = marcas.get(
                indicador,
                ANIO_INICIAL
            )

            desde = max(
                ANIO_INICIAL,
                ultimo_anio - VENTANA_REVISION + 1
            )

            url = (
                "https://api.worldbank.org/v2/"
                f"country/GTM/indicator/{indicador}"
            )

            pagina = 1
            total_paginas = 1
            maximo_anio = ultimo_anio

            while pagina <= total_paginas:

                resp = requests.get(
                    url,
                    params={
                        "format": "json",
                        "per_page": 200,
                        "date": f"{desde}:{anio_actual}",
                        "page": pagina,
                    },
                    timeout=30,
                )

                resp.raise_for_status()

                payload = resp.json()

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

                filas = payload[1] or []

                for row in filas:

                    conteos["extraidas"] += 1

                    valor = row.get("value")

                    if valor is None:
                        conteos["rechazadas"] += 1
                        continue

                    anio = int(row["date"])

                    yield {
                        "indicador": indicador,
                        "indicador_nombre": nombre,
                        "pais_iso3": (
                            row.get("countryiso3code")
                            or "GTM"
                        ),
                        "anio": anio,
                        "valor": float(valor),
                    }

                    conteos["cargadas"] += 1

                    maximo_anio = max(
                        maximo_anio,
                        anio
                    )

                pagina += 1

            marcas[indicador] = maximo_anio

    pipeline = dlt.pipeline(
        pipeline_name="wb_gt_comercio_exterior",
        destination=dlt.destinations.postgres(
            _credenciales_postgres()
        ),
        dataset_name="raw_api",
    )

    load_info = pipeline.run(indicadores_gt())
    load_info.raise_on_failed_jobs()

    return {
        "pipeline": pipeline.pipeline_name,
        "dataset": "raw_api",
        "tabla": "indicadores_gt",
        "indicadores": list(INDICADORES.keys()),
        "filas_extraidas": conteos["extraidas"],
        "filas_cargadas": conteos["cargadas"],
        "filas_rechazadas": conteos["rechazadas"],
        "load_info": str(load_info),
    }
