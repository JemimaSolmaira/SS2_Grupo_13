-- =====================================================================
-- 03 - Capítulos SAC con mayor valor y peso exportado (ventana RANK)
-- Pregunta de negocio:
--   ¿Qué capítulos SAC concentran el mayor valor FOB y el mayor peso
--   exportado cada año, y qué participación tienen del total?
-- Indicadores:
--   valor_fob_usd, peso_neto_kg       (aditivos)
--   participacion_valor_pct           = valor del capítulo / total del año
--   rank_valor, rank_peso             = RANK() por año           (ventana)
--   usd_por_kg                        = valor / peso (no aditivo, se
--                                       recalcula, no se suma)
-- Tablas: marts.fact_operacion_comercio, dim_fecha, dim_producto_sac
-- Nota: peso_neto_kg es NULL cuando la fuente traía 0 (dato faltante);
--       SUM ignora esos NULL.
-- =====================================================================

WITH por_capitulo AS (
    SELECT
        d.anio,
        p.capitulo,
        SUM(f.valor_fob_usd) AS valor_fob_usd,
        SUM(f.peso_neto_kg)  AS peso_neto_kg
    FROM marts.fact_operacion_comercio f
    JOIN marts.dim_fecha        d ON d.fecha_sk    = f.fecha_sk
    JOIN marts.dim_producto_sac p ON p.producto_sk = f.producto_sk
    WHERE f.tipo_operacion = 'Exportación'
    GROUP BY d.anio, p.capitulo
)
SELECT
    anio,
    capitulo,
    valor_fob_usd,
    peso_neto_kg,
    ROUND(100.0 * valor_fob_usd / SUM(valor_fob_usd) OVER (PARTITION BY anio), 2) AS participacion_valor_pct,
    RANK() OVER (PARTITION BY anio ORDER BY valor_fob_usd DESC)               AS rank_valor,
    RANK() OVER (PARTITION BY anio ORDER BY peso_neto_kg DESC NULLS LAST)     AS rank_peso,
    ROUND(valor_fob_usd / NULLIF(peso_neto_kg, 0), 2)                         AS usd_por_kg
FROM por_capitulo
ORDER BY anio, rank_valor;
