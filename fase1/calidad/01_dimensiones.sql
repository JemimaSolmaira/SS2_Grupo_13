-- Calidad: dimensiones (sk duplicada, >1 versión actual por llave, llave natural nula)
-- Devuelve una fila por prueba; 0 violaciones = OK.

SELECT 'dim_fecha: sk duplicada' AS prueba, count(*) AS violaciones FROM (
  SELECT fecha_sk FROM marts.dim_fecha GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_fecha: fecha nula', count(*) FROM marts.dim_fecha WHERE fecha IS NULL
UNION ALL
SELECT 'dim_geografia: sk duplicada', count(*) FROM (
  SELECT geografia_sk FROM marts.dim_geografia GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_geografia: llave natural duplicada', count(*) FROM (
  SELECT municipio_id FROM marts.dim_geografia GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_geografia: llave natural nula', count(*) FROM marts.dim_geografia WHERE municipio_id IS NULL
UNION ALL
SELECT 'dim_pais: sk duplicada', count(*) FROM (
  SELECT pais_sk FROM marts.dim_pais GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_pais: >1 version actual por llave', count(*) FROM (
  SELECT pais_id FROM marts.dim_pais WHERE es_actual GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_pais: llave natural nula', count(*) FROM marts.dim_pais WHERE pais_id IS NULL
UNION ALL
SELECT 'dim_empresa: sk duplicada', count(*) FROM (
  SELECT empresa_sk FROM marts.dim_empresa GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_empresa: >1 version actual por llave', count(*) FROM (
  SELECT empresa_id FROM marts.dim_empresa WHERE es_actual GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_empresa: llave natural nula', count(*) FROM marts.dim_empresa WHERE empresa_id IS NULL
UNION ALL
SELECT 'dim_producto_sac: sk duplicada', count(*) FROM (
  SELECT producto_sk FROM marts.dim_producto_sac GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_producto_sac: llave natural duplicada', count(*) FROM (
  SELECT producto_id FROM marts.dim_producto_sac GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_producto_sac: llave natural nula', count(*) FROM marts.dim_producto_sac WHERE producto_id IS NULL
UNION ALL
SELECT 'dim_capitulo_sac: sk duplicada', count(*) FROM (
  SELECT capitulo_sk FROM marts.dim_capitulo_sac GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_capitulo_sac: capitulo nulo', count(*) FROM marts.dim_capitulo_sac WHERE capitulo IS NULL
UNION ALL
SELECT 'dim_aduana: sk duplicada', count(*) FROM (
  SELECT aduana_sk FROM marts.dim_aduana GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_aduana: llave natural duplicada', count(*) FROM (
  SELECT aduana_id FROM marts.dim_aduana GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_aduana: llave natural nula', count(*) FROM marts.dim_aduana WHERE aduana_id IS NULL
UNION ALL
SELECT 'dim_medio_transporte: sk duplicada', count(*) FROM (
  SELECT transporte_sk FROM marts.dim_medio_transporte GROUP BY 1 HAVING count(*) > 1) x
UNION ALL
SELECT 'dim_medio_transporte: medio nulo', count(*) FROM marts.dim_medio_transporte WHERE medio_transporte IS NULL;
