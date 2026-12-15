-- Calidad: integridad referencial hecho -> dimensiones
-- Devuelve una fila por FK; 0 violaciones = OK.

SELECT 'fact_operacion_comercio -> dim_fecha' AS prueba, count(*) AS violaciones
FROM marts.fact_operacion_comercio f
LEFT JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
WHERE d.fecha_sk IS NULL
UNION ALL
SELECT 'fact_operacion_comercio -> dim_geografia', count(*)
FROM marts.fact_operacion_comercio f
LEFT JOIN marts.dim_geografia d ON d.geografia_sk = f.geografia_sk
WHERE d.geografia_sk IS NULL
UNION ALL
SELECT 'fact_operacion_comercio -> dim_pais', count(*)
FROM marts.fact_operacion_comercio f
LEFT JOIN marts.dim_pais d ON d.pais_sk = f.pais_sk
WHERE d.pais_sk IS NULL
UNION ALL
SELECT 'fact_operacion_comercio -> dim_empresa', count(*)
FROM marts.fact_operacion_comercio f
LEFT JOIN marts.dim_empresa d ON d.empresa_sk = f.empresa_sk
WHERE d.empresa_sk IS NULL
UNION ALL
SELECT 'fact_operacion_comercio -> dim_producto_sac', count(*)
FROM marts.fact_operacion_comercio f
LEFT JOIN marts.dim_producto_sac d ON d.producto_sk = f.producto_sk
WHERE d.producto_sk IS NULL
UNION ALL
SELECT 'fact_operacion_comercio -> dim_aduana', count(*)
FROM marts.fact_operacion_comercio f
LEFT JOIN marts.dim_aduana d ON d.aduana_sk = f.aduana_sk
WHERE d.aduana_sk IS NULL
UNION ALL
SELECT 'fact_operacion_comercio -> dim_medio_transporte', count(*)
FROM marts.fact_operacion_comercio f
LEFT JOIN marts.dim_medio_transporte d ON d.transporte_sk = f.transporte_sk
WHERE d.transporte_sk IS NULL
UNION ALL
SELECT 'fact_meta_exportacion -> dim_fecha', count(*)
FROM marts.fact_meta_exportacion f
LEFT JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
WHERE d.fecha_sk IS NULL
UNION ALL
SELECT 'fact_meta_exportacion -> dim_capitulo_sac', count(*)
FROM marts.fact_meta_exportacion f
LEFT JOIN marts.dim_capitulo_sac d ON d.capitulo_sk = f.capitulo_sk
WHERE d.capitulo_sk IS NULL
UNION ALL
SELECT 'fact_tipo_cambio -> dim_fecha', count(*)
FROM marts.fact_tipo_cambio f
LEFT JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
WHERE d.fecha_sk IS NULL;
