-- Pregunta: quitando el ruido diario, ¿el comercio sube o baja?
-- Fuente:   gold.comercio_diario.
-- Ventana:  AVG(...) OVER de 7 días CALENDARIO. gold solo tiene filas para los días
--           con operaciones, así que primero se arma el calendario completo y los días
--           sin operación cuentan como 0; de lo contrario serían "7 días con datos".
-- ventana_completa = false en los primeros 6 días de la serie (promedio de menos días).
WITH limites AS (
  SELECT min(fecha) AS desde, max(fecha) AS hasta
  FROM ss2_grupo13.gold.comercio_diario
),
calendario AS (
  SELECT explode(sequence(desde, hasta, INTERVAL 1 DAY)) AS fecha FROM limites
),
diario AS (
  SELECT c.fecha,
         coalesce(d.exportaciones_usd, 0) AS exportaciones_usd,
         coalesce(d.importaciones_usd, 0) AS importaciones_usd
  FROM calendario c
  LEFT JOIN ss2_grupo13.gold.comercio_diario d ON d.fecha = c.fecha
)
SELECT
  fecha,
  exportaciones_usd,
  round(AVG(exportaciones_usd) OVER w, 2) AS exportaciones_prom_7d_usd,
  importaciones_usd,
  round(AVG(importaciones_usd) OVER w, 2) AS importaciones_prom_7d_usd,
  COUNT(*) OVER w = 7 AS ventana_completa
FROM diario
WINDOW w AS (ORDER BY fecha ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)
ORDER BY fecha DESC;
