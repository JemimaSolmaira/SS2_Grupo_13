
"""
Proyecto Fase 1 - Grupo 13
DAG de extraccion incremental del dominio comercio_exterior.
"""

from datetime import timedelta
from pathlib import Path
import csv

import logging
import pendulum

from airflow.sdk import dag, task, get_current_context
from airflow.providers.postgres.hooks.postgres import PostgresHook
from psycopg2.extras import execute_values

from ingesta import ingerir, TABLAS
from dlt_banco_mundial import cargar_indicadores_banco_mundial


LOG = logging.getLogger(__name__)

SQL_DIR = Path("/opt/airflow/sql")
TRANSFORM_SQL_DIR = Path("/opt/airflow/transformacion")
CALIDAD_SQL_DIR = Path("/opt/airflow/calidad")
DATOS_DIR = Path("/opt/airflow/datos")

TRANSFORM_SCRIPTS = [
    "01_staging.sql",
    "02_marts_ddl.sql",
    "03_dimensiones.sql",
    "04_scd2.sql",
    "05_hechos.sql",
    "06_metas.sql",
]

CALIDAD_SCRIPTS = [
    "01_dimensiones.sql",
    "02_integridad.sql",
    "03_categorias.sql",
    "04_negocio.sql",
    "05_scd2.sql",
]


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
            AND tabla = ANY(%s)
            ORDER BY tabla
            """,
            parameters=(
                lote,
                [f"oltp.{tabla}" for tabla in TABLAS]
            )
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

    @task
    def cargar_metas():

        ruta = DATOS_DIR / "metas.csv"
        hook = PostgresHook(postgres_conn_id="dw_postgres")

        hook.run(
            """
            CREATE TABLE IF NOT EXISTS raw.metas (
              mes          date           NOT NULL,
              capitulo     varchar(60)    NOT NULL,
              meta_fob_usd numeric(16,2)  NOT NULL,
              _lote_id     text           NOT NULL DEFAULT 'manual',
              _fecha_extraccion timestamptz NOT NULL DEFAULT clock_timestamp()
            )
            """,
            autocommit=True,
        )

        if not ruta.is_file():
            LOG.warning("No existe %s; se omite carga de metas", ruta)
            return {"estado": "OMITIDO", "motivo": "archivo no encontrado", "filas": 0}

        with ruta.open("r", encoding="utf-8", newline="") as fh:
            lector = csv.DictReader(fh)
            filas = []
            for fila in lector:
                mes = (fila.get("mes") or "").strip()
                capitulo = (fila.get("capitulo") or "").strip()
                meta = (fila.get("meta_fob_usd") or "").strip()
                if not mes or not capitulo or not meta:
                    continue
                filas.append((mes, capitulo, meta, "metas_csv"))

        with hook.get_conn() as conn:
            with conn.cursor() as cur:
                cur.execute("TRUNCATE TABLE raw.metas")
                if filas:
                    execute_values(
                        cur,
                        """
                        INSERT INTO raw.metas (mes, capitulo, meta_fob_usd, _lote_id)
                        VALUES %s
                        """,
                        filas,
                        page_size=1000,
                    )
            conn.commit()

        LOG.info("Metas cargadas: %s filas", len(filas))
        return {"estado": "EXITOSO", "filas": len(filas)}

    @task
    def cargar_api_banco_mundial():
        """Variante 2 (dlt): indicadores Banco Mundial -> raw_api en el DW."""
        contexto = get_current_context()
        lote = contexto["run_id"]
        hook = PostgresHook(postgres_conn_id="dw_postgres")
        nombre = "raw_api.indicadores_gt"

        hook.run(
            """
            INSERT INTO control.bitacora_cargas(lote, tabla, estado)
            VALUES (%s, %s, 'EN_PROCESO')
            ON CONFLICT (lote, tabla) DO UPDATE
              SET estado='EN_PROCESO', inicio=clock_timestamp(), fin=NULL, mensaje_error=NULL
            """,
            parameters=(lote, nombre),
            autocommit=True,
        )

        try:
            resultado = cargar_indicadores_banco_mundial()
        except Exception as exc:
            LOG.exception(
                "Error en la carga del Banco Mundial"
            )

            hook.run(
                """
                UPDATE control.bitacora_cargas
                SET estado = 'FALLIDO',
                    fin = clock_timestamp(),
                    filas_extraidas = 0,
                    filas_cargadas = 0,
                    filas_rechazadas = 0,
                    mensaje_error = %s
                WHERE lote = %s
                  AND tabla = %s
                """,
                parameters=(
                    str(exc)[:500],
                    lote,
                    nombre
                ),
                autocommit=True,
            )

            raise


        hook.run(
            """
            UPDATE control.bitacora_cargas
            SET estado = 'EXITOSO',
                fin = clock_timestamp(),
                mensaje_error = NULL,
                filas_extraidas = %s,
                filas_cargadas = %s,
                filas_rechazadas = %s
            WHERE lote = %s
              AND tabla = %s
            """,
            parameters=(
                resultado["filas_extraidas"],
                resultado["filas_cargadas"],
                resultado["filas_rechazadas"],
                lote,
                nombre
            ),
            autocommit=True,
        )
        LOG.info("Carga dlt Banco Mundial: %s", resultado)
        return {"estado": "EXITOSO", "detalle": str(resultado)}

    @task
    def ejecutar_transformacion():

        hook = PostgresHook(
            postgres_conn_id="dw_postgres"
        )

        for archivo in TRANSFORM_SCRIPTS:
            ruta = TRANSFORM_SQL_DIR / archivo
            if not ruta.is_file():
                raise FileNotFoundError(
                    f"No existe el archivo de transformacion: {ruta}"
                )

            contenido = ruta.read_text(encoding="utf-8")
            hook.run(contenido, autocommit=False)
            LOG.info("Transformacion ejecutada: %s", archivo)

        return {
            "scripts_ejecutados": TRANSFORM_SCRIPTS,
            "estado": "EXITOSO",
        }

    @task
    def ejecutar_calidad():

        hook = PostgresHook(
            postgres_conn_id="dw_postgres"
        )

        resumen = []

        for archivo in CALIDAD_SCRIPTS:
            ruta = CALIDAD_SQL_DIR / archivo
            if not ruta.is_file():
                raise FileNotFoundError(
                    f"No existe el archivo de calidad: {ruta}"
                )

            contenido = ruta.read_text(encoding="utf-8")
            registros = hook.get_records(contenido)

            violaciones_archivo = 0
            for registro in registros:
                prueba = registro[0]
                violaciones = int(registro[1] or 0)
                violaciones_archivo += violaciones
                LOG.info("%s | %s = %s", archivo, prueba, violaciones)
                if violaciones > 0:
                    raise ValueError(
                        f"Prueba de calidad fallida en {archivo}: {prueba} ({violaciones})"
                    )

            resumen.append({
                "archivo": archivo,
                "violaciones": violaciones_archivo,
            })

        return {
            "scripts_ejecutados": CALIDAD_SCRIPTS,
            "resultado": resumen,
            "estado": "EXITOSO",
        }

    # Dependencias entre tareas

    inicio = inicializar_esquemas()

    lote = extraccion_incremental()

    verificacion = verificar_ingesta(lote)

    metas = cargar_metas()

    api = cargar_api_banco_mundial()

    transformacion = ejecutar_transformacion()

    calidad = ejecutar_calidad()

    inicio >> lote >> verificacion >> metas >> api >> transformacion >> calidad


dag_comercio_exterior = fase1_pipeline()
