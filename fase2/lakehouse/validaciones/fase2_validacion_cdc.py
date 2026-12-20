# Databricks notebook source
from pyspark.sql import functions as F

RUTA_CDC = "/Volumes/ss2_grupo13/bronze/cdc_raw/"

print("Iniciando validacion de archivos CDC")

archivos = dbutils.fs.ls(RUTA_CDC)

archivos_jsonl = [
    archivo.path
    for archivo in archivos
    if archivo.name.endswith(".jsonl")
]

if not archivos_jsonl:
    raise RuntimeError("No existen archivos CDC")

print(f"Archivos encontrados: {len(archivos_jsonl)}")

df = spark.read.json(archivos_jsonl)

total_eventos = df.count()

print(f"Total de eventos CDC: {total_eventos}")

if total_eventos == 0:
    raise RuntimeError("No existen eventos CDC")

# Resumen por operacion
display(
    df.groupBy("op")
    .count()
    .orderBy("op")
)

# Resumen por topic
display(
    df.groupBy(
        F.col("_kafka.topic").alias("topic")
    )
    .count()
    .orderBy("topic")
)

# Resumen por lote
display(
    df.groupBy("_batch_id")
    .count()
    .orderBy("_batch_id")
)

print("Validacion CDC completada correctamente")