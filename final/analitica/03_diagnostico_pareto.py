# Databricks notebook source
# MAGIC %md
# MAGIC # Contribución de países a la variación de FOB
# MAGIC Pareto según magnitud absoluta de la contribución, conservando el signo real del cambio.
# COMMAND ----------
from pyspark.sql import functions as F, Window
import re,json

dbutils.widgets.text("catalogo", "ss2_grupo13_dev")
C = dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?", C):
    raise ValueError(f"Catálogo no autorizado: {C}")
S=f"{C}.semantica"
A=f"{C}.analitica"
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {A}")

meses = spark.sql(f"""
SELECT mes, MEASURE(exportaciones_usd) AS fob
FROM {S}.mv_comercio_exterior
WHERE mes < TO_DATE(DATE_TRUNC('MONTH', FROM_UTC_TIMESTAMP(CURRENT_TIMESTAMP(), 'America/Guatemala')))
GROUP BY mes ORDER BY mes DESC LIMIT 2
""").collect()
assert len(meses)==2 and all(r.fob is not None for r in meses), "Faltan meses completos"
m1,m0=meses[0].mes,meses[1].mes
assert (m1.year*12+m1.month)-(m0.year*12+m0.month)==1, "Meses no consecutivos"
delta=float(meses[0].fob)-float(meses[1].fob)

r=spark.sql(f"""
SELECT mes, COALESCE(CAST(pais_id AS STRING),'Sin país') AS segmento,
       MEASURE(exportaciones_usd) AS fob_usd
FROM {S}.mv_comercio_exterior
WHERE mes IN (DATE '{m0}',DATE '{m1}')
GROUP BY mes,COALESCE(CAST(pais_id AS STRING),'Sin país')
""").filter("fob_usd IS NOT NULL")
b=r.filter(F.col("mes")==F.lit(m0)).select("segmento",F.col("fob_usd").cast("double").alias("fob_base_usd"))
a=r.filter(F.col("mes")==F.lit(m1)).select("segmento",F.col("fob_usd").cast("double").alias("fob_actual_usd"))
d=(b.join(a,"segmento","full").fillna(0,["fob_base_usd","fob_actual_usd"])
    .withColumn("variacion_usd",F.col("fob_actual_usd")-F.col("fob_base_usd"))
    .withColumn("variacion_abs_usd",F.abs("variacion_usd")))
tot=d.agg(F.sum("variacion_usd").alias("delta"),F.sum("variacion_abs_usd").alias("magnitud"),
          F.sum("fob_actual_usd").alias("fob_actual")).first()
assert abs(float(tot.delta)-delta)<=max(0.02,abs(delta)*1e-10), "Cambios por país no reconcilian con FOB total"
orden=Window.orderBy(F.desc("variacion_abs_usd"),F.asc("segmento"))
acum=orden.rowsBetween(Window.unboundedPreceding,Window.currentRow)

res=(d.withColumn("mes_base",F.lit(m0)).withColumn("mes_actual",F.lit(m1))
     .withColumn("dimension",F.lit("pais_id"))
     .withColumn("contribucion_variacion_pct",F.lit(100.0)*F.col("variacion_usd")/F.lit(delta) if delta else F.lit(None).cast("double"))
     .withColumn("participacion_abs_pct",F.lit(100.0)*F.col("variacion_abs_usd")/F.lit(float(tot.magnitud)) if tot.magnitud else F.lit(None).cast("double"))
     .withColumn("participacion_fob_actual_pct",F.lit(100.0)*F.col("fob_actual_usd")/F.lit(float(tot.fob_actual)) if tot.fob_actual else F.lit(None).cast("double"))
     .withColumn("ranking",F.row_number().over(orden))
     .withColumn("acumulado_abs_pct",F.sum("participacion_abs_pct").over(acum))
     .withColumn("grupo_80pct",F.when(F.col("participacion_abs_pct").isNotNull(),
                      F.col("acumulado_abs_pct")-F.col("participacion_abs_pct")<80.0).otherwise(F.lit(None).cast("boolean")))
     .withColumn("actualizado_en",F.current_timestamp()))
res.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(f"{A}.diag_pareto")
res.orderBy("ranking").select("segmento","fob_base_usd","fob_actual_usd","variacion_usd","acumulado_abs_pct").show(10,False)
print("Variación USD total:",delta)
dbutils.notebook.exit(json.dumps({"estado":"ok","mes_base":str(m0),"mes_actual":str(m1),
 "variacion_usd":delta,"paises":d.count()}))
