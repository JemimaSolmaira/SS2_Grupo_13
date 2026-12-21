# Databricks notebook source
# MAGIC %run ./00_config

# COMMAND ----------
from pyspark.sql import functions as F

# Insumos externos para Gold:
# - Banco Mundial (API/dlt) -> bronze crudo + silver consolidado
# - Metas CSV (fase 1)      -> silver.metas
#
# Nota: los archivos JSONL del Banco Mundial los deja el DAG fase2_api_pipeline
# en /Volumes/<catalogo>/bronze/api_raw/. Las metas deben estar disponibles
# como CSV (por defecto en /Volumes/<catalogo>/bronze/metas_raw/metas.csv).

try:
    dbutils.widgets.text("ruta_metas", f"/Volumes/{CATALOGO}/{BRONZE}/metas_raw/metas.csv")
    RUTA_METAS = dbutils.widgets.get("ruta_metas")
except NameError:
    RUTA_METAS = f"/Volumes/{CATALOGO}/{BRONZE}/metas_raw/metas.csv"

T_BM_BRONZE = t(BRONZE, "banco_mundial")
T_BM_SILVER = t(SILVER, "banco_mundial_indicadores")
T_METAS     = t(SILVER, "metas")
T_METAS_Q   = t(SILVER, "metas_cuarentena")

# COMMAND ----------
# ===== BANCO MUNDIAL: BRONZE (crudo, append-only por lote/archivo) =====
spark.sql(f"""
CREATE TABLE IF NOT EXISTS {T_BM_BRONZE} (
  indicador STRING,
  indicador_nombre STRING,
  pais_iso3 STRING,
  anio INT,
  valor DOUBLE,
  fuente STRING,
  lote STRING,
  archivo STRING,
  ingestado_en TIMESTAMP,
  raw STRING
) USING DELTA
""")
spark.sql(f"""
CREATE TABLE IF NOT EXISTS {t(BRONZE, 'banco_mundial_archivos')} (
  archivo STRING, lote STRING, filas BIGINT, procesado_en TIMESTAMP
) USING DELTA
""")

archivos = [f.path for f in dbutils.fs.ls(VOLUMEN_API) if f.name.endswith(".jsonl")]
ya = {r.archivo for r in spark.table(t(BRONZE, "banco_mundial_archivos")).collect()}
pendientes = [p for p in archivos if p.split("/")[-1] not in ya]
print(f"API archivos: {len(archivos)} | pendientes: {len(pendientes)}")

if pendientes:
    # _file_name no viene dentro del json del dlt; usamos metadata de UC
    raw = (spark.read.format("text").load(pendientes)
           .select(F.col("value"), F.col("_metadata.file_path").alias("_archivo")))
    j = lambda p: F.get_json_object("value", p)
    bm = raw.select(
        j("$.indicador").alias("indicador"),
        j("$.indicador_nombre").alias("indicador_nombre"),
        j("$.pais_iso3").alias("pais_iso3"),
        j("$.anio").cast("int").alias("anio"),
        j("$.valor").cast("double").alias("valor"),
        j("$.fuente").alias("fuente"),
        j("$._batch_id").alias("lote"),
        F.element_at(F.split(F.col("_archivo"), "/"), -1).alias("archivo"),
        j("$._ingested_at").cast("timestamp").alias("ingestado_en"),
        F.col("value").alias("raw")
    ).dropDuplicates(["indicador", "pais_iso3", "anio", "lote", "archivo"])

    bm.createOrReplaceTempView("bm_nuevos")
    spark.sql(f"""
      MERGE INTO {T_BM_BRONZE} t USING bm_nuevos s
      ON t.indicador <=> s.indicador AND t.pais_iso3 <=> s.pais_iso3
         AND t.anio <=> s.anio AND t.lote <=> s.lote AND t.archivo <=> s.archivo
      WHEN NOT MATCHED THEN INSERT *
    """)

    (bm.groupBy("archivo", "lote").count()
       .select("archivo", "lote", F.col("count").alias("filas"), F.current_timestamp().alias("procesado_en"))
       .write.mode("append").saveAsTable(t(BRONZE, "banco_mundial_archivos")))

print("bronze.banco_mundial filas:", spark.table(T_BM_BRONZE).count())

