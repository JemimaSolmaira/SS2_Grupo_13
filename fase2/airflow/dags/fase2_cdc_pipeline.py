import os
from datetime import datetime, timedelta

from airflow.sdk import (
    dag,
    task,
    get_current_context
)

from airflow.providers.databricks.operators.databricks import (
    DatabricksRunNowOperator
)

from airflow.providers.databricks.hooks.databricks import (
    DatabricksHook
)


DATABRICKS_JOB_ID = 747651829197122

DATABRICKS_BITACORA_JOB_ID = 979614504732599

DATABRICKS_CONNECTION_ID = "databricks_default"

# Proyecto final: el Lakeflow Job del bundle (final/nube) corre con su propio schedule en Databricks.
# Con SS2_DISPARAR_JOB=false, este DAG solo deposita los lotes en el volumen y registra la bitácora;
# no dispara el Job de la Fase 2. Por defecto (true) conserva el comportamiento de la Fase 2.
DISPARAR_JOB = os.getenv("SS2_DISPARAR_JOB", "true").strip().lower() != "false"


@dag(
    dag_id="fase2_cdc_pipeline",
    start_date=datetime(2026, 12, 20),
    schedule="*/5 * * * *",
    catchup=False,
    max_active_runs=1,
    default_args={
        "owner": "grupo13",
        "retries": 2,
        "retry_delay": timedelta(minutes=1)
    },
    tags=[
        "fase2",
        "cdc",
        "kafka",
        "databricks"
    ]
)
def fase2_cdc_pipeline():

    # 1. Consumir eventos de Kafka

    @task(
        execution_timeout=timedelta(minutes=10)
    )
    def ingesta_kafka():

        from consumidor_kafka import consumir_lote

        return consumir_lote(
            max_eventos=20000,
            timeout=60
        )

    # 2. Ejecutar Job de procesamiento CDC

    if not DISPARAR_JOB:
        from airflow.providers.standard.operators.empty import EmptyOperator
        ejecutar_databricks = EmptyOperator(task_id="ejecutar_databricks")
    else:
      ejecutar_databricks = DatabricksRunNowOperator(
        task_id="ejecutar_databricks",
        databricks_conn_id=DATABRICKS_CONNECTION_ID,
        job_id=DATABRICKS_JOB_ID,
        wait_for_termination=True,
        polling_period_seconds=15,
        databricks_retry_limit=3,
        databricks_retry_delay=10,
        execution_timeout=timedelta(minutes=30),
        do_xcom_push=True
    )

    # 3. Registrar bitacora de ejecucion

    @task(
        trigger_rule="all_done",
        execution_timeout=timedelta(minutes=5)
    )
    def registrar_bitacora():

        from bitacora_cdc import (
            registrar_bitacora as guardar_bitacora
        )

        contexto = get_current_context()

        ti = contexto["ti"]

        resultado = ti.xcom_pull(
            task_ids="ingesta_kafka"
        )

        job_run_id = ti.xcom_pull(
            task_ids="ejecutar_databricks",
            key="run_id"
        )

        estado_job = "no_ejecutado" if DISPARAR_JOB else "delegado_job_nube"

        duracion_job = None

        mensaje_error = None

        fin_job_ms = None

        # Consultar estado real del Job

        if job_run_id:

            try:

                hook = DatabricksHook(
                    databricks_conn_id=DATABRICKS_CONNECTION_ID
                )

                informacion = hook.get_run(
                    int(job_run_id)
                )

                estado = informacion.get(
                    "state",
                    {}
                )

                resultado_job = estado.get(
                    "result_state"
                )

                estado_job = {
                    "SUCCESS": "exitoso",
                    "FAILED": "fallido",
                    "TIMEDOUT": "tiempo_agotado",
                    "CANCELED": "cancelado"
                }.get(
                    resultado_job,
                    resultado_job or "desconocido"
                )

                # Calcular duracion del Job

                inicio = informacion.get(
                    "start_time"
                )

                fin = informacion.get(
                    "end_time"
                )

                if inicio and fin and fin >= inicio:

                    duracion_job = round(
                        (fin - inicio) / 1000,
                        2
                    )

                    fin_job_ms = fin

                if estado_job != "exitoso":

                    mensaje_error = estado.get(
                        "state_message"
                    )

            except Exception as error:

                estado_job = "error_consulta"

                mensaje_error = (
                    f"Error consultando el Job: {error}"
                )

        if not resultado:

            mensaje_error = (
                mensaje_error
                or "La ingesta no devolvio resultados"
            )

        print(f"Job ID: {DATABRICKS_JOB_ID}")

        print(f"Job Run ID: {job_run_id}")

        print(f"Estado del Job: {estado_job}")

        print(
            f"Duracion del Job: {duracion_job} segundos"
        )

        print(
            f"Timestamp final del Job: {fin_job_ms}"
        )

        print(f"Mensaje de error: {mensaje_error}")

        # Guardar archivo de bitacora

        respuesta = guardar_bitacora(
            resultado=resultado,
            dag_run_id=contexto["run_id"],
            job_id=DATABRICKS_JOB_ID,
            job_run_id=job_run_id,
            estado_job=estado_job,
            duracion_job=duracion_job,
            mensaje_error=mensaje_error,
            fin_job_ms=fin_job_ms
        )

        # Conservar estado fallido del procesamiento

        if not resultado or estado_job not in ("exitoso", "delegado_job_nube"):

            raise RuntimeError(
                mensaje_error
                or f"Estado del Job: {estado_job}"
            )

        return respuesta

    # 4. Actualizar tabla Gold de bitacora

    actualizar_bitacora_gold = DatabricksRunNowOperator(
        task_id="actualizar_bitacora_gold",
        databricks_conn_id=DATABRICKS_CONNECTION_ID,
        job_id=DATABRICKS_BITACORA_JOB_ID,
        trigger_rule="all_done",
        wait_for_termination=True,
        polling_period_seconds=15,
        databricks_retry_limit=3,
        databricks_retry_delay=10,
        execution_timeout=timedelta(minutes=15),
        do_xcom_push=True
    )

    # 5. Verificar estado final del pipeline

    @task(
        trigger_rule="all_success",
        retries=0
    )
    def verificar_estado_final():

        print(
            "Pipeline CDC y bitacora Gold "
            "finalizados correctamente"
        )

    # 6. Definir dependencias

    ingesta = ingesta_kafka()

    bitacora = registrar_bitacora()

    verificacion = verificar_estado_final()

    ingesta >> ejecutar_databricks >> bitacora

    bitacora >> actualizar_bitacora_gold

    [
        ingesta,
        ejecutar_databricks,
        bitacora,
        actualizar_bitacora_gold
    ] >> verificacion


fase2_cdc_pipeline()