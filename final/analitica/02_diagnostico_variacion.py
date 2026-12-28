# Databricks notebook source
# MAGIC %md
# MAGIC # Diagnóstico de FOB: precio, volumen, mezcla y tipo de cambio
# MAGIC Se comparan los dos meses completos más recientes con datos, excluyendo el mes corriente.
# MAGIC Volumen → mezcla → precio, con precio por capítulo y participación por peso.
# MAGIC El FOB sin peso válido, la cobertura de divisas y el redondeo GTQ se reconcilian explícitamente.
# COMMAND ----------
from pyspark.sql import functions as F
from decimal import Decimal
import re, json, math

dbutils.widgets.text("catalogo", "ss2_grupo13_dev")
C = dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?", C):
    raise ValueError(f"Catálogo no autorizado: {C}")
A = f"{C}.analitica"
G = f"{C}.gold"
S = f"{C}.semantica"
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {A}")

meses = spark.sql(f"""
SELECT mes, MEASURE(exportaciones_usd) AS fob
FROM {S}.mv_comercio_exterior
WHERE mes < TO_DATE(DATE_TRUNC('MONTH', FROM_UTC_TIMESTAMP(CURRENT_TIMESTAMP(), 'America/Guatemala')))
GROUP BY mes ORDER BY mes DESC LIMIT 2
""").collect()
assert len(meses) == 2, "Faltan dos meses completos"
m1, m0 = meses[0]["mes"], meses[1]["mes"]
assert (m1.year*12+m1.month)-(m0.year*12+m0.month) == 1, "Los meses disponibles no son consecutivos"
assert all(r["fob"] is not None for r in meses), "Faltan exportaciones en uno de los meses"

# COMMAND ----------
# Se consulta el detalle de Gold exclusivamente para la descomposición matemática.
# Se contrasta la suma de FOB con las metric views para impedir redefinir el indicador.
r = spark.sql(f"""
SELECT TRUNC(fecha_aceptacion,'MM') AS mes,
       COALESCE(INITCAP(TRIM(capitulo)), 'Sin capítulo') AS capitulo,
       SUM(valor_fob_usd) AS fob,
       SUM(CASE WHEN peso_neto_kg > 0 THEN peso_neto_kg ELSE 0 END) AS kg,
       SUM(CASE WHEN peso_neto_kg > 0 THEN valor_fob_usd ELSE 0 END) AS fob_peso,
       SUM(CASE WHEN peso_neto_kg > 0 THEN 0 ELSE valor_fob_usd END) AS fob_sin_peso,
       SUM(CASE WHEN tasa_cambio IS NOT NULL THEN valor_fob_usd ELSE 0 END) AS fob_con_tasa,
       SUM(CASE WHEN tasa_cambio IS NOT NULL THEN CAST(valor_fob_usd AS DOUBLE)*CAST(tasa_cambio AS DOUBLE) ELSE 0 END) AS gtq_sin_redondear,
       COALESCE(SUM(valor_fob_gtq),0) AS gtq
FROM {G}.v_lineas
WHERE tipo_operacion='Exportación' AND TRUNC(fecha_aceptacion,'MM') IN (DATE '{m0}', DATE '{m1}')
GROUP BY 1,2
""").collect()

cols = ["fob","kg","fob_peso","fob_sin_peso","fob_con_tasa","gtq_sin_redondear","gtq"]
data = {m0:{},m1:{}}
for f in r:
    data[f.mes][f.capitulo] = {c:float(f[c] or 0) for c in cols}

def total(m,k): return sum(x[k] for x in data[m].values())
def cerca(x,y): return abs(x-y) <= max(0.02, 1e-10*max(abs(x),abs(y)))
for fila in meses:
    assert cerca(total(fila.mes,"fob"), float(fila.fob)), "FOB del detalle no coincide con MV"

Q0,Q1 = total(m0,"kg"),total(m1,"kg")
assert Q0 > 0 and Q1 > 0, "No hay volumen positivo suficiente para descomponer"
ef_vol, ef_mix, ef_precio = 0.,0.,0.
capitulos = sorted(set(data[m0]) | set(data[m1]))
for c in capitulos:
    a,b = data[m0].get(c,{}),data[m1].get(c,{})
    q0,q1 = a.get("kg",0.),b.get("kg",0.)
    if q0 == 0 and q1 == 0:
        continue
    p0 = a["fob_peso"]/q0 if q0>0 else b["fob_peso"]/q1
    p1 = b["fob_peso"]/q1 if q1>0 else p0
    w0,w1 = q0/Q0,q1/Q1
    # Capítulos nuevos adoptan p0=p1: su aparición se atribuye a mezcla, no a un precio base inventado.
    ef_vol += (Q1-Q0)*w0*p0
    ef_mix += Q1*(w1-w0)*p0
    ef_precio += Q1*w1*(p1-p0)