# COMMAND ----------
# ===== BANCO MUNDIAL: SILVER (última revisión válida por indicador/anio/país) =====
# Regla: valor numérico no nulo; conservar revisión más reciente (ingestado_en/lote/archivo).
spark.sql(f"""
CREATE TABLE IF NOT EXISTS {T_BM_SILVER} (
  indicador STRING,
  indicador_nombre STRING,
  pais_iso3 STRING,
  anio INT,
  valor DOUBLE,
  fuente STRING,
  lote STRING,
  archivo STRING,
  ingestado_en TIMESTAMP,
  actualizado_en TIMESTAMP
) USING DELTA
""")

bm_src = (spark.table(T_BM_BRONZE)
          .filter(F.col("indicador").isNotNull() & F.col("anio").isNotNull() & F.col("pais_iso3").isNotNull())
          .filter(F.col("valor").isNotNull()))

from pyspark.sql import Window
w = Window.partitionBy("indicador", "pais_iso3", "anio").orderBy(
    F.col("ingestado_en").desc_nulls_last(), F.col("lote").desc_nulls_last(), F.col("archivo").desc_nulls_last())
ult = (bm_src.withColumn("_rn", F.row_number().over(w)).filter(F.col("_rn") == 1).drop("_rn")
       .withColumn("actualizado_en", F.current_timestamp()))
ult.createOrReplaceTempView("bm_ult")

spark.sql(f"""
MERGE INTO {T_BM_SILVER} t USING bm_ult s
ON t.indicador = s.indicador AND t.pais_iso3 = s.pais_iso3 AND t.anio = s.anio
WHEN MATCHED AND (
  s.ingestado_en > t.ingestado_en OR
  (s.ingestado_en = t.ingestado_en AND COALESCE(s.lote,'') >= COALESCE(t.lote,''))
) THEN UPDATE SET *
WHEN NOT MATCHED THEN INSERT *
""")
print("silver.banco_mundial_indicadores filas:", spark.table(T_BM_SILVER).count())

# COMMAND ----------
# ===== METAS CSV -> SILVER (por mes/capítulo) =====
# Fuente oficial: fase1/datos/metas.csv (copiar a Volumes/bronze/metas_raw/metas.csv)
# Validación: unicidad mes+capítulo, mes no nulo, capítulo no nulo, meta > 0.
metas = (spark.read.option("header", True).csv(RUTA_METAS)
         .select(
             F.to_date(F.trim(F.col("mes"))).alias("mes"),
             F.trim(F.col("capitulo")).alias("capitulo"),
             F.col("meta_fob_usd").cast("decimal(18,2)").alias("meta_fob_usd"),
             F.lit(RUTA_METAS).alias("fuente_archivo"),
             F.current_timestamp().alias("cargado_en")
         ))

metas_valid = metas.filter(
    F.col("mes").isNotNull() & F.col("capitulo").isNotNull() &
    F.col("meta_fob_usd").isNotNull() & (F.col("meta_fob_usd") > 0)
)

# unicidad por mes/capítulo (si hay duplicados se quedan fuera y se reportan)
dup = (metas_valid.groupBy("mes", "capitulo").count().filter(F.col("count") > 1))
metas_ok = metas_valid.join(dup.select("mes", "capitulo"), ["mes", "capitulo"], "left_anti")

rech = (metas.join(metas_ok.select("mes","capitulo"), ["mes","capitulo"], "left_anti")
        .withColumn("motivo", F.when(F.col("mes").isNull() | F.col("capitulo").isNull(), F.lit("llave nula"))
                    .when(F.col("meta_fob_usd").isNull() | (F.col("meta_fob_usd") <= 0), F.lit("meta no positiva"))
                    .otherwise(F.lit("duplicado mes+capitulo"))))

(metas_ok.write.format("delta").mode("overwrite").option("overwriteSchema","true").saveAsTable(T_METAS))
(rech.write.format("delta").mode("overwrite").option("overwriteSchema","true").saveAsTable(T_METAS_Q))

print("silver.metas filas:", spark.table(T_METAS).count())
print("silver.metas_cuarentena filas:", spark.table(T_METAS_Q).count())
display(spark.table(T_METAS).orderBy("mes", "capitulo").limit(20))
