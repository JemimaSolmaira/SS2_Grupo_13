-- =====================================================================
-- 04 - Valor por aduana y medio de transporte
-- Pregunta de negocio:
--   ¿Por qué aduanas y medios de transporte pasa el valor del comercio
--   exterior, separado en exportación e importación?
-- Indicadores:
--   valor_fob_usd, flete_usd, seguro_usd (aditivos)
--   valor_cif_aprox_usd = FOB + flete + seguro (aproximación CIF)
--   participacion_pct   = valor de la combinación / total de su tipo
-- Tablas: marts.fact_operacion_comercio, dim_aduana, dim_medio_transporte
-- Nota: los medios de transporte con formato inconsistente en la fuente
--       se normalizaron en staging; los no reconocidos van a
--       'Desconocido' (transporte_sk = -1).
-- =====================================================================

SELECT
    f.tipo_operacion,
    a.nombre                                    AS aduana,
    a.tipo                                      AS tipo_aduana,
    t.medio_transporte,
    COUNT(DISTINCT f.numero_dua)                AS declaraciones,
    SUM(f.valor_fob_usd)                        AS valor_fob_usd,
    SUM(f.flete_usd)                            AS flete_usd,
    SUM(f.seguro_usd)                           AS seguro_usd,
    SUM(f.valor_fob_usd)
      + COALESCE(SUM(f.flete_usd), 0)
      + COALESCE(SUM(f.seguro_usd), 0)          AS valor_cif_aprox_usd,
    ROUND(100.0 * SUM(f.valor_fob_usd)
          / SUM(SUM(f.valor_fob_usd)) OVER (PARTITION BY f.tipo_operacion), 2) AS participacion_pct
FROM marts.fact_operacion_comercio f
JOIN marts.dim_aduana           a ON a.aduana_sk     = f.aduana_sk
JOIN marts.dim_medio_transporte t ON t.transporte_sk = f.transporte_sk
GROUP BY f.tipo_operacion, a.nombre, a.tipo, t.medio_transporte
ORDER BY f.tipo_operacion, valor_fob_usd DESC;
