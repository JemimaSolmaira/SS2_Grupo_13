"""Carga incremental (dlt) de indicadores del Banco Mundial para Guatemala.

Variante 2 - Grupo 13 (comercio_exterior).
Destino: esquema raw_api en el DW (Postgres).
Granularidad: indicador x anio (pais_iso3='GTM').
"""

from __future__ import annotations

import os


INDICADORES = {
    "NY.GDP.MKTP.KD.ZG": "pib_crecimiento_pct",
    "FP.CPI.TOTL.ZG": "inflacion_pct",
    "NE.EXP.GNFS.ZS": "exportaciones_pct_pib",
}


def _credenciales_postgres() -> str:
    # Dentro del contenedor Airflow: host dw-db, puerto interno 5432.
    user = os.environ["DW_USER"]
    password = os.environ["DW_PASSWORD"]
    database = os.environ["DW_DATABASE"]
    host = os.environ.get("DW_HOST", "dw-db")
    port = os.environ.get("DW_PORT_INTERNO", "5432")
    return f"postgresql://{user}:{password}@{host}:{port}/{database}"


def cargar_indicadores_banco_mundial() -> dict:
    """Extrae indicadores WB (GTM) y los carga en raw_api.indicadores_gt."""
    import dlt
    from dlt.sources.helpers import requests

    @dlt.resource(
        name="indicadores_gt",
        write_disposition="merge",
        primary_key=["indicador", "anio"],
    )
    def indicadores_gt():
        for indicador, nombre in INDICADORES.items():
            url = (
                "https://api.worldbank.org/v2/country/GTM/indicator/"
                f"{indicador}?format=json&per_page=200&date=2015:2025"
            )
            resp = requests.get(url, timeout=30)
            resp.raise_for_status()
            payload = resp.json()
            filas = payload[1] or []
            for row in filas:
                valor = row.get("value")
                if valor is None:
                    continue
                yield {
                    "indicador": indicador,
                    "indicador_nombre": nombre,
                    "pais_iso3": row.get("countryiso3code") or "GTM",
                    "anio": int(row["date"]),
                    "valor": float(valor),
                }

    pipeline = dlt.pipeline(
        pipeline_name="wb_gt_comercio_exterior",
        destination=dlt.destinations.postgres(_credenciales_postgres()),
        dataset_name="raw_api",
    )
    load_info = pipeline.run(indicadores_gt())
    return {
        "pipeline": pipeline.pipeline_name,
        "dataset": "raw_api",
        "tabla": "indicadores_gt",
        "indicadores": list(INDICADORES.keys()),
        "load_info": str(load_info),
    }
