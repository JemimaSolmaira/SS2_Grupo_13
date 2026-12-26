# Databricks notebook source
# MAGIC %md
# MAGIC # Capa gold única: marts de la Fase 1 en Unity Catalog
# MAGIC El DAG `final_exportar_marts` (Fase 1, ruta A) deja en `/Volumes/<catalogo>/bronze/marts_fase1/<corte>/` un CSV por tabla de `marts`
# MAGIC y un `manifiesto.json` con filas, columnas, tipos y sumas de control.
# MAGIC Este notebook:
# MAGIC 1. Lee el último corte (`ultimo.json`).
# MAGIC 2. Carga cada tabla en `gold.<tabla>` con los tipos de PostgreSQL traducidos a Spark (reemplaza: volver a correr no duplica).
# MAGIC 3. Compara conteos y sumas contra el manifiesto, guarda el resultado en `gold.control_marts_fase1` y **falla** si algo no coincide.

# COMMAND ----------
dbutils.widgets.text("catalogo", "ss2_grupo13")
C = dbutils.widgets.get("catalogo")
RUTA = f"/Volumes/{C}/bronze/marts_fase1"

import json, os
from decimal import Decimal
from pyspark.sql import functions as F

if not os.path.exists(f"{RUTA}/ultimo.json"):
    dbutils.notebook.exit(json.dumps({"estado": "sin_corte", "detalle": "El DAG final_exportar_marts aún no ha corrido"}))

corte = json.load(open(f"{RUTA}/ultimo.json"))["corte"]
man = json.load(open(f"{RUTA}/{corte}/manifiesto.json"))

def tipo_spark(c):
    t = c["tipo"]
    if t in ("integer",): return "int"
    if t in ("smallint",): return "smallint"
    if t in ("bigint",): return "bigint"
    if t in ("numeric", "decimal"):
        return f"decimal({c['precision'] or 38},{c['escala'] or 0})" if c["precision"] else "decimal(38,6)"
    if t in ("real", "double precision"): return "double"
    if t == "boolean": return "boolean"
    if t == "date": return "date"
    if t.startswith("timestamp"): return "timestamp"
    return "string"

# COMMAND ----------
control = []
for tabla, info in man["tablas"].items():
    df = (spark.read.option("header", True).option("multiLine", True).option("escape", '"')
          .option("inferSchema", False).csv(f"{RUTA}/{corte}/{tabla}.csv"))
    df = df.select([F.col(c["nombre"]).cast(tipo_spark(c)).alias(c["nombre"]) for c in info["columnas"]])
    destino = f"{C}.gold.{tabla}"
    df.write.mode("overwrite").option("overwriteSchema", "true").saveAsTable(destino)
    spark.sql(f"COMMENT ON TABLE {destino} IS 'Mart de la Fase 1 (data warehouse PostgreSQL) consolidado en Unity Catalog. Corte {corte}.'")

    filas_uc = spark.table(destino).count()
    control.append((corte, tabla, "filas", str(info["filas"]), str(filas_uc), int(info["filas"]) == filas_uc))
    for col, suma_dw in info["sumas"].items():
        suma_uc = spark.table(destino).agg(F.sum(col)).first()[0] or Decimal(0)
        control.append((corte, tabla, f"suma({col})", suma_dw, str(suma_uc), Decimal(suma_dw) == Decimal(str(suma_uc))))

res = spark.createDataFrame(control, "corte string, tabla string, prueba string, valor_dw string, valor_uc string, coincide boolean") \
           .withColumn("validado_en", F.current_timestamp())
res.write.mode("append").saveAsTable(f"{C}.gold.control_marts_fase1")
spark.sql(f"COMMENT ON TABLE {C}.gold.control_marts_fase1 IS 'Conteos y sumas de control de los marts de la Fase 1: data warehouse contra Unity Catalog, por corte.'")

fallas = [r for r in control if not r[5]]
assert not fallas, f"Los marts no coinciden con el data warehouse: {fallas}"
dbutils.notebook.exit(json.dumps({"estado": "ok", "corte": corte, "pruebas": len(control)}))