ef_sin_peso = total(m1,"fob_sin_peso") - total(m0,"fob_sin_peso")
usd0,usd1 = total(m0,"fob"),total(m1,"fob")
delta_usd = usd1-usd0
assert cerca(ef_vol+ef_mix+ef_precio+ef_sin_peso,delta_usd), "Descomposición USD no reconcilia"

# COMMAND ----------
# GTQ usa tasa ponderada del FOB con tasa, sin redondeo de línea.
# Las diferencias por falta de tasa y por redondeo no se atribuyen falsamente al tipo de cambio.
U0,U1 = total(m0,"fob_con_tasa"),total(m1,"fob_con_tasa")
assert U0>0 and U1>0, "Falta FOB con tasa; no es posible separar el efecto cambiario"
T0,T1 = total(m0,"gtq_sin_redondear")/U0,total(m1,"gtq_sin_redondear")/U1
G0,G1 = total(m0,"gtq"),total(m1,"gtq")
ef_cobertura = ((U1-U0)-delta_usd)*T0
ef_tc = U1*(T1-T0)
ef_redondeo = (G1-U1*T1)-(G0-U0*T0)
efectos = [
    (1,"Volumen",ef_vol,ef_vol*T0,"Cambio de kg totales conservando mezcla y precios base."),
    (2,"Mezcla SAC",ef_mix,ef_mix*T0,"Cambio de participaciones en peso por capítulo a precios base."),
    (3,"Precio",ef_precio,ef_precio*T0,"Cambio de USD/kg con pesos y mezcla actuales."),
    (4,"FOB sin peso válido",ef_sin_peso,ef_sin_peso*T0,"Variación de FOB de líneas con peso nulo o no positivo."),
    (5,"Cobertura de tasa",0.,ef_cobertura,"Ajuste por cambio en FOB con tipo de cambio disponible."),
    (6,"Tipo de cambio",0.,ef_tc,"Cambio de tasa ponderada GTQ/USD sobre FOB actual con tasa."),
    (7,"Redondeo GTQ",0.,ef_redondeo,"Variación del ajuste por redondeo a dos decimales por línea."),
]
assert cerca(sum(e[3] for e in efectos), G1-G0), "Descomposición GTQ no reconcilia"
mv_gtq = spark.sql(f"""SELECT mes, MEASURE(exportaciones_gtq) AS total_gtq
FROM {S}.mv_comercio_exterior WHERE mes IN (DATE '{m0}',DATE '{m1}') GROUP BY mes""").collect()
for x in mv_gtq:
    assert x.total_gtq is not None and cerca(total(x.mes,"gtq"),float(x.total_gtq)), "GTQ no coincide con MV"

rows = [(m0,m1,orden,efecto,usd,gtq,detalle,usd0,usd1,G0,G1,Q0,Q1,T0,T1)
        for orden,efecto,usd,gtq,detalle in efectos]
schema = """mes_base date, mes_actual date, orden int, efecto string, efecto_usd double,
efecto_gtq double, metodo string, fob_base_usd double, fob_actual_usd double,
fob_base_gtq double, fob_actual_gtq double, kg_base double, kg_actual double,
tipo_cambio_base double, tipo_cambio_actual double"""
out = spark.createDataFrame(rows,schema).withColumn("actualizado_en",F.current_timestamp())
out.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(f"{A}.diag_variacion_fob")
out.select("orden","efecto","efecto_usd","efecto_gtq").orderBy("orden").show(truncate=False)
print("FOB base",usd0,"FOB actual",usd1,"delta USD",delta_usd,"delta GTQ",G1-G0)
dbutils.notebook.exit(json.dumps({"estado":"ok","mes_base":str(m0),"mes_actual":str(m1),
 "fob_base_usd":usd0,"fob_actual_usd":usd1,"variacion_usd":delta_usd,
 "variacion_gtq":G1-G0,"efectos":[{"efecto":x[1],"usd":x[2],"gtq":x[3]} for x in efectos]},ensure_ascii=False))
