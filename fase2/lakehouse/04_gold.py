# Databricks notebook source
# MAGIC %run ./00_config

# COMMAND ----------
# Base común: líneas activas y válidas, con tasa de cambio vigente (última fecha <= aceptación)
spark.sql("""
CREATE OR REPLACE VIEW gold.v_lineas AS
WITH tc AS (
  SELECT fecha, tasa_referencia, lead(fecha) OVER (ORDER BY fecha) AS fecha_hasta
  FROM silver.tipo_cambio s
  WHERE NOT is_deleted AND NOT EXISTS (SELECT 1 FROM silver.llaves_en_cuarentena q
        WHERE q.tabla = 'tipo_cambio' AND q.llave_id = CAST(s.fecha AS STRING)))
SELECT l.id AS linea_id, d.id AS declaracion_id, d.fecha_aceptacion,
  CASE lower(translate(trim(d.tipo_operacion), 'áéíóúÁÉÍÓÚ', 'aeiouAEIOU'))
       WHEN 'exportacion' THEN 'Exportación' WHEN 'importacion' THEN 'Importación' END AS tipo_operacion,
  d.empresa_id, d.aduana_id, d.pais_id, d.medio_transporte,
  p.capitulo, l.valor_fob_usd, l.peso_neto_kg,
  tc.tasa_referencia AS tasa_cambio,
  round(l.valor_fob_usd * tc.tasa_referencia, 2) AS valor_fob_gtq
FROM silver.declaracion_linea l
JOIN silver.declaracion d ON d.id = l.declaracion_id
LEFT JOIN silver.producto_sac p ON p.id = l.producto_id
LEFT JOIN tc ON d.fecha_aceptacion >= tc.fecha
            AND (tc.fecha_hasta IS NULL OR d.fecha_aceptacion < tc.fecha_hasta)
WHERE NOT l.is_deleted AND NOT d.is_deleted AND l.valor_fob_usd > 0
  AND NOT EXISTS (SELECT 1 FROM silver.llaves_en_cuarentena q
        WHERE (q.tabla = 'declaracion_linea' AND q.llave_id = CAST(l.id AS STRING))
           OR (q.tabla = 'declaracion'       AND q.llave_id = CAST(d.id AS STRING)))
""")

# COMMAND ----------
# 3.1 comercio_diario y comercio_mensual (si falta tasa: GTQ nulo y se cuenta en lineas_sin_tasa)
spark.sql("""
CREATE OR REPLACE TABLE gold.comercio_diario AS
SELECT fecha, exportaciones_usd, importaciones_usd,
       coalesce(exportaciones_usd,0) - coalesce(importaciones_usd,0) AS balanza_usd,
       exportaciones_gtq, importaciones_gtq,
       coalesce(exportaciones_gtq,0) - coalesce(importaciones_gtq,0) AS balanza_gtq,
       lineas_sin_tasa
FROM (SELECT fecha_aceptacion AS fecha,
  sum(CASE WHEN tipo_operacion='Exportación' THEN valor_fob_usd END) AS exportaciones_usd,
  sum(CASE WHEN tipo_operacion='Importación' THEN valor_fob_usd END) AS importaciones_usd,
  sum(CASE WHEN tipo_operacion='Exportación' THEN valor_fob_gtq END) AS exportaciones_gtq,
  sum(CASE WHEN tipo_operacion='Importación' THEN valor_fob_gtq END) AS importaciones_gtq,
  count_if(tasa_cambio IS NULL) AS lineas_sin_tasa
  FROM gold.v_lineas WHERE tipo_operacion IS NOT NULL GROUP BY fecha_aceptacion)
""")
spark.sql("""
CREATE OR REPLACE TABLE gold.comercio_mensual AS
SELECT mes, exportaciones_usd, importaciones_usd,
       coalesce(exportaciones_usd,0) - coalesce(importaciones_usd,0) AS balanza_usd,
       exportaciones_gtq, importaciones_gtq,
       coalesce(exportaciones_gtq,0) - coalesce(importaciones_gtq,0) AS balanza_gtq,
       lineas_sin_tasa
FROM (SELECT trunc(fecha,'MM') AS mes, sum(exportaciones_usd) AS exportaciones_usd,
  sum(importaciones_usd) AS importaciones_usd, sum(exportaciones_gtq) AS exportaciones_gtq,
  sum(importaciones_gtq) AS importaciones_gtq, sum(lineas_sin_tasa) AS lineas_sin_tasa
  FROM gold.comercio_diario GROUP BY 1)
""")

# COMMAND ----------
# 3.2 avance_meta_sac: se agrega el real ANTES de unir con la meta; cumplimiento = 100 * real / meta
spark.sql("""
CREATE OR REPLACE TABLE gold.avance_meta_sac AS
WITH r AS (SELECT trunc(fecha_aceptacion,'MM') AS mes, initcap(trim(capitulo)) AS capitulo,
                  sum(valor_fob_usd) AS real_fob_usd
           FROM gold.v_lineas WHERE tipo_operacion='Exportación' GROUP BY 1,2)
SELECT coalesce(m.mes, r.mes) AS mes, coalesce(m.capitulo, r.capitulo) AS capitulo,
       coalesce(r.real_fob_usd, 0) AS real_fob_usd, m.meta_fob_usd,
       CASE WHEN m.meta_fob_usd > 0 THEN round(100 * coalesce(r.real_fob_usd,0) / m.meta_fob_usd, 2) END AS cumplimiento_pct,
       m.meta_fob_usd IS NULL AS sin_meta
FROM silver.metas m FULL OUTER JOIN r ON m.mes = r.mes AND m.capitulo = r.capitulo
""")

