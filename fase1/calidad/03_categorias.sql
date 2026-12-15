-- Calidad: dominios/categorías aceptadas
-- Devuelve una fila por regla; 0 violaciones = OK.

SELECT 'fact.tipo_operacion invalido' AS prueba, count(*) AS violaciones
FROM marts.fact_operacion_comercio
WHERE tipo_operacion NOT IN ('Exportación', 'Importación')
UNION ALL
SELECT 'fact.estado invalido', count(*)
FROM marts.fact_operacion_comercio
WHERE estado NOT IN ('Aceptada', 'Rectificada')
UNION ALL
SELECT 'fact.regimen invalido', count(*)
FROM marts.fact_operacion_comercio
WHERE regimen NOT IN ('Definitivo', 'Temporal', 'Zona franca')
UNION ALL
SELECT 'dim_empresa.tamano invalido', count(*)
FROM marts.dim_empresa
WHERE tamano NOT IN ('Micro', 'Pequeña', 'Mediana', 'Grande')
UNION ALL
SELECT 'dim_medio_transporte invalido', count(*)
FROM marts.dim_medio_transporte
WHERE medio_transporte NOT IN ('Marítimo', 'Terrestre', 'Aéreo', 'Desconocido')
UNION ALL
SELECT 'dim_aduana.tipo invalido', count(*)
FROM marts.dim_aduana
WHERE tipo NOT IN ('Marítima', 'Terrestre', 'Aérea')
UNION ALL
SELECT 'dim_pais.acuerdo_comercial vacio/nulo', count(*)
FROM marts.dim_pais
WHERE acuerdo_comercial IS NULL OR TRIM(acuerdo_comercial) = '';
