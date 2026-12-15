-- =====================================================================
-- 06 - Cumplimiento de la meta de exportaciones FOB mensual por capítulo
-- Pregunta de negocio (meta del dominio):
--   ¿Qué porcentaje de la meta mensual de exportaciones FOB por capítulo
--   SAC se está cumpliendo, y cómo va el acumulado del año?
-- Indicadores:
--   real_fob_usd      = SUM(valor_fob_usd) de exportaciones del mes
--   meta_fob_usd      = fact_meta_exportacion (datos/metas.csv)
--   cumplimiento_pct  = real / meta * 100   (no aditivo)
--   real_acum / meta_acum = SUM() OVER (PARTITION BY capitulo, anio
--                           ORDER BY mes)    (ventana)
-- Importante: el real se agrega a mes x capítulo ANTES de unirlo con la
-- meta, para no multiplicar la meta por cada línea de declaración.
-- Las metas cubren dic-2026 a dic-2027; los meses futuros muestran real 0.
-- =====================================================================

WITH real_mes AS (
    SELECT
        date_trunc('month', d.fecha)::date AS mes,
        p.capitulo,
        SUM(f.valor_fob_usd)               AS real_fob_usd
    FROM marts.fact_operacion_comercio f
    JOIN marts.dim_fecha        d ON d.fecha_sk    = f.fecha_sk
    JOIN marts.dim_producto_sac p ON p.producto_sk = f.producto_sk
    WHERE f.tipo_operacion = 'Exportación'
    GROUP BY 1, 2
),
meta_mes AS (
    SELECT
        d.fecha       AS mes,
        c.capitulo,
        m.meta_fob_usd
    FROM marts.fact_meta_exportacion m
    JOIN marts.dim_fecha        d ON d.fecha_sk    = m.fecha_sk
    JOIN marts.dim_capitulo_sac c ON c.capitulo_sk = m.capitulo_sk
)
SELECT
    m.mes,
    m.capitulo,
    m.meta_fob_usd,
    COALESCE(r.real_fob_usd, 0)                                         AS real_fob_usd,
    ROUND(100.0 * COALESCE(r.real_fob_usd, 0) / m.meta_fob_usd, 2)      AS cumplimiento_pct,
    SUM(COALESCE(r.real_fob_usd, 0)) OVER w                             AS real_acum_anio_usd,
    SUM(m.meta_fob_usd)              OVER w                             AS meta_acum_anio_usd,
    CASE
        WHEN COALESCE(r.real_fob_usd, 0) >= m.meta_fob_usd THEN 'Cumple'
        WHEN m.mes > CURRENT_DATE                          THEN 'Pendiente'
        WHEN m.mes = date_trunc('month', CURRENT_DATE)::date THEN 'En curso'
        ELSE 'No cumple'
    END                                                                 AS estado_meta
FROM meta_mes m
LEFT JOIN real_mes r ON r.mes = m.mes AND r.capitulo = m.capitulo
WINDOW w AS (PARTITION BY m.capitulo, EXTRACT(YEAR FROM m.mes) ORDER BY m.mes)
ORDER BY m.mes, m.capitulo;
