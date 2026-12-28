# Databricks notebook source
# MAGIC %md
# MAGIC # Calidad de las salidas analíticas
# MAGIC Falla antes de refrescar tableros si no se reconcilian los resultados o faltan salidas.
# COMMAND ----------
import re,json
from pyspark.sql import functions as F
dbutils.widgets.text("catalogo","ss2_grupo13_dev")
C=dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?",C):
    raise ValueError(f"Catálogo no autorizado: {C}")
A=f"{C}.analitica"
G=f"{C}.gold"
controles=[]
def check(nombre,sql,detalle):
    valor=spark.sql(sql).first()[0]
    controles.append((nombre,bool(valor),detalle))
    print("OK" if valor else "FALLA",nombre)

check("descriptiva sin duplicados",f"""SELECT COUNT(*)=0 FROM (
 SELECT periodo,grano,vista,dimension,segmento,kpi FROM {A}.descriptiva_kpi
 GROUP BY ALL HAVING COUNT(*)>1)""","Clave natural de KPI")
check("descriptiva poblada",f"SELECT COUNT(*)>0 FROM {A}.descriptiva_kpi","Resultado no vacío")
check("diagnostico reconcilia USD y GTQ",f"""SELECT
 COUNT(*)=7 AND ABS(SUM(efecto_usd)-(MAX(fob_actual_usd)-MAX(fob_base_usd)))<0.05
 AND ABS(SUM(efecto_gtq)-(MAX(fob_actual_gtq)-MAX(fob_base_gtq)))<0.05
 FROM {A}.diag_variacion_fob""","Siete efectos, tolerancia de 5 centavos")
check("pareto reconcilia",f"""SELECT ABS(
 (SELECT SUM(variacion_usd) FROM {A}.diag_pareto) -
 (SELECT SUM(efecto_usd) FROM {A}.diag_variacion_fob)) < 0.05""","Variación por país frente al puente FOB")
check("serie diaria sin duplicados",f"""SELECT COUNT(*)>0 AND COUNT(*)=COUNT(DISTINCT fecha,serie)
 FROM {A}.serie_diaria_control""","Una fila por fecha y serie")
check("anomalias coherentes",f"""SELECT
 (SELECT COUNT(*) FROM {A}.anomalias) =
 (SELECT COUNT(*) FROM {A}.serie_diaria_control WHERE es_anomalia)
 AND (SELECT COUNT(*) FROM {A}.anomalias WHERE severidad NOT IN ('ALTA','MEDIA') OR observado IS NULL)=0""",
 "Anomalías son subconjunto de la serie; cero anomalías es válido")
check("pronostico cardinalidad",f"""SELECT COUNT(*)=15 AND COUNT(DISTINCT capitulo)=5 AND COUNT(DISTINCT mes)=3
 AND COUNT(*)=COUNT(DISTINCT capitulo,mes) FROM {A}.pronostico""","Cinco capítulos por tres meses")
check("pronostico intervalos",f"""SELECT COUNT(*)=0 FROM {A}.pronostico
 WHERE valor_pronosticado IS NULL OR limite_inferior IS NULL OR limite_superior IS NULL
 OR limite_inferior<0 OR limite_inferior>valor_pronosticado OR valor_pronosticado>limite_superior
 OR n_residuos_calibracion<5""","Límites ordenados y calibración suficiente")
check("modelo supera baseline",f"""SELECT COUNT(*)=0 FROM {A}.pronostico
 WHERE modelo='holt_amortiguado' AND (wape_modelo_pct IS NULL OR wape_baseline_pct IS NULL
 OR wape_modelo_pct>=wape_baseline_pct)""","Holt solo se selecciona si reduce WAPE")
check("backtest completo",f"""SELECT COUNT(*)=10*(SELECT MAX(horizonte_meses) FROM {A}.pronostico)
 AND COUNT(DISTINCT capitulo)=5 AND COUNT(DISTINCT modelo)=2
 AND COUNT(*)=COUNT(DISTINCT capitulo,mes,modelo)
 FROM {A}.backtest_pronostico""","Cinco capítulos, dos modelos, H pasos")
check("BI FOB mensual consistente",f"""SELECT COUNT(*)=0 FROM {G}.bi_comercio_mensual a
 FULL OUTER JOIN {G}.comercio_mensual b ON a.mes=b.mes
 WHERE a.mes IS NULL OR b.mes IS NULL OR (a.exportaciones_usd IS NULL) <> (b.exportaciones_usd IS NULL) OR ABS(a.exportaciones_usd-b.exportaciones_usd)>0.01
 OR (a.importaciones_usd IS NULL) <> (b.importaciones_usd IS NULL) OR ABS(a.importaciones_usd-b.importaciones_usd)>0.01""","Materialización vs Gold")
check("BI meta SAC consistente",f"""SELECT COUNT(*)=0 FROM {G}.bi_meta_sac a
 FULL OUTER JOIN {G}.avance_meta_sac b ON a.mes=b.mes AND a.capitulo <=> b.capitulo
 WHERE a.mes IS NULL OR b.mes IS NULL OR (a.real_fob_usd IS NULL) <> (b.real_fob_usd IS NULL) OR ABS(a.real_fob_usd-b.real_fob_usd)>0.01
 OR (a.meta_fob_usd IS NULL) <> (b.meta_fob_usd IS NULL) OR ABS(a.meta_fob_usd-b.meta_fob_usd)>0.01""","Meta por mes y capítulo")
df=spark.createDataFrame(controles,"prueba string, coincide boolean, detalle string").withColumn("validado_en",F.current_timestamp())
df.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(f"{A}.control_calidad")
fallas=[x[0] for x in controles if not x[1]]
assert not fallas,f"Validación analítica fallida: {fallas}"
dbutils.notebook.exit(json.dumps({"estado":"ok","controles":len(controles)}))
