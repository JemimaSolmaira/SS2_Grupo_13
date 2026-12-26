# Databricks notebook source
# MAGIC %md
# MAGIC # Contrato de relevo con el integrante 2 (tarea del Job)
# MAGIC El integrante 1 deja el Job con silver, gold, marts, gobierno y operación reales. Las tareas de capa semántica y
# MAGIC analítica las agrega el integrante 2. Mientras tanto, esta tarea **no crea ni simula datos**: revisa qué salidas del
# MAGIC contrato (`final/docs/contratos_tareas.md`) ya existen en el catálogo y lo informa en la salida de la tarea.
# MAGIC
# MAGIC Sí falla si falta algo que el integrante 1 garantiza como entrada del integrante 2 (gold y metas).

# COMMAND ----------
dbutils.widgets.text("catalogo", "ss2_grupo13")
C = dbutils.widgets.get("catalogo")
import json

# Entradas que el integrante 1 entrega (obligatorias).
ENTRADAS = ["gold.v_lineas", "gold.comercio_mensual", "gold.avance_meta_sac", "gold.cambios_dua", "gold.frescura",
            "silver.pais", "silver.aduana", "silver.declaracion_empresa"]
# Salidas que agrega el integrante 2 (se informan, no se exigen todavía).
SALIDAS = ["semantica.mv_comercio_exterior", "semantica.mv_meta_exportaciones", "semantica.mv_cambios_dua",
           "semantica.mv_frescura", "analitica.descriptiva_kpi", "analitica.diag_variacion_fob",
           "analitica.diag_pareto", "analitica.anomalias", "analitica.serie_diaria_control", "analitica.pronostico",
           "analitica.backtest_pronostico"]

def existe(nombre):
    return spark.catalog.tableExists(f"{C}.{nombre}")

faltan_entradas = [t for t in ENTRADAS if not existe(t)]
if faltan_entradas:
    raise Exception(f"Faltan entradas del contrato (responsabilidad del integrante 1): {faltan_entradas}")

estado = {t: ("presente" if existe(t) else "pendiente_integrante2") for t in SALIDAS}
pendientes = [t for t, e in estado.items() if e != "presente"]
dbutils.notebook.exit(json.dumps({"entradas": "completas", "salidas": estado, "pendientes": len(pendientes)}))
