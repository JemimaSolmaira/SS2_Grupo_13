# Databricks notebook source
# Databricks notebook source
# MAGIC %run ./00_config

# COMMAND ----------
from pyspark.sql import functions as F, Window

T_EV = t(BRONZE, "cdc_eventos")

def tipar(col, tipo):
    c = F.col(col)
    if tipo == "date":      # Debezium: días desde 1970 (int) o texto ISO
        return F.when(c.rlike(r"^-?\d+$"), F.date_add(F.lit("1970-01-01").cast("date"), c.cast("int"))) \
                .otherwise(c.cast("date"))
    if tipo == "timestamp": # numérico = microsegundos; texto = ISO (ZonedTimestamp)
        return F.when(c.rlike(r"^-?\d+$"), (c.cast("bigint")/1000000).cast("timestamp")) \
                .otherwise(c.cast("timestamp"))
    return c.cast(tipo)

META = {"is_deleted":"boolean","_op":"string","_es_snapshot":"boolean","_lsn":"bigint",
        "_offset":"bigint","_partition":"int","_ts_origen":"timestamp","_lote":"string"}

def procesar(tabla):
    cols, llave = ESQUEMAS[tabla], TABLAS[tabla]
    destino = t(SILVER, tabla)
    ddl = ", ".join([f"{c} {tp}" for c, tp in {**cols, **META}.items()])
    spark.sql(f"CREATE TABLE IF NOT EXISTS {destino} ({ddl}) USING DELTA")

    ev = (spark.table(T_EV).filter(F.col("tabla") == tabla)
          .withColumn("fila", F.coalesce("after", "before")))      # un 'd' usa before
    sel = [tipar_expr for tipar_expr in []]
    campos = [F.get_json_object("fila", f"$.{c}").alias(c) for c in cols]
    base = ev.select(*campos,
        (F.col("op") == "d").alias("is_deleted"), F.col("op").alias("_op"),
        F.col("es_snapshot").alias("_es_snapshot"), F.col("lsn").alias("_lsn"),
        F.col("offset").alias("_offset"), F.col("partition").alias("_partition"),
        F.col("ts_origen").alias("_ts_origen"), F.col("lote").alias("_lote"))
    base = base.select(*[tipar(c, tp).alias(c) for c, tp in cols.items()],
                       *[F.col(m) for m in META])

    # Última versión por llave: LSN y offset de desempate (misma partición)
    w = Window.partitionBy(llave).orderBy(F.col("_lsn").desc_nulls_last(), F.col("_offset").desc())
    ult = base.withColumn("_rn", F.row_number().over(w)).filter("_rn = 1").drop("_rn")
    ult.createOrReplaceTempView("src")

    meta_set = ", ".join([f"t.{m} = s.{m}" for m in META])
    guarda = ("(coalesce(s._lsn,-1) > coalesce(t._lsn,-1) OR "
              "(coalesce(s._lsn,-1) = coalesce(t._lsn,-1) AND s._offset > t._offset))")
    spark.sql(f"""
      MERGE INTO {destino} t USING src s ON t.{llave} = s.{llave}
      WHEN MATCHED AND s.is_deleted AND {guarda} THEN UPDATE SET {meta_set}
      WHEN MATCHED AND NOT s.is_deleted AND {guarda} THEN UPDATE SET *
      WHEN NOT MATCHED THEN INSERT *""")

for tabla in TABLAS:
    procesar(tabla)
    print("ok", tabla)

# COMMAND ----------
# Conteo de filas activas por tabla
for tabla in TABLAS:
    n = spark.table(t(SILVER, tabla)).filter("NOT is_deleted").count()
    print(f"{tabla}: {n}")