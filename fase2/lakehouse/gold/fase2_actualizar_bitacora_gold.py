# Databricks notebook source
ruta = "/Volumes/ss2_grupo13/bronze/bitacora_raw/"

df = spark.read.json(ruta + "*.jsonl")

print("Total de registros:", df.count())

df.printSchema()

display(df)

# COMMAND ----------

from pyspark.sql import functions as F

df_bitacora = (
    df
    .withColumn(
        "fecha_procesamiento",
        F.to_timestamp("fecha_procesamiento")
    )
    .withColumn(
        "duracion_job_segundos",
        F.col("duracion_job_segundos").cast("double")
    )
    .withColumn(
        "latencia_segundos",
        F.col("latencia_segundos").cast("double")
    )
)

df_bitacora.write \
    .format("delta") \
    .mode("overwrite") \
    .saveAsTable("ss2_grupo13.gold.bitacora_ingesta")

print("Tabla de bitacora creada correctamente")

# COMMAND ----------

from pyspark.sql import functions as F

ruta = "/Volumes/ss2_grupo13/bronze/bitacora_raw/"

df = spark.read.json(ruta + "*.jsonl")

df_bitacora = (
    df
    .withColumn(
        "fecha_procesamiento",
        F.to_timestamp("fecha_procesamiento")
    )
    .withColumn(
        "duracion_job_segundos",
        F.col("duracion_job_segundos").cast("double")
    )
    .withColumn(
        "latencia_segundos",
        F.col("latencia_segundos").cast("double")
    )
)

df_bitacora.write \
    .format("delta") \
    .mode("overwrite") \
    .saveAsTable("ss2_grupo13.gold.bitacora_ingesta")

print("Tabla actualizada correctamente")
print("Total de registros:", df_bitacora.count())

display(df_bitacora)