# Databricks notebook source
# MAGIC %run ./00_config

# COMMAND ----------
from pyspark.sql import functions as F, Window

T_EV = t(BRONZE, "cdc_eventos")
T_HIST = t(SILVER, "empresa_historia")
BASELINE = "2024-01-01 00:00:00"
BAJA = "__BAJA__"

fila = F.coalesce("after", "before")
ev = (spark.table(T_EV).filter("tabla = 'empresa'")
      .select(F.get_json_object(fila, "$.id").cast("int").alias("empresa_id"),
              F.initcap(F.trim(F.get_json_object(fila, "$.tamano"))).alias("tamano"),
              "op", "lsn", "offset", "ts_origen"))

# Solo eventos válidos (los inválidos irán a cuarentena en el paso 2.4)
ev = ev.filter((F.col("empresa_id") > 0) &
               ((F.col("op") == "d") | (F.col("tamano").isNotNull() & (F.col("tamano") != ""))))

w = Window.partitionBy("empresa_id").orderBy(F.col("lsn").asc_nulls_first(), F.col("offset").asc())

ev = (ev.withColumn("estado", F.when(F.col("op") == "d", F.lit(BAJA)).otherwise(F.col("tamano")))
        .withColumn("previo", F.lag("estado").over(w)))

# Solo los eventos que cambian el estado (primer evento, cambio de tamaño o baja)
cambios = (ev.filter("previo IS NULL OR estado != previo")
           .withColumn("es_baseline", F.col("previo").isNull() & (F.col("op") == "r"))
           .withColumn("inicio", F.when(F.col("es_baseline"), F.lit(BASELINE).cast("timestamp"))
                                  .otherwise(F.col("ts_origen"))))

# Cierre de cada versión = inicio del siguiente cambio
hist = (cambios
        .withColumn("vigente_hasta", F.lead("inicio").over(w))
        .withColumn("siguiente", F.lead("estado").over(w))
        .filter(F.col("estado") != BAJA)
        .select("empresa_id", "tamano",
                F.col("inicio").alias("vigente_desde"), "vigente_hasta",
                F.col("vigente_hasta").isNull().alias("es_actual"),
                (F.col("siguiente") == BAJA).alias("marca_baja"),
                "es_baseline",
                F.col("lsn").alias("_lsn"), F.col("offset").alias("_offset")))

(hist.write.format("delta").mode("overwrite")
     .option("overwriteSchema", "true").saveAsTable(T_HIST))
print(spark.table(T_HIST).count(), "versiones")