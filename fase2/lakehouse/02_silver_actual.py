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


# COMMAND ----------
# ===== CALIDAD Y CUARENTENA =====
T_EV  = t(BRONZE, "cdc_eventos")
T_Q   = t(SILVER, "cuarentena_eventos")
T_MET = t(SILVER, "metricas_calidad")
T_VAL = t(BRONZE, "cdc_eventos_validos")

spark.sql(f"""CREATE TABLE IF NOT EXISTS {T_Q} (
  topic STRING, partition INT, offset BIGINT, tabla STRING, op STRING,
  llave_id STRING, lsn BIGINT, motivo STRING, datos STRING, lote STRING,
  fecha_cuarentena TIMESTAMP) USING DELTA""")

def num(c, tp):
    return F.expr(f"try_cast(get_json_object(fila, '$.{c}') as {tp})")

def fch(c):
    raw = F.get_json_object("fila", f"$.{c}")
    return (F.when(raw.rlike(r"^-?\d+$"),
                   F.date_add(F.lit("1970-01-01").cast("date"), raw.cast("int")))
             .otherwise(F.expr(f"try_cast(get_json_object(fila, '$.{c}') as date)")))

ev = spark.table(T_EV).withColumn("fila", F.coalesce("after", "before"))

hoy = F.to_date(F.from_utc_timestamp(F.current_timestamp(), "America/Guatemala"))
nd  = F.col("op") != "d"                      # un delete solo valida su llave
tab = lambda n: F.col("tabla") == n
idv, fkey = num("id", "int"), fch("fecha")
fob, peso = num("valor_fob_usd", "decimal(16,2)"), num("peso_neto_kg", "decimal(14,2)")
nlin, tasa = num("numero_linea", "int"), num("tasa_referencia", "decimal(8,5)")
fa  = fch("fecha_aceptacion")
top = F.lower(F.translate(F.trim(F.get_json_object("fila", "$.tipo_operacion")),
                          "áéíóúÁÉÍÓÚ", "aeiouAEIOU"))

reglas = [
 (F.when(tab("tipo_cambio"), fkey.isNull()).otherwise(idv.isNull() | (idv <= 0)), "llave nula o invalida"),
 (nd & tab("declaracion_linea") & (fob.isNull() | (fob <= 0)), "valor_fob_usd nulo o no positivo"),
 (nd & tab("declaracion_linea") & peso.isNotNull() & (peso < 0), "peso_neto_kg negativo"),
 (nd & tab("declaracion_linea") & (nlin.isNull() | (nlin <= 0)), "numero_linea invalido"),
 (nd & tab("declaracion") & (top.isNull() | ~top.isin("exportacion", "importacion")), "tipo_operacion invalido"),
 (nd & tab("declaracion") & (fa.isNull() | (fa > hoy)), "fecha_aceptacion nula o futura"),
 (nd & tab("tipo_cambio") & (tasa.isNull() | (tasa < 5) | (tasa > 10)), "tasa fuera de 5-10"),
]
motivos = F.filter(F.array(*[F.when(F.coalesce(c, F.lit(False)), F.lit(m)) for c, m in reglas]),
                   lambda x: x.isNotNull())

mal = (ev.withColumn("motivos", motivos).filter(F.size("motivos") > 0)
         .select("topic", "partition", "offset", "tabla", "op",
                 F.coalesce(idv.cast("string"), fkey.cast("string")).alias("llave_id"),
                 "lsn", F.concat_ws("; ", "motivos").alias("motivo"),
                 F.col("evento_raw").alias("datos"), "lote",
                 F.current_timestamp().alias("fecha_cuarentena")))
mal.createOrReplaceTempView("mal")
spark.sql(f"""MERGE INTO {T_Q} q USING mal m
  ON q.topic=m.topic AND q.partition=m.partition AND q.offset=m.offset
  WHEN NOT MATCHED THEN INSERT *""")

# Eventos válidos = bronze menos cuarentena (silver e historia leen esta vista)
spark.sql(f"""CREATE OR REPLACE VIEW {T_VAL} AS
  SELECT e.* FROM {T_EV} e LEFT ANTI JOIN {T_Q} q
  ON e.topic=q.topic AND e.partition=q.partition AND e.offset=q.offset""")

# Métricas por lote y tabla (tombstones: el consumidor los descarta antes de bronze)
spark.sql(f"""CREATE OR REPLACE TABLE {T_MET} USING DELTA AS
  SELECT e.lote, e.tabla, count(*) AS total, count(*) - count(q.offset) AS validos,
         count(q.offset) AS rechazados, CAST(0 AS BIGINT) AS tombstones,
         current_timestamp() AS calculado_en
  FROM {T_EV} e LEFT JOIN {T_Q} q
    ON e.topic=q.topic AND e.partition=q.partition AND e.offset=q.offset
  GROUP BY e.lote, e.tabla""")

# Llaves con un evento inválido más nuevo que su fila en silver: gold las excluye hasta corregirse
partes = [f"""SELECT q.tabla, q.llave_id FROM {T_Q} q
              JOIN {t(SILVER, tb)} s ON CAST(s.{lv} AS STRING) = q.llave_id
              WHERE q.tabla = '{tb}' AND q.lsn > s._lsn"""
          for tb, lv in [("declaracion","id"), ("declaracion_linea","id"), ("tipo_cambio","fecha")]]

def procesar(tabla):
    cols, llave = ESQUEMAS[tabla], TABLAS[tabla]
    destino = t(SILVER, tabla)
    ddl = ", ".join([f"{c} {tp}" for c, tp in {**cols, **META}.items()])
    spark.sql(f"CREATE TABLE IF NOT EXISTS {destino} ({ddl}) USING DELTA")

    ev = (spark.table(T_VAL).filter(F.col("tabla") == tabla)
          .withColumn("fila", F.coalesce("after", "before")))
    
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
spark.sql(f"CREATE OR REPLACE VIEW {t(SILVER,'llaves_en_cuarentena')} AS " + " UNION ".join(partes))

# COMMAND ----------
# Conteo de filas activas por tabla
for tabla in TABLAS:
    n = spark.table(t(SILVER, tabla)).filter("NOT is_deleted").count()
    print(f"{tabla}: {n}")