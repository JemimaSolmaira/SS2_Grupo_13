-- =====================================================================
-- 01 - Exportaciones e importaciones FOB por mes, país y región
-- Pregunta de negocio:
--   ¿Cuánto se exporta e importa (FOB, en USD y en quetzales) cada mes,
--   por país y por región de destino/origen?
-- Indicadores:
--   exportaciones_fob_usd = SUM(valor_fob_usd) de líneas de exportación
--   importaciones_fob_usd = SUM(valor_fob_usd) de líneas de importación
--   *_gtq = mismo valor convertido con el tipo de cambio de la fecha de
--           la declaración (valor_fob_gtq, calculado en el mart)
-- Tablas: marts.fact_operacion_comercio, dim_fecha, dim_pais
-- Nota: dim_pais es SCD2; para región/nombre se usa la versión vigente
--       en la fecha del evento (la que apunta el hecho). La región no
--       cambia entre versiones, solo el acuerdo comercial.
-- =====================================================================

SELECT
    d.anio,
    d.mes,
    p.region,
    p.nombre                                                      AS pais,
    SUM(f.valor_fob_usd) FILTER (WHERE f.tipo_operacion = 'Exportación') AS exportaciones_fob_usd,
    SUM(f.valor_fob_usd) FILTER (WHERE f.tipo_operacion = 'Importación') AS importaciones_fob_usd,
    SUM(f.valor_fob_gtq) FILTER (WHERE f.tipo_operacion = 'Exportación') AS exportaciones_fob_gtq,
    SUM(f.valor_fob_gtq) FILTER (WHERE f.tipo_operacion = 'Importación') AS importaciones_fob_gtq,
    COUNT(DISTINCT f.numero_dua)                                  AS declaraciones
FROM marts.fact_operacion_comercio f
JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
JOIN marts.dim_pais  p ON p.pais_sk  = f.pais_sk
GROUP BY d.anio, d.mes, p.region, p.nombre
ORDER BY d.anio, d.mes, p.region, exportaciones_fob_usd DESC NULLS LAST;
