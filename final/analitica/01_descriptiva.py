# Databricks notebook source
# MAGIC %md
# MAGIC # Analítica descriptiva
# MAGIC Una fila por periodo, KPI y segmento. Los valores provienen de MEASURE() de las metric views.
# MAGIC Las metas solo se usan cuando existen y son comparables; periodos abiertos no se evalúan como cerrados.
# COMMAND ----------
from pyspark.sql import functions as F
from functools import reduce
import re, json

dbutils.widgets.text("catalogo", "ss2_grupo13_dev")
C = dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?", C):
    raise ValueError(f"Catálogo no autorizado: {C}")
S = f"{C}.semantica"
A = f"{C}.analitica"
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {A}")

mes_actual = spark.sql("""
SELECT TO_DATE(DATE_TRUNC('MONTH', FROM_UTC_TIMESTAMP(CURRENT_TIMESTAMP(), 'America/Guatemala'))) AS mes
""").first()["mes"]

# COMMAND ----------
def extraer(vista, expresion_periodo, medidas, segmentos=None):
    segmentos = segmentos or []
    dimensiones = [expresion_periodo] + segmentos
    columnas = [f"{expresion_periodo} AS periodo"] + segmentos + [f"MEASURE({k}) AS {k}" for k in medidas]
    return spark.sql(f"SELECT {', '.join(columnas)} FROM {S}.{vista} GROUP BY {', '.join(dimensiones)}")

def largo(df, vista, medidas, grano="MENSUAL", dimension=None, valor_segmento=None, metas=None):
    metas = metas or {}
    estructuras = []
    for k in medidas:
        objetivo = metas.get(k, F.lit(None))
        estructuras.append(F.struct(F.lit(k).alias("kpi"), F.col(k).cast("double").alias("valor"),
                                     objetivo.cast("double").alias("meta")))
    return (df.select(F.col("periodo").cast("date").alias("periodo"),
                      F.lit(grano).alias("grano"), F.lit(vista).alias("vista"),
                      F.lit(dimension or "Total").alias("dimension"),
                      (valor_segmento if valor_segmento is not None else F.lit("Total")).alias("segmento"),
                      F.explode(F.array(*estructuras)).alias("dato"))
              .select("periodo", "grano", "vista", "dimension", "segmento", "dato.*"))

comercio = ["exportaciones_usd", "importaciones_usd", "balanza_usd", "exportaciones_gtq", "importaciones_gtq",
            "balanza_gtq", "lineas_sin_tasa", "peso_exportado_kg", "fob_peso_valido_usd", "precio_usd_kg",
            "declaraciones", "exportaciones_acumuladas_usd"]
meta = ["real_fob_usd", "meta_fob_usd", "real_con_meta_usd", "meta_positiva_usd",
        "cumplimiento_pct", "brecha_meta_usd", "fob_sin_meta_usd"]
cambios = ["dua_anuladas", "rectificaciones", "fob_rectificado_neto_usd", "fob_rectificado_abs_usd"]
frescura = ["eventos_cdc", "lotes", "latencia_promedio_seg", "latencia_max_seg"]
tamano = ["exportaciones_usd", "declaraciones", "lineas"]
contexto = ["exportaciones_fob_usd", "importaciones_fob_usd", "bm_exportaciones_pct_pib",
            "bm_pib_crecimiento_pct", "bm_inflacion_pct"]

comercio_base = [k for k in comercio if k != "exportaciones_acumuladas_usd"]
d_com = extraer("mv_comercio_exterior", "mes", comercio_base)

ventana = spark.sql(f"""
SELECT mes, MEASURE(exportaciones_acumuladas_usd) AS exportaciones_acumuladas_usd
FROM {S}.mv_comercio_exterior
GROUP BY mes
""")

d_ventana = spark.createDataFrame(
    ventana.collect(), ventana.schema
).withColumnRenamed("mes", "periodo")

d_com = d_com.join(d_ventana, "periodo", "left")
d_meta = extraer("mv_meta_exportaciones", "mes", meta)
d_com = d_com.join(d_meta.select("periodo", "meta_positiva_usd", "real_fob_usd", "real_con_meta_usd"),
                   "periodo", "left")
# El total FOB solo se compara contra la meta cuando todo el FOB real pertenece a capítulos con meta válida.
meta_total = F.when((F.col("meta_positiva_usd") > 0) &
                    (F.abs(F.col("real_fob_usd") - F.col("real_con_meta_usd")) <= 0.01),
                    F.col("meta_positiva_usd"))
