-- Calidad: reglas de negocio / conciliación
-- Devuelve una fila por regla; 0 violaciones = OK.

-- Conciliación FOB: staging (líneas de declaraciones presentes) vs hecho
SELECT 'FOB no cuadra (staging vs fact)' AS prueba, count(*) AS violaciones
FROM (
  SELECT
    (SELECT sum(l.valor_fob_usd)
     FROM staging.stg_declaracion_linea l
     JOIN staging.stg_declaracion d ON d.declaracion_id = l.declaracion_id) AS s,
    (SELECT sum(valor_fob_usd) FROM marts.fact_operacion_comercio) AS f
) x
WHERE s IS DISTINCT FROM f
UNION ALL
-- No debe haber FOB no positivo en el hecho (se rechaza en ingesta)
SELECT 'fact.valor_fob_usd no positivo', count(*)
FROM marts.fact_operacion_comercio
WHERE valor_fob_usd IS NULL OR valor_fob_usd <= 0
UNION ALL
-- Peso neto negativo no permitido (0 se convierte a NULL en staging)
SELECT 'fact.peso_neto_kg negativo', count(*)
FROM marts.fact_operacion_comercio
WHERE peso_neto_kg < 0
UNION ALL
-- Consistencia GTQ = USD * tasa (tolerancia por redondeo)
SELECT 'fact.valor_fob_gtq inconsistente', count(*)
FROM marts.fact_operacion_comercio
WHERE tasa_cambio IS NOT NULL
  AND valor_fob_gtq IS DISTINCT FROM round(valor_fob_usd * tasa_cambio, 2)
UNION ALL
-- Conteo de líneas conciliado
SELECT 'conteo lineas no cuadra (staging vs fact)', count(*)
FROM (
  SELECT
    (SELECT count(*)
     FROM staging.stg_declaracion_linea l
     JOIN staging.stg_declaracion d ON d.declaracion_id = l.declaracion_id) AS s,
    (SELECT count(*) FROM marts.fact_operacion_comercio) AS f
) x
WHERE s IS DISTINCT FROM f;
