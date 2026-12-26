# Databricks notebook source
# Databricks notebook source
# El Job del bundle pasa el catálogo como parámetro (dev y prod usan catálogos distintos).
try:
    dbutils.widgets.text("catalogo", "ss2_grupo13")
    CATALOGO = dbutils.widgets.get("catalogo")
except Exception:
    CATALOGO = "ss2_grupo13"
BRONZE, SILVER, GOLD = "bronze", "silver", "gold"
VOLUMEN_CDC = f"/Volumes/{CATALOGO}/{BRONZE}/cdc_raw"
VOLUMEN_API = f"/Volumes/{CATALOGO}/{BRONZE}/api_raw"

# tabla -> columna llave
TABLAS = {
    "aduana": "id", "declaracion": "id", "declaracion_linea": "id",
    "departamento": "id", "empresa": "id", "municipio": "id",
    "pais": "id", "producto_sac": "id", "tipo_cambio": "fecha",
}

spark.sql(f"USE CATALOG {CATALOGO}")
for esq in (BRONZE, SILVER, GOLD):
    spark.sql(f"CREATE SCHEMA IF NOT EXISTS {CATALOGO}.{esq}")

def t(esquema, tabla):
    return f"{CATALOGO}.{esquema}.{tabla}"

# COMMAND ----------
TS = {"creado_en": "timestamp", "actualizado_en": "timestamp"}
ESQUEMAS = {
 "aduana": {"id":"int","codigo":"string","nombre":"string","tipo":"string","departamento_id":"int"},
 "departamento": {"id":"int","codigo":"string","nombre":"string","region":"string"},
 "municipio": {"id":"int","codigo":"string","nombre":"string","departamento_id":"int"},
 "pais": {"id":"int","codigo_iso":"string","nombre":"string","region":"string","acuerdo_comercial":"string"},
 "producto_sac": {"id":"int","codigo_sac":"string","descripcion":"string","capitulo":"string","seccion":"string"},
 "empresa": {"id":"int","codigo":"string","razon_social":"string","municipio_id":"int","tamano":"string","sector":"string"},
 "tipo_cambio": {"fecha":"date","tasa_referencia":"decimal(8,5)"},
 "declaracion": {"id":"int","numero_dua":"string","fecha_aceptacion":"date","tipo_operacion":"string",
                 "empresa_id":"int","aduana_id":"int","pais_id":"int","regimen":"string",
                 "medio_transporte":"string","estado":"string"},
 "declaracion_linea": {"id":"int","declaracion_id":"int","numero_linea":"smallint","producto_id":"int",
                 "peso_neto_kg":"decimal(14,2)","unidad":"string","valor_fob_usd":"decimal(16,2)",
                 "flete_usd":"decimal(14,2)","seguro_usd":"decimal(14,2)"},
}
for _t in ESQUEMAS.values():
    _t.update(TS)