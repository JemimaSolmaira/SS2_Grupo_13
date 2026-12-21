# Databricks notebook source
# Databricks notebook source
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