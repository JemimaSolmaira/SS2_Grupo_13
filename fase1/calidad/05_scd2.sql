
-- Calidad: SCD2
-- Vigencias sin traslape, duración positiva
-- y exactamente una versión actual por llave.
-- Devuelve una fila por regla; 0 violaciones = OK.

-- ==========================================
-- DIMENSION EMPRESA
-- ==========================================

SELECT 'dim_empresa: vigencias traslapadas' AS prueba,
       COUNT(*) AS violaciones
FROM marts.dim_empresa a
JOIN marts.dim_empresa b
  ON a.empresa_id = b.empresa_id
 AND a.empresa_sk < b.empresa_sk
 AND a.vigente_desde < b.vigente_hasta
 AND b.vigente_desde < a.vigente_hasta

UNION ALL

SELECT 'dim_empresa: vigencia sin duracion positiva',
       COUNT(*)
FROM marts.dim_empresa
WHERE vigente_hasta <= vigente_desde

UNION ALL

SELECT 'dim_empresa: debe tener exactamente una version actual',
       COUNT(*)
FROM (
    SELECT empresa_id
    FROM marts.dim_empresa
    GROUP BY empresa_id
    HAVING COUNT(*) FILTER (WHERE es_actual) <> 1
) x

UNION ALL

SELECT 'dim_empresa: version actual sin fecha abierta',
       COUNT(*)
FROM marts.dim_empresa
WHERE es_actual
  AND vigente_hasta <> DATE '9999-12-31'

UNION ALL

-- ==========================================
-- DIMENSION PAIS
-- ==========================================

SELECT 'dim_pais: vigencias traslapadas',
       COUNT(*)
FROM marts.dim_pais a
JOIN marts.dim_pais b
  ON a.pais_id = b.pais_id
 AND a.pais_sk < b.pais_sk
 AND a.vigente_desde < b.vigente_hasta
 AND b.vigente_desde < a.vigente_hasta

UNION ALL

SELECT 'dim_pais: vigencia sin duracion positiva',
       COUNT(*)
FROM marts.dim_pais
WHERE vigente_hasta <= vigente_desde

UNION ALL

SELECT 'dim_pais: debe tener exactamente una version actual',
       COUNT(*)
FROM (
    SELECT pais_id
    FROM marts.dim_pais
    GROUP BY pais_id
    HAVING COUNT(*) FILTER (WHERE es_actual) <> 1
) x

UNION ALL

SELECT 'dim_pais: version actual sin fecha abierta',
       COUNT(*)
FROM marts.dim_pais
WHERE es_actual
  AND vigente_hasta <> DATE '9999-12-31';
