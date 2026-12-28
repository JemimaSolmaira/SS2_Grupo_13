# Databricks notebook source
# MAGIC %md
# MAGIC # Anomalías diarias FOB
# MAGIC Z-score con los 30 días calendario anteriores, excluyendo el día evaluado.
# MAGIC Mínimo 14 observaciones válidas. Media y banda de ±3 desviaciones estándar.
# MAGIC Días sin registro son desconocidos; días con comercio y sin exportaciones se consideran FOB cero.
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

serie=spark.sql(f"""
SELECT fecha, CAST(COALESCE(MEASURE(exportaciones_usd), 0) AS DOUBLE) AS observado
FROM {S}.mv_comercio_exterior
WHERE fecha < TO_DATE(FROM_UTC_TIMESTAMP(CURRENT_TIMESTAMP(), 'America/Guatemala'))
GROUP BY fecha
""")
limites=serie.agg(F.min("fecha").alias("inicio"),F.max("fecha").alias("fin")).first()
assert limites.inicio is not None, "No hay fechas completas disponibles"
cal=spark.range(1).select(F.explode(F.sequence(F.lit(limites.inicio),F.lit(limites.fin))).alias("fecha"))
d=cal.join(serie,"fecha","left").withColumn("hay_datos",F.col("observado").isNotNull())
w=Window.orderBy("fecha").rowsBetween(-30,-1)
d=(d.withColumn("n_ventana",F.count("observado").over(w))
     .withColumn("esperado",F.avg("observado").over(w))
     .withColumn("desviacion",F.stddev_samp("observado").over(w))
     .withColumn("z_score",F.when((F.col("n_ventana")>=14)&(F.col("desviacion")>0)&F.col("hay_datos"),
                     (F.col("observado")-F.col("esperado"))/F.col("desviacion")))
     .withColumn("limite_inferior",F.when(F.col("n_ventana")>=14,F.greatest(F.lit(0.0),F.col("esperado")-3*F.col("desviacion"))))
     .withColumn("limite_superior",F.when(F.col("n_ventana")>=14,F.col("esperado")+3*F.col("desviacion")))
     .withColumn("severidad",
         F.when(~F.col("hay_datos"),"SIN_DATOS")
          .when(F.col("n_ventana")<14,"HISTORIA_INSUFICIENTE")
          .when((F.col("desviacion")==0)&(F.abs(F.col("observado")-F.col("esperado"))>0.01),"ALTA")
          .when(F.abs("z_score")>=3,"ALTA")
          .when(F.abs("z_score")>=2.5,"MEDIA")
          .otherwise("NORMAL"))
     .withColumn("serie",F.lit("exportaciones_fob_usd"))
     .withColumn("es_anomalia",F.col("severidad").isin("ALTA","MEDIA"))
     .withColumn("actualizado_en",F.current_timestamp())
     .select("fecha","serie","observado","esperado","n_ventana","desviacion","z_score",
             "limite_inferior","limite_superior","severidad","es_anomalia","hay_datos","actualizado_en"))
d.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(f"{A}.serie_diaria_control")
anom=spark.table(f"{A}.serie_diaria_control").filter("es_anomalia")
anom.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(f"{A}.anomalias")
print("Estado de la serie:")
d.groupBy("severidad").count().orderBy("severidad").show()
anom.orderBy(F.desc("fecha")).show(10,False)
dbutils.notebook.exit(json.dumps({"estado":"ok","serie":"exportaciones_fob_usd","dias":d.count(),
 "anomalias":anom.count(),"altas":anom.filter("severidad = 'ALTA'").count()}))
