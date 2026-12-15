-- =====================================================================
-- 05 - Exportaciones por tamaño de empresa vigente en la fecha de la
--      declaración (usa la dimensión SCD tipo 2)
-- Pregunta de negocio:
--   ¿Cuánto exportan las empresas según el tamaño que tenían cuando
--   hicieron la declaración, y cómo cambia el resultado si se usara el
--   tamaño actual?
-- Cómo funciona:
--   El hecho guarda empresa_sk de la versión de dim_empresa vigente en
--   la fecha de aceptación (vigente_desde <= fecha < vigente_hasta).
--   Agrupar por esa versión da el tamaño HISTÓRICO. Para el tamaño
--   ACTUAL se une por la llave natural (empresa_id) con es_actual.
-- Indicadores:
--   exportaciones_tamano_historico_usd, exportaciones_tamano_actual_usd,
--   diferencia_usd = histórico - actual (el total es igual; solo se
--   reasignan las ventas entre tamaños).
-- =====================================================================

WITH exportaciones AS (
    SELECT
        e.tamano          AS tamano_historico,
        ea.tamano         AS tamano_actual,
        f.valor_fob_usd
    FROM marts.fact_operacion_comercio f
    JOIN marts.dim_empresa e            -- versión vigente en la fecha del evento
      ON e.empresa_sk = f.empresa_sk
    JOIN marts.dim_empresa ea           -- versión actual de la misma empresa
      ON ea.empresa_id = e.empresa_id
     AND ea.es_actual
    WHERE f.tipo_operacion = 'Exportación'
),
historico AS (
    SELECT tamano_historico AS tamano, SUM(valor_fob_usd) AS fob_historico
    FROM exportaciones GROUP BY tamano_historico
),
actual AS (
    SELECT tamano_actual AS tamano, SUM(valor_fob_usd) AS fob_actual
    FROM exportaciones GROUP BY tamano_actual
)
SELECT
    COALESCE(tamano, 'TOTAL')                                    AS tamano,
    COALESCE(SUM(h.fob_historico), 0)                            AS exportaciones_tamano_historico_usd,
    COALESCE(SUM(a.fob_actual), 0)                               AS exportaciones_tamano_actual_usd,
    COALESCE(SUM(h.fob_historico), 0) - COALESCE(SUM(a.fob_actual), 0) AS diferencia_usd
FROM historico h
FULL JOIN actual a USING (tamano)
GROUP BY ROLLUP (tamano)
ORDER BY GROUPING(tamano), tamano;


-- Detalle de evidencia: empresas con más de una versión y lo que
-- exportaron con cada versión.
SELECT
    e.empresa_id,
    e.razon_social,
    e.tamano,
    e.vigente_desde,
    e.vigente_hasta,
    e.es_actual,
    COUNT(f.linea_id)                    AS lineas,
    COALESCE(SUM(f.valor_fob_usd), 0)    AS valor_fob_usd
FROM marts.dim_empresa e
LEFT JOIN marts.fact_operacion_comercio f
    ON f.empresa_sk = e.empresa_sk
   AND f.tipo_operacion = 'Exportación'
WHERE e.empresa_id IN (
    SELECT empresa_id FROM marts.dim_empresa GROUP BY empresa_id HAVING COUNT(*) > 1
)
GROUP BY e.empresa_id, e.razon_social, e.tamano, e.vigente_desde, e.vigente_hasta, e.es_actual
ORDER BY e.empresa_id, e.vigente_desde;