d_meta = d_meta.join(d_com.select("periodo").distinct(), "periodo", "inner")
meta_comp = F.when(F.col("meta_positiva_usd") > 0, F.col("meta_positiva_usd"))
partes = [
    largo(d_com, "mv_comercio_exterior", comercio, metas={"exportaciones_usd": meta_total}),
    largo(d_meta, "mv_meta_exportaciones", meta, metas={
        "real_fob_usd": meta_total, "real_con_meta_usd": meta_comp,
        "cumplimiento_pct": F.when(F.col("meta_positiva_usd") > 0, F.lit(100.0)),
        "brecha_meta_usd": F.when(F.col("meta_positiva_usd") > 0, F.lit(0.0))}),
    largo(extraer("mv_cambios_dua", "TRUNC(fecha_evento,'MM')", cambios), "mv_cambios_dua", cambios),
    largo(extraer("mv_frescura", "TRUNC(fecha_llegada,'MM')", frescura), "mv_frescura", frescura,
          metas={"latencia_max_seg": F.lit(2700.0)}),
    largo(extraer("mv_exportaciones_tamano", "mes", tamano, ["tamano_empresa", "origen_tamano"]),
          "mv_exportaciones_tamano", tamano, dimension="Tamaño y origen",
          valor_segmento=F.concat_ws(" | ", F.coalesce(F.col("tamano_empresa"), F.lit("Sin tamaño")),
                                      F.coalesce(F.col("origen_tamano"), F.lit("Sin origen")))),
    largo(extraer("mv_contexto_anual", "MAKE_DATE(anio,1,1)", contexto), "mv_contexto_anual", contexto,
          grano="ANUAL"),
]
d = reduce(lambda a,b: a.unionByName(b), partes).filter(F.col("periodo") <= F.lit(mes_actual))
d = d.withColumn("periodo_cerrado", F.when(F.col("grano") == "ANUAL",
                      F.year("periodo") < F.year(F.lit(mes_actual))).otherwise(F.col("periodo") < F.lit(mes_actual)))

# COMMAND ----------
# Uniones por periodo CALENDARIO, no por fila anterior: los huecos se conservan como nulos.
keys = ["grano", "vista", "dimension", "segmento", "kpi"]
base = d.withColumn("periodo_anterior", F.when(F.col("grano") == "ANUAL", F.add_months("periodo", -12))
                                              .otherwise(F.add_months("periodo", -1)))
base = base.withColumn("periodo_anio_anterior", F.add_months("periodo", -12))

for periodo_col, resultado_col in [("periodo_anterior", "valor_anterior"),
                                  ("periodo_anio_anterior", "valor_anio_anterior")]:
    ref = d.select(*keys, F.col("periodo").alias(periodo_col), F.col("valor").alias(resultado_col))
    base = base.join(ref, keys + [periodo_col], "left")

def variacion(v, r):
    return F.when(F.col(r).isNotNull() & (F.col(r) != 0),
                  F.lit(100.0) * (F.col(v) - F.col(r)) / F.abs(F.col(r)))

base = (base.withColumn("brecha_meta", F.col("valor") - F.col("meta"))
            .withColumn("variacion_meta_pct", variacion("valor","meta"))
            .withColumn("variacion_anterior_pct", variacion("valor","valor_anterior"))
            .withColumn("variacion_anual_pct", variacion("valor","valor_anio_anterior"))
            .withColumn("estado_meta",
               F.when(F.col("meta").isNull() | F.col("valor").isNull(), "SIN_EVALUACION")
                .when(F.col("kpi") == "latencia_max_seg",
                      F.when(F.col("valor") <= F.col("meta"), "VERDE").otherwise("ROJO"))
                .when(~F.col("periodo_cerrado"), "PERIODO_ABIERTO")
                .when(F.col("kpi") == "brecha_meta_usd",
                      F.when(F.col("valor") >= 0, "VERDE").otherwise("ROJO"))
                .when(F.col("meta") <= 0, "SIN_EVALUACION")
                .when(F.col("valor") >= F.col("meta"), "VERDE")
                .when(F.col("valor") >= 0.9 * F.col("meta"), "AMARILLO")
                .otherwise("ROJO"))
            .withColumn("actualizado_en", F.current_timestamp()))

destino = f"{A}.descriptiva_kpi"
base.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(destino)
res = spark.table(destino)
duplicados = res.groupBy("periodo", *keys).count().filter("count > 1").limit(1).count()
assert duplicados == 0, "Descriptiva contiene claves duplicadas"
print("Filas descriptivas:", res.count())
res.filter((F.col("vista") == "mv_meta_exportaciones") &
           (F.col("kpi") == "cumplimiento_pct")).select(
    "periodo","valor","meta","valor_anterior","valor_anio_anterior","estado_meta").orderBy(F.desc("periodo")).show(5)
dbutils.notebook.exit(json.dumps({"estado":"ok","tabla":destino,"filas":res.count()}, default=str))