# COMMAND ----------
# 3.3 cambios_dua: eventos válidos, cada evento una vez. Los inválidos están en cuarentena y no cuentan.
spark.sql("""
CREATE OR REPLACE TABLE gold.cambios_dua AS
WITH x AS (
  SELECT tabla, op, to_date(from_utc_timestamp(ts_origen,'America/Guatemala')) AS fecha_evento,
    try_cast(get_json_object(coalesce(after,before),'$.id') AS int) AS id_reg,
    try_cast(get_json_object(before,'$.valor_fob_usd') AS decimal(16,2)) AS fob_antes,
    try_cast(get_json_object(after, '$.valor_fob_usd') AS decimal(16,2)) AS fob_despues
  FROM bronze.cdc_eventos_validos),
a AS (SELECT fecha_evento, count(DISTINCT id_reg) AS dua_anuladas
      FROM x WHERE tabla='declaracion' AND op='d' GROUP BY 1),
r AS (SELECT fecha_evento, sum(fob_despues - fob_antes) AS fob_rectificado_neto,
             sum(abs(fob_despues - fob_antes)) AS fob_rectificado_abs, count(*) AS rectificaciones
      FROM x WHERE tabla='declaracion_linea' AND op='u' AND fob_antes > 0 AND fob_despues > 0
        AND fob_antes <> fob_despues GROUP BY 1)
SELECT coalesce(a.fecha_evento, r.fecha_evento) AS fecha_evento,
       coalesce(a.dua_anuladas,0) AS dua_anuladas,
       coalesce(r.fob_rectificado_neto,0) AS fob_rectificado_neto_usd,
       coalesce(r.fob_rectificado_abs,0) AS fob_rectificado_abs_usd,
       coalesce(r.rectificaciones,0) AS rectificaciones
FROM a FULL OUTER JOIN r ON a.fecha_evento = r.fecha_evento
""")

# COMMAND ----------
# 3.4 exportaciones_tamano: tamaño VIGENTE al momento de la declaración (historia SCD2), no el de hoy
spark.sql("""
CREATE OR REPLACE TABLE gold.exportaciones_tamano AS
SELECT trunc(v.fecha_aceptacion,'MM') AS mes,
       coalesce(de.tamano_vigente,'Desconocido') AS tamano_empresa,
       coalesce(de.origen_tamano,'desconocido') AS origen_tamano,
       sum(v.valor_fob_usd) AS exportaciones_usd,
       count(DISTINCT v.declaracion_id) AS declaraciones, count(*) AS lineas
FROM gold.v_lineas v JOIN silver.declaracion_empresa de ON de.declaracion_id = v.declaracion_id
WHERE v.tipo_operacion='Exportación' GROUP BY 1,2,3
""")

# COMMAND ----------
# 3.5 contexto anual: FOB sintético (USD) junto a indicadores externos (%), sin compararlos como equivalentes
spark.sql("""
CREATE OR REPLACE TABLE gold.comercio_contexto_anual AS
WITH c AS (SELECT year(mes) AS anio, sum(exportaciones_usd) AS exportaciones_fob_usd,
                  sum(importaciones_usd) AS importaciones_fob_usd
           FROM gold.comercio_mensual GROUP BY 1),
bm AS (SELECT anio,
  max(CASE WHEN indicador='NE.EXP.GNFS.ZS'     THEN valor END) AS bm_exportaciones_pct_pib,
  max(CASE WHEN indicador='NY.GDP.MKTP.KD.ZG'  THEN valor END) AS bm_pib_crecimiento_pct,
  max(CASE WHEN indicador='FP.CPI.TOTL.ZG'     THEN valor END) AS bm_inflacion_pct
  FROM silver.banco_mundial WHERE pais_iso3='GTM' GROUP BY anio)
SELECT c.*, bm.bm_exportaciones_pct_pib, bm.bm_pib_crecimiento_pct, bm.bm_inflacion_pct
FROM c LEFT JOIN bm ON bm.anio = c.anio
""")

# COMMAND ----------
# 3.6 frescura: una fila por lote (solo CDC real, sin snapshot). Se inserta una vez por lote.
spark.sql("""CREATE TABLE IF NOT EXISTS gold.frescura (lote STRING, eventos_cdc BIGINT,
  max_ts_origen TIMESTAMP, ts_ultimo_evento TIMESTAMP, llegada_gold TIMESTAMP, latencia_seg DOUBLE)
  USING DELTA""")
spark.sql("""
INSERT INTO gold.frescura
SELECT lote, count(*), max(ts_origen), max_by(ts_origen, lsn), current_timestamp(),
       unix_timestamp(current_timestamp()) - max(ts_origen_ms)/1000
FROM bronze.cdc_eventos
WHERE NOT es_snapshot AND lote NOT IN (SELECT lote FROM gold.frescura)
GROUP BY lote""")

# COMMAND ----------
for tb in ["comercio_diario", "comercio_mensual", "avance_meta_sac", "cambios_dua",
           "exportaciones_tamano", "comercio_contexto_anual", "frescura"]:
    print(tb, spark.table(f"gold.{tb}").count())