# Databricks notebook source
# MAGIC %md
# MAGIC # Pronóstico trimestral FOB por capítulos SAC
# MAGIC Selección de los cinco capítulos por FOB de los últimos 12 meses de entrenamiento.
# MAGIC Baseline estacional ingenua versus Holt amortiguado (statsmodels).
# MAGIC Backtest de un origen con los últimos H meses reservados; intervalos por errores históricos.
# COMMAND ----------
import re, json, math, warnings
import numpy as np
import pandas as pd
from pyspark.sql import functions as F

try:
    from statsmodels.tsa.holtwinters import ExponentialSmoothing
except ImportError as e:
    raise ImportError("Se requiere statsmodels para comparar el modelo con la línea base.") from e

dbutils.widgets.text("catalogo", "ss2_grupo13_dev")
C = dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?", C):
    raise ValueError(f"Catálogo no autorizado: {C}")
S = f"{C}.semantica"
A = f"{C}.analitica"
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {A}")

BASE = "ingenua_estacional"
MODELO = "holt_amortiguado"
NIVEL = 0.90
MIN_HISTORIA = 12
MIN_RESIDUOS = 5

# COMMAND ----------
# Determinar el próximo trimestre calendario, no incluir el mes corriente en el entrenamiento.
hoy = spark.sql("""SELECT TO_DATE(FROM_UTC_TIMESTAMP(CURRENT_TIMESTAMP(), 'America/Guatemala')) AS hoy""").first().hoy
mes_corriente = pd.Period(hoy, freq="M")
trimestre_siguiente = pd.Period(hoy, freq="Q") + 1
meses_objetivo = pd.period_range(trimestre_siguiente.start_time, periods=3, freq="M")

historia = spark.sql(f"""
SELECT mes, capitulo, CAST(MEASURE(exportaciones_usd) AS DOUBLE) AS fob_usd
FROM {S}.mv_comercio_exterior
WHERE mes < DATE '{mes_corriente.start_time.date()}'
GROUP BY mes, capitulo
""").toPandas()
if historia.empty:
    raise ValueError("No existen datos de meses completos")
historia["mes"] = pd.to_datetime(historia["mes"]).dt.to_period("M")

# Un mes sin comercio observado no equivale a un mes con cero exportaciones.
meses_globales = pd.PeriodIndex(sorted(historia["mes"].unique()), freq="M")
meses_completos = pd.period_range(meses_globales.min(), meses_globales.max(), freq="M")
if not meses_globales.equals(meses_completos):
    raise ValueError("Existen meses calendario sin registros. No se imputan huecos históricos.")
corte = meses_completos[-1]
pasos_objetivo = [m.ordinal-corte.ordinal for m in meses_objetivo]
H = max(pasos_objetivo)
if min(pasos_objetivo) < 1 or H > 12:
    raise ValueError(f"Horizonte no soportado: {pasos_objetivo}. Verificar frescura mensual.")
if len(meses_completos)-H < MIN_HISTORIA+MIN_RESIDUOS:
    raise ValueError("Historia insuficiente para entrenamiento, backtest e intervalos.")

# Excluir capítulo nulo del ranking. Para meses observados, exportación ausente de un
# capítulo equivale a cero. No se imputan meses globalmente ausentes.
h = historia.loc[historia["capitulo"].notna()].copy()
h["capitulo"] = h["capitulo"].astype(str).str.strip()
h = h[h["capitulo"] != ""]
h["fob_usd"] = h["fob_usd"].fillna(0.0)
if (h["fob_usd"] < 0).any() or not np.isfinite(h["fob_usd"]).all():
    raise ValueError("Se encontraron valores FOB negativos o no finitos")
matriz = h.pivot_table(index="mes", columns="capitulo", values="fob_usd", aggfunc="sum", fill_value=0.0)
matriz = matriz.reindex(meses_completos, fill_value=0.0).astype(float)

# Selección pre-backtest: ningún dato del holdout participa en el ranking.
entrenamiento = matriz.iloc[:-H]
holdout = matriz.iloc[-H:]
ranking = (entrenamiento.tail(12).sum().rename("fob")
           .reset_index().sort_values(["fob", "capitulo"], ascending=[False, True]))
top = ranking[ranking.fob > 0].head(5)
if len(top) != 5:
    raise ValueError("Menos de cinco capítulos con FOB positivo en el entrenamiento")
print("Corte final:", str(corte), "Corte entrenamiento:", str(entrenamiento.index[-1]))
print("Meses objetivo:", [str(m) for m in meses_objetivo], "Horizonte máximo:", H)
print("Top 5 por FOB previo al holdout:", top.to_dict("records"))

