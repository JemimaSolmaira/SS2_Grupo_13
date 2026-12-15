-- Calidad: SCD2 (vigencias sin traslape y una sola versión actual por llave)
-- Devuelve una fila por regla; 0 violaciones = OK.

SELECT 'dim_empresa: vigencias traslapadas' AS prueba, count(*) AS violaciones
FROM marts.dim_empresa a
JOIN marts.dim_empresa b
  ON a.empresa_id = b.empresa_id AND a.empresa_sk < b.empresa_sk
 AND a.vigente_desde < b.vigente_hasta AND b.vigente_desde < a.vigente_hasta
UNION ALL
SELECT 'dim_empresa: vigente_hasta < vigente_desde', count(*)
FROM marts.dim_empresa
WHERE vigente_hasta < vigente_desde
UNION ALL
SELECT 'dim_empresa: >1 version actual por llave', count(*)
FROM (
  SELECT empresa_id FROM marts.dim_empresa WHERE es_actual GROUP BY 1 HAVING count(*) > 1
) x
UNION ALL
SELECT 'dim_empresa: version actual sin fecha abierta', count(*)
FROM marts.dim_empresa
WHERE es_actual AND vigente_hasta <> DATE '9999-12-31'
UNION ALL
SELECT 'dim_pais: vigencias traslapadas', count(*)
FROM marts.dim_pais a
JOIN marts.dim_pais b
  ON a.pais_id = b.pais_id AND a.pais_sk < b.pais_sk
 AND a.vigente_desde < b.vigente_hasta AND b.vigente_desde < a.vigente_hasta
UNION ALL
SELECT 'dim_pais: vigente_hasta < vigente_desde', count(*)
FROM marts.dim_pais
WHERE vigente_hasta < vigente_desde
UNION ALL
SELECT 'dim_pais: >1 version actual por llave', count(*)
FROM (
  SELECT pais_id FROM marts.dim_pais WHERE es_actual GROUP BY 1 HAVING count(*) > 1
) x
UNION ALL
SELECT 'dim_pais: version actual sin fecha abierta', count(*)
FROM marts.dim_pais
WHERE es_actual AND vigente_hasta <> DATE '9999-12-31';
