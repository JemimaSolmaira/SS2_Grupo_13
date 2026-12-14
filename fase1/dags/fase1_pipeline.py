
"""
Proyecto Fase 1 - Grupo 13
DAG de extraccion incremental del dominio comercio_exterior.
"""

from datetime import timedelta
from pathlib import Path

import logging
import pendulum

from airflow.sdk import dag, task, get_current_context
from airflow.providers.postgres.hooks.postgres import PostgresHook

from ingesta import ingerir, TABLAS


LOG = logging.getLogger(__name__)

SQL_DIR = Path("/opt/airflow/sql")


DEFAULT_ARGS = {
    "owner": "grupo13",
    "depends_on_past": False,
    "retries": 2,
    "retry_delay": timedelta(minutes=1),
    "execution_timeout": timedelta(minutes=20),
}


@dag(
    dag_id="fase1_pipeline_comercio_exterior",
    description="Pipeline incremental comercio_exterior - Grupo 13",
    start_date=pendulum.datetime(
        2026, 12, 1, tz="America/Guatemala"
    ),
    schedule="*/15 * * * *",
    catchup=False,
    max_active_runs=1,
    default_args=DEFAULT_ARGS,
    tags=["fase1", "comercio_exterior", "grupo13", "etl"],
)
def fase1_pipeline():

    @task
    def inicializar_esquemas():

        hook = PostgresHook(
            postgres_conn_id="dw_postgres"
        )

        archivos = [
            "01_control.sql",
            "02_raw.sql",
        ]

        for archivo in archivos:

            ruta = SQL_DIR / archivo

            if not ruta.is_file():
                raise FileNotFoundError(
                    f"No existe el archivo: {ruta}"
                )

            contenido = ruta.read_text(
                encoding="utf-8"
            )

            hook.run(
                contenido,
                autocommit=True
            )

            LOG.info(
                "Script ejecutado: %s",
                archivo
            )

    @task
    def extraccion_incremental():

        contexto = get_current_context()

        lote = contexto["run_id"]

        LOG.info(
            "Iniciando extraccion del lote: %s",
            lote
        )

        ingerir(lote)

        LOG.info(
            "Extraccion finalizada: %s",
            lote
        )

        return lote

    @task
    def verificar_ingesta(lote: str):

        hook = PostgresHook(
            postgres_conn_id="dw_postgres"
        )

        registros = hook.get_records(
            """
            SELECT
                tabla,
                filas_extraidas,
                filas_cargadas,
                filas_rechazadas,
                estado
            FROM control.bitacora_cargas
            WHERE lote = %s
            ORDER BY tabla
            """,
            parameters=(lote,)
        )

        tablas_esperadas = {
            f"oltp.{tabla}" for tabla in TABLAS
        }

        tablas_recibidas = {
            registro[0] for registro in registros
        }

        if tablas_recibidas != tablas_esperadas:
            raise ValueError(
                "No se procesaron todas las tablas"
            )

        total_extraidas = 0
        total_cargadas = 0
        total_rechazadas = 0

        for registro in registros:

            tabla, extraidas, cargadas, rechazadas, estado = registro

            if estado != "EXITOSO":
                raise ValueError(
                    f"Carga fallida en {tabla}"
                )

            if extraidas != cargadas + rechazadas:
                raise ValueError(
                    f"Conteos inconsistentes en {tabla}"
                )

            total_extraidas += extraidas
            total_cargadas += cargadas
            total_rechazadas += rechazadas

            LOG.info(
                "%s | Extraidas: %s | Cargadas: %s | Rechazadas: %s",
                tabla,
                extraidas,
                cargadas,
                rechazadas
            )

        resumen = {
            "lote": lote,
            "tablas_procesadas": len(registros),
            "filas_extraidas": total_extraidas,
            "filas_cargadas": total_cargadas,
            "filas_rechazadas": total_rechazadas,
            "estado": "EXITOSO"
        }

        LOG.info("Resumen de ingesta: %s", resumen)

        return resumen

    # Dependencias entre tareas

    inicio = inicializar_esquemas()

    lote = extraccion_incremental()

    verificacion = verificar_ingesta(lote)

    inicio >> lote >> verificacion


dag_comercio_exterior = fase1_pipeline()
