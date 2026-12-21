-- Pregunta: ¿cuánto llevamos exportado, importado y de balanza en el mes, día a día?
-- Fuente:   gold.comercio_diario (una fila por día de aceptación con operaciones).
-- Ventana:  SUM(...) OVER, particionada por mes; el acumulado reinicia el día 1.
-- Nota:     coalesce a 0 porque un día sin exportaciones llega como NULL, no como 0.
SELECT
  trunc(fecha, 'MM') AS mes,
  fecha,
  coalesce(exportaciones_usd, 0) AS exportaciones_usd,
  coalesce(importaciones_usd, 0) AS importaciones_usd,
  SUM(coalesce(exportaciones_usd, 0)) OVER w AS exportaciones_acum_usd,
  SUM(coalesce(importaciones_usd, 0)) OVER w AS importaciones_acum_usd,
  SUM(balanza_usd) OVER w AS balanza_acum_usd,
  SUM(balanza_gtq) OVER w AS balanza_acum_gtq
FROM ss2_grupo13.gold.comercio_diario
WINDOW w AS (PARTITION BY trunc(fecha, 'MM') ORDER BY fecha
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
ORDER BY fecha DESC;
