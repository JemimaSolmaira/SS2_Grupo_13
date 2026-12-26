"""Proyecto final (ruta A): exporta los marts de la Fase 1 al volumen de Unity Catalog.

Cada corrida:
1. Lee cada tabla de `marts` del data warehouse con COPY ... TO STDOUT (CSV con encabezado).
2. Sube los archivos a /Volumes/<catalogo>/bronze/marts_fase1/<corte>/ con la API de archivos de Databricks.
3. Sube `manifiesto.json` con filas, columnas y tipos de cada tabla, y la suma de control de la tabla de hechos,
   y por último `ultimo.json`, que apunta al corte. El notebook final/plataforma/01_marts_fase1.py lo carga en gold
   y compara contra el manifiesto.

Credenciales: conexión `dw_marts` (AIRFLOW_CONN_DW_MARTS) y DATABRICKS_HOST / DATABRICKS_TOKEN desde .env (no versionado).
"""
import io
import json
import os
from contextlib import closing
from datetime import datetime, timezone

import pendulum
import requests
from airflow.providers.postgres.hooks.postgres import PostgresHook
from airflow.sdk import dag, task

CATALOGO = os.getenv("UC_CATALOGO", "ss2_grupo13")
RUTA_VOLUMEN = f"/Volumes/{CATALOGO}/bronze/marts_fase1"
CONEXION_DW = os.getenv("MARTS_CONN_ID", "dw_marts")
TABLAS = [
    "dim_fecha", "dim_aduana", "dim_capitulo_sac", "dim_empresa", "dim_geografia",
    "dim_medio_transporte", "dim_pais", "dim_producto_sac",
    "fact_operacion_comercio", "fact_meta_exportacion", "fact_tipo_cambio",
]
# Sumas de control que el notebook compara (tabla -> columnas numéricas).
SUMAS_CONTROL = {
    "fact_operacion_comercio": ["valor_fob_usd"],
    "fact_meta_exportacion": ["meta_fob_usd"],
}


def _subir(ruta: str, contenido: bytes) -> None:
    host = os.environ["DATABRICKS_HOST"].rstrip("/")
    token = os.environ["DATABRICKS_TOKEN"]
    r = requests.put(
        f"{host}/api/2.0/fs/files{ruta}",
        params={"overwrite": "true"},
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/octet-stream"},
        data=contenido,
        timeout=300,
    )
    if r.status_code >= 300:
        raise RuntimeError(f"No se pudo subir {ruta}: {r.status_code} {r.text[:300]}")


@dag(
    dag_id="final_exportar_marts",
    schedule="0 */6 * * *",
    start_date=pendulum.datetime(2026, 12, 25, tz="America/Guatemala"),
    catchup=False,
    max_active_runs=1,
    default_args={"retries": 2},
    tags=["proyecto_final", "unity_catalog"],
)
def final_exportar_marts():

    @task
    def exportar() -> dict:
        corte = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        manifiesto = {"corte": corte, "origen": CONEXION_DW, "tablas": {}}
        hook = PostgresHook(postgres_conn_id=CONEXION_DW)
        with closing(hook.get_conn()) as conn, conn.cursor() as cur:
            # Una sola transacción de solo lectura: todas las tablas salen del mismo instante.
            cur.execute("BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY")
            for tabla in TABLAS:
                cur.execute(
                    """SELECT column_name, data_type, numeric_precision, numeric_scale
                       FROM information_schema.columns
                       WHERE table_schema = 'marts' AND table_name = %s ORDER BY ordinal_position""",
                    (tabla,),
                )
                columnas = [{"nombre": c, "tipo": t, "precision": p, "escala": e} for c, t, p, e in cur.fetchall()]
                if not columnas:
                    raise RuntimeError(f"No existe marts.{tabla}")
                cur.execute(f"SELECT count(*) FROM marts.{tabla}")
                filas = cur.fetchone()[0]
                sumas = {}
                for col in SUMAS_CONTROL.get(tabla, []):
                    cur.execute(f"SELECT coalesce(sum({col}), 0)::text FROM marts.{tabla}")
                    sumas[col] = cur.fetchone()[0]
                buf = io.StringIO()
                cur.copy_expert(f"COPY (SELECT * FROM marts.{tabla}) TO STDOUT WITH (FORMAT csv, HEADER true)", buf)
                _subir(f"{RUTA_VOLUMEN}/{corte}/{tabla}.csv", buf.getvalue().encode("utf-8"))
                manifiesto["tablas"][tabla] = {"filas": filas, "columnas": columnas, "sumas": sumas}
            cur.execute("COMMIT")
        _subir(f"{RUTA_VOLUMEN}/{corte}/manifiesto.json", json.dumps(manifiesto, indent=2).encode())
        _subir(f"{RUTA_VOLUMEN}/ultimo.json", json.dumps({"corte": corte}).encode())
        return {"corte": corte, "tablas": {t: v["filas"] for t, v in manifiesto["tablas"].items()}}

    exportar()


final_exportar_marts()
