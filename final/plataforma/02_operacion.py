# Databricks notebook source
# MAGIC %md
# MAGIC # Observabilidad de la plataforma (tarea del Job)
# MAGIC
# MAGIC | Tabla | Grano | Contenido |
# MAGIC |---|---|---|
# MAGIC | `gold.operacion_lotes` | lote de CDC | Filas en bronze, eventos válidos y rechazados por las reglas de calidad, latencia y cumplimiento del SLA |
# MAGIC | `gold.operacion_tareas` | corrida × tarea del Job | Inicio, fin, duración y resultado de cada tarea (tablas de sistema `system.lakeflow_by_principal`) |
# MAGIC | `gold.operacion_sla` | corrida del Job | Foto del estado: frescura del último lote contra el SLA |
# MAGIC
# MAGIC **SLA de frescura: un cambio en la fuente está en gold en 45 minutos o menos.**
# MAGIC El Job corre cada 30 minutos, más unos 5 minutos de espera del DAG y unos 5 de proceso; 45 minutos da margen sin ocultar fallas.

# COMMAND ----------
dbutils.widgets.text("catalogo", "ss2_grupo13")
dbutils.widgets.text("sla_minutos", "45")
dbutils.widgets.text("job_id", "")
dbutils.widgets.text("job_run_id", "")
C = dbutils.widgets.get("catalogo")
SLA = float(dbutils.widgets.get("sla_minutos"))
JOB_ID = dbutils.widgets.get("job_id")
RUN_ID = dbutils.widgets.get("job_run_id")
import json

# COMMAND ----------
lotes = spark.sql(f"""
WITH b AS (SELECT lote, count(*) AS filas_bronze, count(DISTINCT tabla) AS tablas,
                  min(ingestado_en) AS ingestado_en
           FROM {C}.bronze.cdc_eventos GROUP BY lote),
q AS (SELECT lote, sum(total) AS eventos_evaluados, sum(validos) AS eventos_validos,
             sum(rechazados) AS eventos_rechazados FROM {C}.silver.metricas_calidad GROUP BY lote)
SELECT b.lote, b.filas_bronze, b.tablas, b.ingestado_en,
       q.eventos_evaluados, q.eventos_validos, q.eventos_rechazados,
       q.eventos_rechazados / NULLIF(q.eventos_evaluados, 0) AS tasa_rechazo,
       f.eventos_cdc, f.max_ts_origen, f.llegada_gold,
       f.latencia_seg / 60 AS latencia_min,
       CASE WHEN f.latencia_seg IS NULL THEN NULL WHEN f.latencia_seg / 60 <= {SLA} THEN true ELSE false END AS cumple_sla
FROM b LEFT JOIN q USING (lote) LEFT JOIN {C}.gold.frescura f USING (lote)
""")
lotes.write.mode("overwrite").option("overwriteSchema", "true").saveAsTable(f"{C}.gold.operacion_lotes")
spark.sql(f"COMMENT ON TABLE {C}.gold.operacion_lotes IS 'Observabilidad por lote de CDC: filas en bronze, resultado de las reglas de calidad, latencia y cumplimiento del SLA de frescura ({SLA:.0f} min).'")
for col, txt in {"filas_bronze": "Eventos del lote guardados en bronze.",
                 "eventos_rechazados": "Eventos enviados a cuarentena por las reglas de calidad.",
                 "tasa_rechazo": "Rechazados / evaluados.",
                 "latencia_min": "Minutos entre el último cambio del lote en la fuente y su llegada a gold.",
                 "cumple_sla": f"Verdadero si la latencia es de {SLA:.0f} minutos o menos."}.items():
    spark.sql(f"ALTER TABLE {C}.gold.operacion_lotes ALTER COLUMN {col} COMMENT '{txt}'")

# COMMAND ----------
# Duración por tarea desde las tablas de sistema. Se usa system.lakeflow_by_principal, que filtra las corridas
# según los permisos de quien ejecuta (no requiere SELECT sobre system.lakeflow, que solo concede el dueño del
# catálogo system). Si no está disponible se intenta system.lakeflow.
filtro = f"AND t.job_id = '{JOB_ID}'" if JOB_ID else ""
estado_tareas = "sin fuente"
for fuente in ("system.lakeflow_by_principal", "system.lakeflow"):
    try:
        tareas = spark.sql(f"""
        SELECT t.job_id, t.job_run_id, t.task_key, t.run_id AS task_run_id,
               min(t.period_start_time) AS inicio, max(t.period_end_time) AS fin,
               (unix_timestamp(max(t.period_end_time)) - unix_timestamp(min(t.period_start_time))) / 60 AS duracion_min,
               max_by(t.result_state, t.period_end_time) AS resultado,
               max_by(t.termination_code, t.period_end_time) AS codigo_terminacion
        FROM {fuente}.job_task_run_timeline t
        WHERE t.period_start_time >= current_timestamp() - INTERVAL 7 DAYS {filtro}
        GROUP BY t.job_id, t.job_run_id, t.task_key, t.run_id
        """)
        tareas.write.mode("overwrite").option("overwriteSchema", "true").saveAsTable(f"{C}.gold.operacion_tareas")
        spark.sql(f"COMMENT ON TABLE {C}.gold.operacion_tareas IS 'Duración y resultado de cada tarea del Job en los últimos 7 días ({fuente}.job_task_run_timeline).'")
        estado_tareas = f"ok ({fuente})"
        break
    except Exception as e:  # sin acceso a esta fuente: se prueba la siguiente y no se detiene el Job
        estado_tareas = f"sin acceso a {fuente}: {str(e)[:200]}"

# COMMAND ----------
foto = spark.sql(f"""
SELECT current_timestamp() AS medido_en, '{RUN_ID}' AS job_run_id,
       max(llegada_gold) AS ultimo_lote_en_gold,
       max_by(latencia_seg, llegada_gold) / 60 AS latencia_ultimo_lote_min,
       (unix_timestamp(current_timestamp()) - unix_timestamp(max(llegada_gold))) / 60 AS minutos_desde_ultimo_lote,
       {SLA} AS sla_minutos,
       max_by(latencia_seg, llegada_gold) / 60 <= {SLA} AS cumple_sla
FROM {C}.gold.frescura WHERE eventos_cdc > 0
""")
foto.write.mode("append").saveAsTable(f"{C}.gold.operacion_sla")
spark.sql(f"COMMENT ON TABLE {C}.gold.operacion_sla IS 'Una fila por corrida del Job: frescura del último lote contra el SLA. La alerta SQL de frescura lee esta tabla.'")

r = foto.first()
dbutils.notebook.exit(json.dumps({"lotes": lotes.count(), "tareas": estado_tareas,
                                  "latencia_ultimo_lote_min": r.latencia_ultimo_lote_min, "cumple_sla": r.cumple_sla}, default=str))
