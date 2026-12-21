-- Pregunta: ¿qué tamaño de empresa sostiene las exportaciones del mes?
-- Fuente:   gold.exportaciones_tamano. El tamaño es el vigente en la fecha de la
--           declaración, no el actual.
-- Ventana:  participación de cada tamaño dentro del mes (SUM OVER por mes).
-- pct_historia_cdc: parte del monto cuyo tamaño viene de un cambio visto por CDC. El
--           resto usa el valor del snapshot inicial y es una aproximación.
WITH t AS (
  SELECT
    mes,
    tamano_empresa,
    SUM(exportaciones_usd) AS exportaciones_usd,
    SUM(declaraciones) AS declaraciones,
    SUM(CASE WHEN origen_tamano = 'cdc' THEN exportaciones_usd ELSE 0 END) AS usd_cdc
  FROM ss2_grupo13.gold.exportaciones_tamano
  GROUP BY mes, tamano_empresa
)
SELECT
  mes,
  tamano_empresa,
  exportaciones_usd,
  declaraciones,
  round(100 * exportaciones_usd / NULLIF(SUM(exportaciones_usd) OVER (PARTITION BY mes), 0), 2) AS participacion_pct,
  round(100 * usd_cdc / NULLIF(exportaciones_usd, 0), 2) AS pct_historia_cdc
FROM t
ORDER BY mes DESC, exportaciones_usd DESC;
