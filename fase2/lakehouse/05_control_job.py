# Databricks notebook source
# MAGIC %run ./00_config

# COMMAND ----------
import json
fallas = []
def chk(nombre, ok):
    print(("OK   " if ok else "FALLA"), nombre)
    if not ok: fallas.append(nombre)

q = lambda s: spark.sql(s).collect()[0][0]

for tb in ["comercio_diario", "comercio_mensual", "avance_meta_sac", "cambios_dua",
           "exportaciones_tamano", "comercio_contexto_anual", "frescura"]:
    chk(f"gold.{tb} poblada", q(f"SELECT count(*) FROM gold.{tb}") > 0)

chk("FOB gold = silver", q("""SELECT abs((SELECT sum(exportaciones_usd + importaciones_usd) FROM gold.comercio_mensual)
      - (SELECT sum(valor_fob_usd) FROM gold.v_lineas)) < 0.01"""))
chk("historia sin traslapes", q("""SELECT count(*) = 0 FROM silver.empresa_historia a JOIN silver.empresa_historia b
      ON a.empresa_id=b.empresa_id AND a.vigente_desde < b.vigente_desde
      AND coalesce(a.vigente_hasta, TIMESTAMP '9999-12-31') > b.vigente_desde"""))
chk("una version actual por empresa", q("""SELECT count(*) = 0 FROM (SELECT empresa_id FROM silver.empresa_historia
      WHERE es_actual GROUP BY empresa_id HAVING count(*) > 1)"""))
chk("metas = 104", q("SELECT count(*) FROM silver.metas") == 104)
chk("banco mundial en gold", q("SELECT count(*) FROM gold.comercio_contexto_anual WHERE bm_exportaciones_pct_pib IS NOT NULL") > 0)

if fallas:
    raise Exception("Control del Job fallo: " + "; ".join(fallas))

res = spark.sql("""SELECT lote, latencia_seg, llegada_gold FROM gold.frescura
                   ORDER BY llegada_gold DESC LIMIT 1""").collect()
salida = {"estado": "OK",
          "ultimo_lote": res[0].lote if res else None,
          "latencia_seg": res[0].latencia_seg if res else None,
          "rechazados": q("SELECT count(*) FROM silver.cuarentena_eventos")}
dbutils.notebook.exit(json.dumps(salida))