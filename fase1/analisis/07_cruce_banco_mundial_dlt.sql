-- Variante 2 (dlt): cruce de indicadores Banco Mundial (raw_api) con comercio exterior (marts)
-- Granularidad: indicador x anio (GT) vs exportaciones/importaciones anuales.

WITH comercio_anual AS (
  SELECT
    d.anio,
    SUM(CASE WHEN f.tipo_operacion = 'Exportación' THEN f.valor_fob_usd ELSE 0 END) AS exportaciones_fob_usd,
    SUM(CASE WHEN f.tipo_operacion = 'Importación' THEN f.valor_fob_usd ELSE 0 END) AS importaciones_fob_usd,
    SUM(CASE WHEN f.tipo_operacion = 'Exportación' THEN f.valor_fob_usd ELSE 0 END)
      - SUM(CASE WHEN f.tipo_operacion = 'Importación' THEN f.valor_fob_usd ELSE 0 END) AS balanza_comercial_usd
  FROM marts.fact_operacion_comercio f
  JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
  GROUP BY d.anio
),
wb AS (
  SELECT
    anio,
    MAX(CASE WHEN indicador = 'NY.GDP.MKTP.KD.ZG' THEN valor END) AS pib_crecimiento_pct,
    MAX(CASE WHEN indicador = 'FP.CPI.TOTL.ZG' THEN valor END)    AS inflacion_pct,
    MAX(CASE WHEN indicador = 'NE.EXP.GNFS.ZS' THEN valor END)    AS exportaciones_pct_pib_wb
  FROM raw_api.indicadores_gt
  GROUP BY anio
)
SELECT
  c.anio,
  c.exportaciones_fob_usd,
  c.importaciones_fob_usd,
  c.balanza_comercial_usd,
  w.pib_crecimiento_pct,
  w.inflacion_pct,
  w.exportaciones_pct_pib_wb
FROM comercio_anual c
LEFT JOIN wb w ON w.anio = c.anio
ORDER BY c.anio;
