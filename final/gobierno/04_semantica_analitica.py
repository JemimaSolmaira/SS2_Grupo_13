# Databricks notebook source
# MAGIC %md
# MAGIC # Gobierno de resultados analíticos
# MAGIC Ejecutar después de las validaciones. Los comentarios de las metric views se definen
# MAGIC en su YAML. Los permisos por rol se mantienen en 02_permisos.sql y los aplica el administrador.
# COMMAND ----------
import re,json
dbutils.widgets.text("catalogo","ss2_grupo13_dev")
C=dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?",C):
    raise ValueError(f"Catálogo no autorizado: {C}")

mv={
    "mv_comercio_exterior":"linea_dua",
    "mv_meta_exportaciones":"mes_capitulo",
    "mv_cambios_dua":"dia_evento",
    "mv_frescura":"lote",
    "mv_exportaciones_tamano":"mes_tamano",
    "mv_contexto_anual":"anio",
}
tablas={
    "analitica.descriptiva_kpi":("periodo_kpi_segmento","Indicadores por periodo y segmento, contra meta, mes anterior y año anterior. No sumar ratios."),
    "analitica.diag_variacion_fob":("efecto","Descomposición reconciliada de la variación FOB de los últimos dos meses cerrados, USD y GTQ."),
    "analitica.diag_pareto":("pais","Contribución por país a la variación de exportaciones FOB, ordenada por magnitud absoluta."),
    "analitica.serie_diaria_control":("dia_serie","FOB observado y banda de control de los 30 días previos; días sin datos se conservan."),
    "analitica.anomalias":("dia_serie","Subconjunto de la serie con severidad MEDIA o ALTA. No equivale por sí solo a error de datos."),
    "analitica.pronostico":("mes_capitulo","FOB trimestral de cinco capítulos SAC, modelo seleccionado por WAPE e intervalo empírico por horizonte."),
    "analitica.backtest_pronostico":("mes_capitulo_modelo","Evaluación fuera de muestra: ingenuo estacional versus Holt amortiguado."),
    "analitica.control_calidad":("prueba","Resultado de los controles de consistencia de la última corrida."),
    "gold.bi_comercio_mensual":("mes","Materialización de la metric view de comercio por mes; precio y conteo distinto no aditivos."),
    "gold.bi_meta_mensual":("mes","Meta y real comparable; cumplimiento calculado desde la metric view."),
    "gold.bi_meta_sac":("mes_capitulo","Meta y real FOB por capítulo; no repetir la meta al cruzar con detalle."),
    "gold.bi_fob_capitulo_mes":("mes_capitulo","Comercio por mes y capítulo, proveniente de la metric view."),
    "gold.bi_fob_segmento_mes":("mes_capitulo_pais_aduana_transporte","Comercio por segmento. Importes y pesos aditivos; sin metas ni conteo distinto."),
}
comentarios={
    "mes":"Primer día del mes de negocio.", "fecha":"Día de la serie.",
    "periodo":"Inicio del periodo analítico.", "capitulo":"Capítulo del Sistema Arancelario Centroamericano.",
    "pais_id":"Identificador del país.", "aduana_id":"Identificador de la aduana.",
    "medio_transporte":"Medio de transporte de la declaración.", "kpi":"Identificador de la medida semántica.",
    "vista":"Metric view o agrupación de origen.", "grano":"Periodicidad de la observación.",
    "dimension":"Dimensión de agrupación.", "segmento":"Valor de la dimensión, o Total.",
    "valor":"Valor calculado de la medida; la unidad depende del KPI.",
    "meta":"Objetivo comparable, nulo cuando no existe.", "valor_anterior":"Valor en el periodo inmediatamente anterior.",
    "valor_anio_anterior":"Valor en el periodo equivalente del año anterior.",
    "estado_meta":"Semáforo según meta y cierre del periodo.", "periodo_cerrado":"Indica si el periodo terminó.",
    "efecto":"Componente de la descomposición FOB.", "efecto_usd":"Contribución firmada al cambio de FOB en USD.",
    "efecto_gtq":"Contribución firmada al cambio de FOB en GTQ.", "orden":"Secuencia del puente de variación.",
    "metodo":"Método utilizado para estimar el componente.", "mes_base":"Mes cerrado de referencia.",
    "mes_actual":"Último mes cerrado.", "ranking":"Orden descendente por magnitud de la variación.",
    "grupo_80pct":"Integrante del grupo que alcanza el 80% de la magnitud del cambio.",
    "serie":"Identificador de la serie de exportaciones FOB USD.", "observado":"Valor real observado, USD.",
    "esperado":"Media de los 30 días previos disponibles, USD.", "desviacion":"Desviación estándar muestral previa.",
    "n_ventana":"Número de observaciones disponibles en la ventana previa.",
    "z_score":"Desviaciones estándar respecto a la media previa.",
    "severidad":"Clasificación del control estadístico.", "hay_datos":"Indica si existe dato observado.",
    "es_anomalia":"Verdadero si severidad MEDIA o ALTA.",
    "limite_inferior":"Límite inferior del intervalo o banda de control, USD.",
    "limite_superior":"Límite superior del intervalo o banda de control, USD.",
    "modelo":"Modelo de pronóstico.", "razon_seleccion":"Regla de selección por WAPE.",
    "fecha_corte":"Último mes cerrado disponible para entrenar.",
    "fecha_corte_entrenamiento":"Último mes de entrenamiento en el backtest.",
    "horizonte_meses":"Distancia en meses desde el corte de entrenamiento.",
    "valor_pronosticado":"Estimación puntual FOB USD.", "pronosticado":"Predicción fuera de muestra, USD.",
    "nivel_intervalo":"Cobertura nominal del intervalo empírico, no garantía.",
    "n_residuos_calibracion":"Cantidad de errores usados para construir el intervalo.",
    "metodo_intervalo":"Método de construcción del intervalo.", "moneda":"Moneda del resultado.",
    "seleccionado":"Modelo retenido tras la comparación.", "es_baseline":"Indica el modelo ingenuo estacional.",
    "estado_modelo":"Disponibilidad del resultado del modelo.", "detalle_modelo":"Detalle de un ajuste no disponible.",
    "wape_pct":"Error absoluto ponderado porcentual: menor es mejor.",
    "wape_modelo_pct":"WAPE del Holt amortiguado en el backtest.",
    "wape_baseline_pct":"WAPE del ingenuo estacional en el backtest.",
    "error_absoluto":"Magnitud de la diferencia entre observado y predicho, USD.",
    "cumplimiento_pct":"100 por FOB real comparable dividido entre meta positiva. No sumar porcentajes.",
    "cumplimiento_pronosticado_pct":"100 por pronóstico dividido entre meta positiva.",
    "meta_fob_usd":"Meta FOB USD; nula cuando no hay meta.",
    "real_con_meta_usd":"FOB real correspondiente a capítulos con meta positiva.",
    "meta_positiva_usd":"Suma de metas positivas comparables.",
    "fob_sin_meta_usd":"FOB de capítulos sin meta.",
    "precio_usd_kg":"FOB con peso válido dividido entre kilos válidos, no aditivo.",
    "declaraciones":"Conteo distinto de declaraciones, no sumable por segmento.",
    "peso_exportado_kg":"Peso neto positivo de exportaciones en kilogramos.",
    "lineas_sin_tasa":"Cantidad de líneas sin tasa de conversión a GTQ.",
    "prueba":"Nombre de la regla de calidad.", "coincide":"Verdadero si la regla pasó.",
    "detalle":"Descripción de la regla.", "validado_en":"Instante de validación UTC.",
    "actualizado_en":"Instante de actualización UTC.",
}
def lit(x):
    return "'" + x.replace("'","''") + "'"
