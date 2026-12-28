# Databricks notebook source
# MAGIC %md
# MAGIC # Control de consistencia Gold → metric views
# MAGIC Falla si las claves o los valores no coinciden con Gold. El periodo de referencia
# MAGIC es noviembre de 2026: mes completo del contrato inicial; los datos pueden cambiar por CDC.
# COMMAND ----------
import json
import re
from decimal import Decimal

dbutils.widgets.text("catalogo", "ss2_grupo13_dev")
C = dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?", C):
    raise ValueError(f"Catálogo no autorizado: {C}")

G = f"{C}.gold"
S = f"{C}.semantica"
fallas = []
controles = []

def iguales(x, y, tol):
    if x is None or y is None:
        return x is None and y is None
    return abs(Decimal(str(x)) - Decimal(str(y))) <= Decimal(str(tol))

def comparar(nombre, esperado, real, claves, tolerancias):
    def indexar(sql):
        resultado = {}
        for fila in spark.sql(sql).collect():
            valores = fila.asDict()
            clave = tuple(valores[k] for k in claves)
            if clave in resultado:
                raise AssertionError(f"{nombre}: clave duplicada {clave}")
            resultado[clave] = valores
        return resultado
    a, b = indexar(esperado), indexar(real)
    errores = []
    if not a:
        errores.append("Gold no tiene registros para el control")
    if set(a) != set(b):
        errores.append(f"Claves diferentes (solo gold={len(set(a)-set(b))}, solo MV={len(set(b)-set(a))})")
    for k in a.keys() & b.keys():
        for campo, tol in tolerancias.items():
            if not iguales(a[k][campo], b[k][campo], tol):
                errores.append(f"{k} {campo}: gold={a[k][campo]} metric_view={b[k][campo]}")
    controles.append({"control": nombre, "filas_gold": len(a), "filas_mv": len(b), "ok": not errores})
    print(("OK: " if not errores else "FALLA: ") + nombre, len(a), len(b))
    fallas.extend(f"{nombre}: {e}" for e in errores[:10])

def medidas(campos):
    return ", ".join(f"MEASURE({c}) AS {c}" for c in campos)

# COMMAND ----------
kpi_comercio = ["exportaciones_usd", "importaciones_usd", "balanza_usd",
                "exportaciones_gtq", "importaciones_gtq", "balanza_gtq", "lineas_sin_tasa"]
comparar("comercio mensual", f"SELECT mes, {', '.join(kpi_comercio)} FROM {G}.comercio_mensual",
         f"SELECT mes, {medidas(kpi_comercio)} FROM {S}.mv_comercio_exterior GROUP BY mes",
         ["mes"], {k: 0 if k == "lineas_sin_tasa" else 0.01 for k in kpi_comercio})

kpi_meta = ["real_fob_usd", "meta_fob_usd", "cumplimiento_pct"]
comparar("FOB y meta por capítulo y mes",
         f"SELECT mes, capitulo, {', '.join(kpi_meta)} FROM {G}.avance_meta_sac",
         f"SELECT mes, capitulo, {medidas(kpi_meta)} FROM {S}.mv_meta_exportaciones GROUP BY mes, capitulo",
         ["mes", "capitulo"], {k: 0.01 for k in kpi_meta})

kpi_cambios = ["dua_anuladas", "rectificaciones", "fob_rectificado_neto_usd", "fob_rectificado_abs_usd"]
comparar("cambios DUA por día",
         f"SELECT fecha_evento, {', '.join(kpi_cambios)} FROM {G}.cambios_dua",
         f"SELECT fecha_evento, {medidas(kpi_cambios)} FROM {S}.mv_cambios_dua GROUP BY fecha_evento",
         ["fecha_evento"], {k: 0.01 if k.startswith("fob") else 0 for k in kpi_cambios})

comparar("frescura por lote",
         f"""SELECT lote, SUM(eventos_cdc) AS eventos_cdc, COUNT(*) AS lotes,
            AVG(latencia_seg) AS latencia_promedio_seg, MAX(latencia_seg) AS latencia_max_seg
            FROM {G}.frescura GROUP BY lote""",
         f"SELECT lote, {medidas(['eventos_cdc', 'lotes', 'latencia_promedio_seg', 'latencia_max_seg'])} FROM {S}.mv_frescura GROUP BY lote",
         ["lote"], {"eventos_cdc": 0, "lotes": 0, "latencia_promedio_seg": 0.000001, "latencia_max_seg": 0.000001})

kpi_tamano = ["exportaciones_usd", "declaraciones", "lineas"]
comparar("exportaciones por tamaño histórico",
         f"SELECT mes, tamano_empresa, origen_tamano, {', '.join(kpi_tamano)} FROM {G}.exportaciones_tamano",
         f"""SELECT mes, tamano_empresa, origen_tamano, {medidas(kpi_tamano)}
             FROM {S}.mv_exportaciones_tamano GROUP BY mes, tamano_empresa, origen_tamano""",
         ["mes", "tamano_empresa", "origen_tamano"],
         {"exportaciones_usd": 0.01, "declaraciones": 0, "lineas": 0})

kpi_contexto = ["exportaciones_fob_usd", "importaciones_fob_usd", "bm_exportaciones_pct_pib",
                "bm_pib_crecimiento_pct", "bm_inflacion_pct"]
comparar("contexto anual",
         f"SELECT anio, {', '.join(kpi_contexto)} FROM {G}.comercio_contexto_anual",
         f"SELECT anio, {medidas(kpi_contexto)} FROM {S}.mv_contexto_anual GROUP BY anio",
         ["anio"], {k: 0.000001 if k.startswith("bm_") else 0.01 for k in kpi_contexto})

# COMMAND ----------
# La ventana acumulada se compara mes a mes con la suma corrida de Gold.
comparar("ventana acumulada FOB", f"""SELECT mes,
    SUM(exportaciones_usd) OVER (ORDER BY mes ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
    AS exportaciones_acumuladas_usd FROM {G}.comercio_mensual""",
    f"""SELECT mes, MEASURE(exportaciones_acumuladas_usd) AS exportaciones_acumuladas_usd
        FROM {S}.mv_comercio_exterior GROUP BY mes""",
    ["mes"], {"exportaciones_acumuladas_usd": 0.01})

# Tres valores de referencia para Power BI, self-service y Genie (no son números simulados).
referencia = spark.sql(f"""
SELECT mes, {medidas(kpi_comercio[:3])}
FROM {S}.mv_comercio_exterior
WHERE mes = DATE '2026-11-01' GROUP BY mes
""").collect()
if len(referencia) != 1 or any(referencia[0][k] is None for k in kpi_comercio[:3]):
    fallas.append("No existen los tres KPI de referencia de noviembre de 2026")
else:
    print("REFERENCIA_NOVIEMBRE:", json.dumps(referencia[0].asDict(), default=str, ensure_ascii=False))

if fallas:
    raise AssertionError("Fallaron controles semánticos:\n" + "\n".join(fallas))
dbutils.notebook.exit(json.dumps({"estado": "ok", "controles": controles,
    "referencia_noviembre": referencia[0].asDict()}, default=str, ensure_ascii=False))
