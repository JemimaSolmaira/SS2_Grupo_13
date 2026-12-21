# Databricks notebook source
# Databricks notebook source
# MAGIC %run ./00_config

# COMMAND ----------
from pyspark.sql import functions as F

T_EV  = t(BRONZE, "cdc_eventos")
T_ARC = t(BRONZE, "cdc_archivos_procesados")

spark.sql(f"""
CREATE TABLE IF NOT EXISTS {T_EV} (
  topic STRING, partition INT, offset BIGINT,
  tabla STRING, op STRING, es_snapshot BOOLEAN,
  lsn BIGINT, ts_origen_ms BIGINT, ts_origen TIMESTAMP,
  llave STRING, before STRING, after STRING,
  lote STRING, archivo STRING, ingestado_en TIMESTAMP, evento_raw STRING
) USING DELTA""")
spark.sql(f"""
CREATE TABLE IF NOT EXISTS {T_ARC} (archivo STRING, lote STRING, filas BIGINT, procesado_en TIMESTAMP)
USING DELTA""")

# COMMAND ----------
# Archivos pendientes (no registrados aún)
todos = [f.path for f in dbutils.fs.ls(VOLUMEN_CDC) if f.name.endswith(".jsonl")]
hechos = {r.archivo for r in spark.table(T_ARC).collect()}
pendientes = [p for p in todos if p.split("/")[-1] not in hechos]
print(f"Archivos: {len(todos)} | pendientes: {len(pendientes)}")

# COMMAND ----------
if pendientes:
    raw = spark.read.text(pendientes)
    j = lambda p: F.get_json_object("value", p)
    ev = (raw.select(
        j("$._kafka.topic").alias("topic"),
        j("$._kafka.partition").cast("int").alias("partition"),
        j("$._kafka.offset").cast("bigint").alias("offset"),
        j("$.source.table").alias("tabla"),
        j("$.op").alias("op"),
        (j("$.op") == "r").alias("es_snapshot"),
        j("$.source.lsn").cast("bigint").alias("lsn"),
        j("$.source.ts_ms").cast("bigint").alias("ts_origen_ms"),
        (j("$.source.ts_ms").cast("bigint") / 1000).cast("timestamp").alias("ts_origen"),
        j("$._kafka.key").alias("llave"),
        j("$.before").alias("before"),
        j("$.after").alias("after"),
        j("$._batch_id").alias("lote"),
        j("$._file_name").alias("archivo"),
        F.current_timestamp().alias("ingestado_en"),
        F.col("value").alias("evento_raw"),
    ).dropDuplicates(["topic", "partition", "offset"]))
    ev.createOrReplaceTempView("nuevos")

    # Insert-only: nunca actualiza ni borra filas existentes
    spark.sql(f"""
      MERGE INTO {T_EV} t USING nuevos s
      ON t.topic=s.topic AND t.partition=s.partition AND t.offset=s.offset
      WHEN NOT MATCHED THEN INSERT *""")

    (ev.groupBy("archivo", "lote").count()
       .select("archivo", "lote", F.col("count").alias("filas"),
               F.current_timestamp().alias("procesado_en"))
       .write.mode("append").saveAsTable(T_ARC))

# COMMAND ----------
display(spark.table(T_EV).groupBy("tabla", "op").count().orderBy("tabla", "op"))