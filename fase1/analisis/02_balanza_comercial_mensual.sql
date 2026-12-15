-- =====================================================================
-- 02 - Balanza comercial mensual (usa funciones de ventana)
-- Pregunta de negocio:
--   ¿Cuál es la balanza comercial de cada mes (exportaciones menos
--   importaciones), cómo varía respecto del mes anterior y cuál es el
--   acumulado del año?
-- Indicadores:
--   balanza_usd          = exportaciones_fob_usd - importaciones_fob_usd
--   variacion_mes_usd    = balanza_usd - LAG(balanza_usd)       (ventana)
--   balanza_acumulada    = SUM(balanza_usd) OVER (PARTITION BY anio
--                          ORDER BY mes)                       (ventana)
--   tasa_cobertura_pct   = exportaciones / importaciones * 100
-- Tablas: marts.fact_operacion_comercio, dim_fecha
-- =====================================================================

WITH mensual AS (
    SELECT
        d.anio,
        d.mes,
        SUM(f.valor_fob_usd) FILTER (WHERE f.tipo_operacion = 'Exportación') AS exportaciones_fob_usd,
        SUM(f.valor_fob_usd) FILTER (WHERE f.tipo_operacion = 'Importación') AS importaciones_fob_usd
    FROM marts.fact_operacion_comercio f
    JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
    GROUP BY d.anio, d.mes
),
balanza AS (
    SELECT
        anio,
        mes,
        COALESCE(exportaciones_fob_usd, 0) AS exportaciones_fob_usd,
        COALESCE(importaciones_fob_usd, 0) AS importaciones_fob_usd,
        COALESCE(exportaciones_fob_usd, 0) - COALESCE(importaciones_fob_usd, 0) AS balanza_usd
    FROM mensual
)
SELECT
    anio,
    mes,
    exportaciones_fob_usd,
    importaciones_fob_usd,
    balanza_usd,
    balanza_usd - LAG(balanza_usd) OVER (ORDER BY anio, mes)          AS variacion_mes_usd,
    SUM(balanza_usd) OVER (PARTITION BY anio ORDER BY mes)            AS balanza_acumulada_anio_usd,
    ROUND(100.0 * exportaciones_fob_usd / NULLIF(importaciones_fob_usd, 0), 2) AS tasa_cobertura_pct
FROM balanza
ORDER BY anio, mes;