# COMMAND ----------
def pronosticar(y, horizonte, modelo):
    y = np.asarray(y, dtype=float)
    if len(y) < MIN_HISTORIA or not np.isfinite(y).all():
        raise ValueError("Serie insuficiente o no finita")
    if modelo == BASE:
        # Pronóstico del mismo mes del año anterior durante los próximos H meses.
        pred = np.resize(y[-12:], horizonte)
    elif modelo == MODELO:
        # Escalar para evitar problemas numéricos; no utilizar observaciones futuras.
        escala = max(float(np.mean(np.abs(y))), 1.0)
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", RuntimeWarning)
            ajuste = ExponentialSmoothing(
                y / escala, trend="add", damped_trend=True,
                seasonal=None, initialization_method="estimated"
            ).fit(optimized=True, use_brute=False)
        retorno = getattr(ajuste, "mle_retvals", None)
        if retorno is not None and not bool(getattr(retorno, "success", True)):
            raise RuntimeError("Holt no convergió")
        pred = np.asarray(ajuste.forecast(horizonte), dtype=float) * escala
    else:
        raise ValueError(f"Modelo desconocido: {modelo}")
    pred = np.maximum(np.asarray(pred, dtype=float), 0.0)
    if len(pred) != horizonte or not np.isfinite(pred).all():
        raise ValueError("Pronóstico inválido")
    return pred

def wape(y,p):
    den = float(np.sum(np.abs(y)))
    if den <= 0:
        return None
    return float(100.0*np.sum(np.abs(y-p))/den)

def errores_origenes(y, horizonte, modelo):
    """Errores absolutos de origen rodante calculados SOLO sobre datos de entrenamiento."""
    por_paso = {k: [] for k in range(1,horizonte+1)}
    for fin in range(MIN_HISTORIA, len(y)):
        h_local = min(horizonte, len(y)-fin)
        try:
            estimada = pronosticar(y[:fin], h_local, modelo)
        except Exception:
            continue
        err = np.abs(y[fin:fin+h_local]-estimada)
        for paso, valor in enumerate(err, start=1):
            if np.isfinite(valor):
                por_paso[paso].append(float(valor))
    return por_paso

def fecha(p):
    return p.start_time.date()

# Metas originales de los meses objetivo, obtenidas de la misma capa semántica.
metas = spark.sql(f"""
SELECT mes, capitulo, CAST(MEASURE(meta_fob_usd) AS DOUBLE) AS meta
FROM {S}.mv_meta_exportaciones
WHERE mes BETWEEN DATE '{fecha(meses_objetivo[0])}' AND DATE '{fecha(meses_objetivo[-1])}'
GROUP BY mes, capitulo
""").collect()
metas_lookup = {(r.mes, str(r.capitulo).strip()): float(r.meta) for r in metas if r.meta is not None}

