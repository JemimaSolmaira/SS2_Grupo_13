# Databricks notebook source
# MAGIC %md
# MAGIC # Materializaciones BI
# MAGIC Cada resultado se obtiene con MEASURE() de una metric view; no redefine indicadores.
# MAGIC Se conservan los granos y se evita unir metas por capítulo a detalles de líneas.
# COMMAND ----------
import re,json
dbutils.widgets.text("catalogo","ss2_grupo13_dev")
C=dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?",C):
    raise ValueError(f"Catálogo no autorizado: {C}")
S=f"{C}.semantica"
G=f"{C}.gold"

def crear(tabla,vista,dimensiones,medidas):
    campos=", ".join(dimensiones+[f"MEASURE({m}) AS {m}" for m in medidas])
    spark.sql(f"""CREATE OR REPLACE TABLE {G}.{tabla} USING DELTA AS
      SELECT {campos} FROM {S}.{vista} GROUP BY {', '.join(dimensiones)}""")
    print(f"Creada: {G}.{tabla}")

comercio=["exportaciones_usd","importaciones_usd","balanza_usd","exportaciones_gtq",
          "importaciones_gtq","balanza_gtq","lineas_sin_tasa","peso_exportado_kg",
          "fob_peso_valido_usd","precio_usd_kg","declaraciones"]
metas=["real_fob_usd","meta_fob_usd","real_con_meta_usd","meta_positiva_usd",
       "cumplimiento_pct","brecha_meta_usd","fob_sin_meta_usd"]
crear("bi_comercio_mensual","mv_comercio_exterior",["mes"],comercio)
crear("bi_meta_mensual","mv_meta_exportaciones",["mes"],metas)
crear("bi_meta_sac","mv_meta_exportaciones",["mes","capitulo"],metas)
crear("bi_fob_capitulo_mes","mv_comercio_exterior",["mes","capitulo"],comercio[:-1])
crear("bi_fob_segmento_mes","mv_comercio_exterior",
      ["mes","capitulo","pais_id","aduana_id","medio_transporte"],comercio[:-2])
# Los indicadores no aditivos (precio, cumplimiento, conteo distinto) no se suman entre segmentos.
tablas=["bi_comercio_mensual","bi_meta_mensual","bi_meta_sac","bi_fob_capitulo_mes","bi_fob_segmento_mes"]
dbutils.notebook.exit(json.dumps({"estado":"ok","tablas":tablas}))
