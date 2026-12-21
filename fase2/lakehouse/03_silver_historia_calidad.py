# Databricks notebook source
# MAGIC %run ./00_config

# COMMAND ----------
from pyspark.sql import functions as F, Window

T_EV = t(BRONZE, "cdc_eventos_validos")      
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

# COMMAND ----------
spark.sql(f"""
CREATE OR REPLACE VIEW {t(SILVER, 'declaracion_empresa')} AS
WITH d AS (
  SELECT id AS declaracion_id, empresa_id, fecha_aceptacion, tipo_operacion, is_deleted,
    CASE WHEN fecha_aceptacion = to_date(from_utc_timestamp(creado_en, 'America/Guatemala'))
         THEN creado_en
         ELSE to_utc_timestamp(
                to_timestamp(concat(CAST(fecha_aceptacion AS STRING), ' 23:59:59.999999')),
                'America/Guatemala')
    END AS instante
  FROM {t(SILVER, 'declaracion')}
)
SELECT d.declaracion_id, d.empresa_id, d.fecha_aceptacion, d.tipo_operacion, d.is_deleted,
       d.instante, h.tamano AS tamano_vigente,
       CASE WHEN h.tamano IS NULL THEN 'desconocido'
            WHEN h.es_baseline THEN 'baseline_aproximado'
            ELSE 'cdc' END AS origen_tamano
FROM d
LEFT JOIN {t(SILVER, 'empresa_historia')} h
  ON h.empresa_id = d.empresa_id
 AND d.instante >= h.vigente_desde
 AND (h.vigente_hasta IS NULL OR d.instante < h.vigente_hasta)
""")