# COMMAND ----------
predicciones = []
evaluaciones = []
resumen = []
for fila in top.itertuples(index=False):
    cap = str(fila.capitulo)
    tr = entrenamiento[cap].to_numpy(dtype=float)
    y_test = holdout[cap].to_numpy(dtype=float)
    y_full = matriz[cap].to_numpy(dtype=float)

    p_base = pronosticar(tr, H, BASE)
    e_base = wape(y_test, p_base)
    p_modelo = None
    e_modelo = None
    falla_modelo = None
    try:
        p_modelo = pronosticar(tr, H, MODELO)
        e_modelo = wape(y_test, p_modelo)
    except Exception as e:
        falla_modelo = str(e)[:250]

    # Seleccionar candidato exclusivamente si mejora la línea base en el mismo holdout.
    elegido = MODELO if (e_base is not None and e_modelo is not None and e_modelo < e_base) else BASE
    razon = "MODELO_MEJORA_BASELINE" if elegido == MODELO else "BASELINE_NO_SUPERADA"
    if e_base is None:
        razon = "WAPE_INDEFINIDO"
    if falla_modelo:
        razon = "MODELO_NO_DISPONIBLE"

    try:
        futuro = pronosticar(y_full, H, elegido)
    except Exception as e:
        if elegido != MODELO:
            raise
        elegido = BASE
        razon = "REFIT_MODELO_FALLO"
        falla_modelo = str(e)[:250]
        futuro = pronosticar(y_full, H, elegido)

    # Intervalos orientativos de predicción: cuantil del error absoluto histórico
    # por horizonte. Los errores de calibración provienen del tramo pre-holdout.
    errores = errores_origenes(tr, H, elegido)
    pooled = [x for xs in errores.values() for x in xs]
    if len(pooled) < MIN_RESIDUOS and elegido == MODELO:
        elegido = BASE
        razon = "CALIBRACION_MODELO_INSUFICIENTE"
        futuro = pronosticar(y_full, H, BASE)
        errores = errores_origenes(tr, H, BASE)
        pooled = [x for xs in errores.values() for x in xs]
    if len(pooled) < MIN_RESIDUOS:
        raise ValueError(f"No hay errores de calibración suficientes para {cap}")

    for mes, paso in zip(meses_objetivo, pasos_objetivo):
        muestra = errores[paso]
        metodo = "ERROR_ABS_POR_HORIZONTE"
        if len(muestra) < MIN_RESIDUOS:
            muestra = pooled
            metodo = "ERROR_ABS_HORIZONTES_AGRUPADOS"
        # Cuantil superior empírico conservador. Indicativo, no cobertura garantizada.
        amplitud = float(np.quantile(muestra, NIVEL, method="higher"))
        estimado = float(futuro[paso-1])
        inferior = max(0.0, estimado-amplitud)
        superior = estimado+amplitud
        meta = metas_lookup.get((fecha(mes),cap))
        brecha = estimado-meta if meta is not None else None
        cumplimiento = 100*estimado/meta if meta is not None and meta>0 else None
        predicciones.append((cap,fecha(mes),fecha(corte),paso,elegido,razon,
            estimado,inferior,superior,NIVEL,len(muestra),metodo,"USD",e_base,e_modelo,
            meta,brecha,cumplimiento,float(fila.fob)))

    for etiqueta,pred,error in [(BASE,p_base,e_base),(MODELO,p_modelo,e_modelo)]:
        for i,mes in enumerate(holdout.index):
            est = float(pred[i]) if pred is not None else None
            obs = float(y_test[i])
            evaluaciones.append((cap,fecha(mes),fecha(entrenamiento.index[-1]),i+1,etiqueta,
                etiqueta==BASE,etiqueta==elegido,obs,est,abs(obs-est) if est is not None else None,error,
                "NO_DISPONIBLE" if pred is None else "OK",falla_modelo if etiqueta==MODELO else None))
    resumen.append({"capitulo":cap,"wape_baseline_pct":e_base,"wape_modelo_pct":e_modelo,
                    "seleccionado":elegido,"razon":razon})

# COMMAND ----------
schema_p = """capitulo string, mes date, fecha_corte date, horizonte_meses int,
modelo string, razon_seleccion string, valor_pronosticado double, limite_inferior double,
limite_superior double, nivel_intervalo double, n_residuos_calibracion int,
metodo_intervalo string, moneda string, wape_baseline_pct double, wape_modelo_pct double,
meta_fob_usd double, brecha_meta_usd double, cumplimiento_pronosticado_pct double,
fob_ranking_entrenamiento double"""
schema_b = """capitulo string, mes date, fecha_corte_entrenamiento date, horizonte_meses int,
modelo string, es_baseline boolean, seleccionado boolean, observado double,
pronosticado double, error_absoluto double, wape_pct double, estado_modelo string, detalle_modelo string"""

# Validar antes de persistir cualquier resultado.
assert len(predicciones)==15, "Se requieren cinco capítulos y tres meses"
assert len(evaluaciones)==5*H*2, "Backtest incompleto"
assert len({(x[0],x[1]) for x in predicciones})==15, "Claves de pronóstico duplicadas"
assert all(0 <= x[7] <= x[6] <= x[8] and math.isfinite(x[8]) for x in predicciones), "Intervalo inválido"
assert all(x[4] != MODELO or (x[13] is not None and x[14] is not None and x[14]<x[13])
           for x in predicciones), "El candidato no supera a la línea base"
p = spark.createDataFrame(predicciones,schema_p).withColumn("actualizado_en",F.current_timestamp())
b = spark.createDataFrame(evaluaciones,schema_b).withColumn("actualizado_en",F.current_timestamp())
p.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(f"{A}.pronostico")
b.write.mode("overwrite").option("overwriteSchema","true").saveAsTable(f"{A}.backtest_pronostico")

print("Comparación WAPE por capítulo:")
for x in resumen:
    print(json.dumps(x,ensure_ascii=False))
p.select("capitulo","mes","modelo","valor_pronosticado","limite_inferior","limite_superior","meta_fob_usd").orderBy("capitulo","mes").show(15,False)
dbutils.notebook.exit(json.dumps({"estado":"ok","fecha_corte":str(corte),
 "periodos":[str(x) for x in meses_objetivo],"horizonte_maximo":H,
 "filas_pronostico":len(predicciones),"filas_backtest":len(evaluaciones),"resumen":resumen},
 ensure_ascii=False,allow_nan=False))
