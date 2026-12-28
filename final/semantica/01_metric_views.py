# Databricks notebook source
# MAGIC %md
# MAGIC # Capa semántica: metric views
# MAGIC Las seis vistas se registran en Unity Catalog desde las definiciones YAML versionadas aquí.
# MAGIC El catálogo predeterminado es dev; el Job lo sobreescribe con el parámetro del bundle.
# COMMAND ----------
import re
import json

dbutils.widgets.text("catalogo", "ss2_grupo13_dev")
C = dbutils.widgets.get("catalogo")
if not re.fullmatch(r"ss2_grupo13(?:_dev)?", C):
    raise ValueError(f"Catálogo no autorizado para este proyecto: {C}")

DEFINICIONES = {
    "mv_comercio_exterior": r"""
version: 1.1
comment: FOB y volumen de líneas DUA activas y válidas; moneda según tasa vigente. No contiene metas.
source: __CATALOGO__.gold.v_lineas
filter: tipo_operacion IS NOT NULL
dimensions:
- name: fecha
  expr: fecha_aceptacion
  display_name: Fecha de aceptación
  comment: Día de aceptación de la DUA.
  synonyms:
  - fecha
  - día
- name: mes
  expr: TRUNC(fecha_aceptacion, 'MM')
  display_name: Mes de aceptación
  comment: Primer día del mes.
  synonyms:
  - mes
  - periodo
- name: capitulo
  expr: INITCAP(TRIM(capitulo))
  display_name: Capítulo SAC
  comment: Capítulo arancelario normalizado como Gold.
  synonyms:
  - capítulo
  - SAC
- name: pais_id
  expr: pais_id
  display_name: País (ID)
  comment: Identificador del país registrado en la DUA.
  synonyms:
  - país
- name: aduana_id
  expr: aduana_id
  display_name: Aduana (ID)
  comment: Identificador de la aduana de la DUA.
  synonyms:
  - aduana
- name: medio_transporte
  expr: medio_transporte
  display_name: Medio de transporte
  comment: Medio registrado en la declaración.
  synonyms:
  - transporte
- name: tipo_operacion
  expr: tipo_operacion
  display_name: Tipo de operación
  comment: Exportación o importación.
  synonyms:
  - operación
  - tipo
measures:
- name: exportaciones_usd
  expr: SUM(CASE WHEN tipo_operacion = 'Exportación' THEN valor_fob_usd END)
  display_name: FOB exportaciones USD
  comment: Suma de FOB USD de exportación; nulo sin exportaciones.
  synonyms:
  - exportaciones
  - FOB mensual
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: importaciones_usd
  expr: SUM(CASE WHEN tipo_operacion = 'Importación' THEN valor_fob_usd END)
  display_name: FOB importaciones USD
  comment: Suma de FOB USD de importación.
  synonyms:
  - importaciones
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: balanza_usd
  expr: COALESCE(MEASURE(exportaciones_usd), 0) - COALESCE(MEASURE(importaciones_usd), 0)
  display_name: Balanza comercial USD
  comment: Exportaciones menos importaciones.
  synonyms:
  - saldo comercial
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: exportaciones_gtq
  expr: SUM(CASE WHEN tipo_operacion = 'Exportación' THEN valor_fob_gtq END)
  display_name: FOB exportaciones GTQ
  comment: FOB GTQ por línea redondeado en Gold; no incluye líneas sin tasa.
  synonyms:
  - exportaciones quetzales
  format:
    type: currency
    currency_code: GTQ
    decimal_places:
      type: exact
      places: 2
- name: importaciones_gtq
  expr: SUM(CASE WHEN tipo_operacion = 'Importación' THEN valor_fob_gtq END)
  display_name: FOB importaciones GTQ
  comment: FOB GTQ de importación, excluye líneas sin tasa.
  synonyms:
  - importaciones quetzales
  format:
    type: currency
    currency_code: GTQ
    decimal_places:
      type: exact
      places: 2
- name: balanza_gtq
  expr: COALESCE(MEASURE(exportaciones_gtq), 0) - COALESCE(MEASURE(importaciones_gtq), 0)
  display_name: Balanza comercial GTQ
  comment: FOB exportaciones GTQ menos importaciones GTQ.
  synonyms:
  - saldo en quetzales
  format:
    type: currency
    currency_code: GTQ
    decimal_places:
      type: exact
      places: 2
- name: lineas_sin_tasa
  expr: COUNT_IF(tasa_cambio IS NULL)
  display_name: Líneas sin tipo de cambio
  comment: Cuenta líneas de operaciones reconocidas sin tasa vigente.
  synonyms:
  - sin tasa
  format:
    type: number
    decimal_places:
      type: max
      places: 0
- name: peso_exportado_kg
  expr: SUM(CASE WHEN tipo_operacion = 'Exportación' AND peso_neto_kg > 0 THEN peso_neto_kg END)
  display_name: Peso exportado (kg)
  comment: Suma de pesos positivos de exportaciones.
  synonyms:
  - volumen
  - kilogramos
  format:
    type: number
    decimal_places:
      type: max
      places: 2
- name: fob_peso_valido_usd
  expr: SUM(CASE WHEN tipo_operacion = 'Exportación' AND peso_neto_kg > 0 THEN valor_fob_usd END)
  display_name: FOB exportado con peso válido
  comment: FOB USD de exportaciones con peso positivo, base comparable de precio.
  synonyms:
  - FOB con peso
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: precio_usd_kg
  expr: TRY_DIVIDE(MEASURE(fob_peso_valido_usd), MEASURE(peso_exportado_kg))
  display_name: Precio FOB (USD/kg)
  comment: FOB de líneas con peso positivo dividido por sus kg; no es promedio de precios individuales.
  synonyms:
  - valor por kilogramo
  - precio unitario
  format:
    type: number
    decimal_places:
      type: max
      places: 2
- name: declaraciones
  expr: COUNT(DISTINCT declaracion_id)
  display_name: Declaraciones DUA
  comment: Conteo distinto, no sumar por capítulos.
  synonyms:
  - DUA
  - declaraciones
  format:
    type: number
    decimal_places:
      type: max
      places: 0
- name: exportaciones_acumuladas_usd
  expr: SUM(CASE WHEN tipo_operacion = 'Exportación' THEN valor_fob_usd END)
  display_name: FOB acumulado histórico USD
  comment: Acumulado histórico por mes, no reinicia al cambiar de año.
  synonyms:
  - acumulado
  - FOB acumulado
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
  window:
  - order: mes
    range: cumulative
    semiadditive: last
""",
    "mv_meta_exportaciones": r"""
version: 1.1
comment: Real y meta mensual por capítulo; no unir metas a líneas DUA.
source: __CATALOGO__.gold.avance_meta_sac
dimensions:
- name: mes
  expr: mes
  display_name: Mes de meta
  comment: Mes de aceptación y meta.
  synonyms:
  - mes
  - periodo
- name: capitulo
  expr: capitulo
  display_name: Capítulo SAC
  comment: Capítulo armonizado de Gold.
  synonyms:
  - SAC
  - capítulo
- name: sin_meta
  expr: sin_meta
  display_name: Sin meta
  comment: Verdadero cuando no existe meta para ese capítulo y mes.
  synonyms:
  - sin presupuesto
measures:
- name: real_fob_usd
  expr: SUM(real_fob_usd)
  display_name: FOB exportado real USD
  comment: Suma del real de todos los capítulos, incluso sin meta.
  synonyms:
  - FOB real
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: meta_fob_usd
  expr: SUM(meta_fob_usd)
  display_name: Meta FOB USD
  comment: Suma de las metas existentes, no se imputan metas ausentes.
  synonyms:
  - presupuesto
  - objetivo
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: real_con_meta_usd
  expr: SUM(CASE WHEN meta_fob_usd > 0 THEN real_fob_usd END)
  display_name: FOB real comparable USD
  comment: Real de los pares mes y capítulo con meta positiva.
  synonyms:
  - real con meta
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: meta_positiva_usd
  expr: SUM(CASE WHEN meta_fob_usd > 0 THEN meta_fob_usd END)
  display_name: Meta comparable USD
  comment: Solo metas positivas para evaluar cumplimiento.
  synonyms:
  - meta válida
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: cumplimiento_pct
  expr: ROUND(100 * TRY_DIVIDE(MEASURE(real_con_meta_usd), MEASURE(meta_positiva_usd)), 2)
  display_name: Cumplimiento de meta (%)
  comment: Porcentaje 0–100 o mayor; ponderado por meta positiva. Nulo si no hay meta positiva.
  synonyms:
  - avance
  - cumplimiento
  format:
    type: number
    decimal_places:
      type: max
      places: 2
- name: brecha_meta_usd
  expr: MEASURE(real_con_meta_usd) - MEASURE(meta_positiva_usd)
  display_name: Brecha contra meta USD
  comment: Real comparable menos meta positiva; nulo sin meta positiva.
  synonyms:
  - brecha
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: fob_sin_meta_usd
  expr: SUM(CASE WHEN sin_meta THEN real_fob_usd ELSE 0 END)
  display_name: FOB sin meta USD
  comment: FOB sin meta asignada; se reporta separado.
  synonyms:
  - sin objetivo
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
""",
    "mv_cambios_dua": r"""
version: 1.1
comment: Eventos CDC válidos por fecha del cambio en Guatemala, no por fecha de aceptación.
source: __CATALOGO__.gold.cambios_dua
dimensions:
- name: fecha_evento
  expr: fecha_evento
  display_name: Fecha del evento
  comment: Día del cambio de la fuente en Guatemala.
  synonyms:
  - fecha
  - día
measures:
- name: dua_anuladas
  expr: SUM(dua_anuladas)
  display_name: DUA anuladas
  comment: Suma de DUA distintas anuladas por día; no es distinct global.
  synonyms:
  - anulaciones
  format:
    type: number
    decimal_places:
      type: max
      places: 0
- name: rectificaciones
  expr: SUM(rectificaciones)
  display_name: Rectificaciones
  comment: Updates válidos con cambio de FOB.
  synonyms:
  - correcciones
  format:
    type: number
    decimal_places:
      type: max
      places: 0
- name: fob_rectificado_neto_usd
  expr: SUM(fob_rectificado_neto_usd)
  display_name: FOB rectificado neto USD
  comment: Suma de diferencias después menos antes.
  synonyms:
  - ajuste neto
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: fob_rectificado_abs_usd
  expr: SUM(fob_rectificado_abs_usd)
  display_name: FOB rectificado absoluto USD
  comment: Suma de magnitudes absolutas de rectificación.
  synonyms:
  - ajuste absoluto
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
""",
    "mv_frescura": r"""
version: 1.1
comment: Frescura por lote de CDC real, medida desde el último cambio hasta Gold.
source: __CATALOGO__.gold.frescura
dimensions:
- name: lote
  expr: lote
  display_name: Lote CDC
  comment: Identificador del lote.
  synonyms:
  - lote
- name: fecha_llegada
  expr: TO_DATE(FROM_UTC_TIMESTAMP(llegada_gold, 'America/Guatemala'))
  display_name: Fecha llegada Gold
  comment: Día de llegada a Gold en Guatemala.
  synonyms:
  - fecha
  - día
measures:
- name: eventos_cdc
  expr: SUM(eventos_cdc)
  display_name: Eventos CDC
  comment: Cantidad de eventos de lotes reales.
  synonyms:
  - eventos
  format:
    type: number
    decimal_places:
      type: max
      places: 0
- name: lotes
  expr: COUNT(*)
  display_name: Lotes CDC
  comment: Una fila por lote en Gold.
  synonyms:
  - lotes procesados
  format:
    type: number
    decimal_places:
      type: max
      places: 0
- name: latencia_promedio_seg
  expr: AVG(latencia_seg)
  display_name: Latencia promedio (s)
  comment: Promedio por lote, no ponderado por eventos.
  synonyms:
  - frescura
  - latencia promedio
  format:
    type: number
    decimal_places:
      type: max
      places: 2
- name: latencia_max_seg
  expr: MAX(latencia_seg)
  display_name: Latencia máxima (s)
  comment: Mayor latencia entre lotes.
  synonyms:
  - latencia máxima
  format:
    type: number
    decimal_places:
      type: max
      places: 2
""",
    "mv_exportaciones_tamano": r"""
version: 1.1
comment: Exportaciones por tamaño de empresa SCD2 vigente a la fecha de declaración.
source: __CATALOGO__.gold.exportaciones_tamano
dimensions:
- name: mes
  expr: mes
  display_name: Mes
  comment: Mes de aceptación.
  synonyms:
  - periodo
- name: tamano_empresa
  expr: tamano_empresa
  display_name: Tamaño de empresa
  comment: Tamaño histórico vigente a la declaración.
  synonyms:
  - tamaño
  - empresa
- name: origen_tamano
  expr: origen_tamano
  display_name: Origen tamaño
  comment: Procedencia del tamaño histórico.
  synonyms:
  - fuente tamaño
measures:
- name: exportaciones_usd
  expr: SUM(exportaciones_usd)
  display_name: FOB exportado USD por tamaño
  comment: Suma FOB de registros en Gold por tamaño histórico.
  synonyms:
  - exportaciones por tamaño
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: declaraciones
  expr: SUM(declaraciones)
  display_name: Declaraciones por tamaño
  comment: Suma de conteos por mes, tamaño y origen de Gold.
  synonyms:
  - DUA por tamaño
  format:
    type: number
    decimal_places:
      type: max
      places: 0
- name: lineas
  expr: SUM(lineas)
  display_name: Líneas por tamaño
  comment: Suma de líneas de exportación agrupadas por tamaño.
  synonyms:
  - líneas
  format:
    type: number
    decimal_places:
      type: max
      places: 0
""",
    "mv_contexto_anual": r"""
version: 1.1
comment: Contexto anual sintético y externo de Banco Mundial; no sumar porcentajes macroeconómicos.
source: __CATALOGO__.gold.comercio_contexto_anual
dimensions:
- name: anio
  expr: anio
  display_name: Año calendario
  comment: Año de aceptación.
  synonyms:
  - año
measures:
- name: exportaciones_fob_usd
  expr: SUM(exportaciones_fob_usd)
  display_name: FOB anual exportaciones USD
  comment: FOB sintético anual de Gold.
  synonyms:
  - exportaciones anuales
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: importaciones_fob_usd
  expr: SUM(importaciones_fob_usd)
  display_name: FOB anual importaciones USD
  comment: FOB sintético anual de Gold.
  synonyms:
  - importaciones anuales
  format:
    type: currency
    currency_code: USD
    decimal_places:
      type: exact
      places: 2
- name: bm_exportaciones_pct_pib
  expr: CASE WHEN COUNT(DISTINCT anio) = 1 THEN MAX(bm_exportaciones_pct_pib) END
  display_name: Exportaciones del BM (% PIB)
  comment: Indicador externo anual, no equivalente a FOB sintético. Nulo si se agrupan varios años.
  synonyms:
  - Exportaciones del BM (% PIB)
  format:
    type: number
    decimal_places:
      type: max
      places: 2
- name: bm_pib_crecimiento_pct
  expr: CASE WHEN COUNT(DISTINCT anio) = 1 THEN MAX(bm_pib_crecimiento_pct) END
  display_name: Crecimiento PIB del BM (%)
  comment: Indicador externo anual. Nulo si se agrupan varios años.
  synonyms:
  - Crecimiento PIB del BM (%)
  format:
    type: number
    decimal_places:
      type: max
      places: 2
- name: bm_inflacion_pct
  expr: CASE WHEN COUNT(DISTINCT anio) = 1 THEN MAX(bm_inflacion_pct) END
  display_name: Inflación del BM (%)
  comment: Indicador externo anual. Nulo si se agrupan varios años.
  synonyms:
  - Inflación del BM (%)
  format:
    type: number
    decimal_places:
      type: max
      places: 2
""",
}
# COMMAND ----------
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {C}.semantica")
for nombre, definicion in DEFINICIONES.items():
    yaml_catalogo = definicion.replace("__CATALOGO__", C)
    spark.sql(f"CREATE OR REPLACE VIEW {C}.semantica.{nombre} WITH METRICS LANGUAGE YAML AS $$\n{yaml_catalogo}\n$$")
    print(f"Creada: {C}.semantica.{nombre}")

dbutils.notebook.exit(json.dumps({"estado": "ok", "vistas": list(DEFINICIONES), "catalogo": C}))