def comentario_campo(n):
    if n in comentarios:
        return comentarios[n]
    s=n.replace("_"," ")
    if n.endswith("_usd"): return s.upper() + "; importe en dólares estadounidenses."
    if n.endswith("_gtq"): return s.upper() + "; importe en quetzales."
    if n.endswith("_pct"): return s.capitalize() + "; porcentaje, no aditivo."
    if n.startswith("tipo_cambio"): return s.capitalize() + "; GTQ por USD."
    if n.endswith("_kg") or n.startswith("kg_"): return s.capitalize() + "; kilogramos."
    return s.capitalize() + " del resultado analítico."

certificadas=[]
cert_pendiente=[]
def etiquetas(tipo,obj,grano):
    spark.sql(f"ALTER {tipo} {obj} SET TAGS ('dominio'='comercio_exterior','pii'='no','nivel_agregacion'={lit(grano)})")
    try:
        spark.sql(f"ALTER {tipo} {obj} SET TAGS ('system.certification_status'='certified')")
        certificadas.append(obj)
    except Exception as exc:
        # No confundir una prueba de consistencia exitosa con un permiso de certificación.
        cert_pendiente.append(obj)
        print(f"Certificación pendiente: {obj}: {str(exc)[:400]}")

for nombre,grano in mv.items():
    etiquetas("VIEW",f"{C}.semantica.{nombre}",grano)
for nombre,(grano,desc) in tablas.items():
    obj=f"{C}.{nombre}"
    spark.sql(f"COMMENT ON TABLE {obj} IS {lit(desc)}")
    for campo in spark.table(obj).schema.fields:
        desc_col=comentario_campo(campo.name)
        if campo.metadata.get("comment") != desc_col:
            spark.sql(f"ALTER TABLE {obj} ALTER COLUMN `{campo.name}` COMMENT {lit(desc_col)}")
    etiquetas("TABLE",obj,grano)
# Permisos por esquema, no conceder privilegios adicionales desde el Job.
for esquema in ("semantica","analitica","gold"):
    print("Permisos:",esquema)
    try:
        spark.sql(f"SHOW GRANTS ON SCHEMA {C}.{esquema}").show(100,False)
    except Exception as exc:
        print("Requiere verificación por administrador:",str(exc)[:400])
dbutils.notebook.exit(json.dumps({"estado":"ok" if not cert_pendiente else "certificacion_pendiente",
    "certificadas":certificadas,"certificacion_pendiente":cert_pendiente},ensure_ascii=False))
