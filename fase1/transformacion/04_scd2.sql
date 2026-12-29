-- =====================================================
-- SCD Tipo 2 - comercio_exterior (Grupo 13)
-- Atributos monitoreados:
--   dim_empresa.tamano
--   dim_pais.acuerdo_comercial
--
-- Orden de procesamiento:
-- 1. Validar duplicados.
-- 2. Insertar y actualizar versiones historicas.
-- 3. Reasignar llaves de los hechos.
-- 4. Eliminar versiones obsoletas.
-- =====================================================


-- =====================================================
-- DIMENSION EMPRESA
-- =====================================================

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM marts.dim_empresa
        GROUP BY empresa_id, vigente_desde
        HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION
            'Hay versiones duplicadas por fecha en marts.dim_empresa';
    END IF;
END $$;


-- Insertar y actualizar versiones historicas de empresas.

MERGE INTO marts.dim_empresa d
USING staging.stg_empresa_historico s
ON d.empresa_id = s.empresa_id
   AND d.vigente_desde = s.vigente_desde

WHEN MATCHED AND (
    d.codigo IS DISTINCT FROM s.codigo OR
    d.razon_social IS DISTINCT FROM s.razon_social OR
    d.municipio_id IS DISTINCT FROM s.municipio_id OR
    d.tamano IS DISTINCT FROM s.tamano OR
    d.sector IS DISTINCT FROM s.sector OR
    d.vigente_hasta IS DISTINCT FROM s.vigente_hasta OR
    d.es_actual IS DISTINCT FROM s.es_actual
) THEN UPDATE SET
    codigo = s.codigo,
    razon_social = s.razon_social,
    municipio_id = s.municipio_id,
    tamano = s.tamano,
    sector = s.sector,
    vigente_hasta = s.vigente_hasta,
    es_actual = s.es_actual

WHEN NOT MATCHED THEN INSERT (
    empresa_id,
    codigo,
    razon_social,
    municipio_id,
    tamano,
    sector,
    vigente_desde,
    vigente_hasta,
    es_actual
) VALUES (
    s.empresa_id,
    s.codigo,
    s.razon_social,
    s.municipio_id,
    s.tamano,
    s.sector,
    s.vigente_desde,
    s.vigente_hasta,
    s.es_actual
);


-- =====================================================
-- DIMENSION PAIS
-- =====================================================

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM marts.dim_pais
        GROUP BY pais_id, vigente_desde
        HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION
            'Hay versiones duplicadas por fecha en marts.dim_pais';
    END IF;
END $$;


-- Insertar y actualizar versiones historicas de paises.

MERGE INTO marts.dim_pais d
USING staging.stg_pais_historico s
ON d.pais_id = s.pais_id
   AND d.vigente_desde = s.vigente_desde

WHEN MATCHED AND (
    d.codigo_iso IS DISTINCT FROM s.codigo_iso OR
    d.nombre IS DISTINCT FROM s.nombre OR
    d.region IS DISTINCT FROM s.region OR
    d.acuerdo_comercial IS DISTINCT FROM s.acuerdo_comercial OR
    d.vigente_hasta IS DISTINCT FROM s.vigente_hasta OR
    d.es_actual IS DISTINCT FROM s.es_actual
) THEN UPDATE SET
    codigo_iso = s.codigo_iso,
    nombre = s.nombre,
    region = s.region,
    acuerdo_comercial = s.acuerdo_comercial,
    vigente_hasta = s.vigente_hasta,
    es_actual = s.es_actual

WHEN NOT MATCHED THEN INSERT (
    pais_id,
    codigo_iso,
    nombre,
    region,
    acuerdo_comercial,
    vigente_desde,
    vigente_hasta,
    es_actual
) VALUES (
    s.pais_id,
    s.codigo_iso,
    s.nombre,
    s.region,
    s.acuerdo_comercial,
    s.vigente_desde,
    s.vigente_hasta,
    s.es_actual
);


-- =====================================================
-- REASIGNAR REFERENCIAS DE EMPRESAS
-- =====================================================

-- Seleccionar la version historica correspondiente
-- a la fecha de cada operacion comercial.

UPDATE marts.fact_operacion_comercio f
SET empresa_sk = nueva.empresa_sk

FROM marts.dim_empresa anterior

JOIN staging.stg_empresa_historico h
    ON h.empresa_id = anterior.empresa_id

JOIN marts.dim_empresa nueva
    ON nueva.empresa_id = h.empresa_id
   AND nueva.vigente_desde = h.vigente_desde

CROSS JOIN marts.dim_fecha fecha

WHERE f.empresa_sk = anterior.empresa_sk
  AND f.fecha_sk = fecha.fecha_sk
  AND fecha.fecha >= h.vigente_desde
  AND fecha.fecha < h.vigente_hasta
  AND f.empresa_sk IS DISTINCT FROM nueva.empresa_sk;


-- =====================================================
-- REASIGNAR REFERENCIAS DE PAISES
-- =====================================================

UPDATE marts.fact_operacion_comercio f
SET pais_sk = nueva.pais_sk

FROM marts.dim_pais anterior

JOIN staging.stg_pais_historico h
    ON h.pais_id = anterior.pais_id

JOIN marts.dim_pais nueva
    ON nueva.pais_id = h.pais_id
   AND nueva.vigente_desde = h.vigente_desde

CROSS JOIN marts.dim_fecha fecha

WHERE f.pais_sk = anterior.pais_sk
  AND f.fecha_sk = fecha.fecha_sk
  AND fecha.fecha >= h.vigente_desde
  AND fecha.fecha < h.vigente_hasta
  AND f.pais_sk IS DISTINCT FROM nueva.pais_sk;


-- =====================================================
-- VALIDAR REFERENCIAS ANTES DE ELIMINAR VERSIONES
-- =====================================================

DO $$
BEGIN

    IF EXISTS (
        SELECT 1
        FROM marts.dim_empresa d

        JOIN marts.fact_operacion_comercio f
            ON f.empresa_sk = d.empresa_sk

        WHERE NOT EXISTS (
            SELECT 1
            FROM staging.stg_empresa_historico s
            WHERE s.empresa_id = d.empresa_id
              AND s.vigente_desde = d.vigente_desde
        )
    ) THEN
        RAISE EXCEPTION
            'Existen versiones obsoletas de empresa con hechos sin reasignar';
    END IF;


    IF EXISTS (
        SELECT 1
        FROM marts.dim_pais d

        JOIN marts.fact_operacion_comercio f
            ON f.pais_sk = d.pais_sk

        WHERE NOT EXISTS (
            SELECT 1
            FROM staging.stg_pais_historico s
            WHERE s.pais_id = d.pais_id
              AND s.vigente_desde = d.vigente_desde
        )
    ) THEN
        RAISE EXCEPTION
            'Existen versiones obsoletas de pais con hechos sin reasignar';
    END IF;

END $$;


-- =====================================================
-- ELIMINAR VERSIONES OBSOLETAS DE EMPRESAS
-- =====================================================

DELETE FROM marts.dim_empresa d

WHERE NOT EXISTS (
    SELECT 1
    FROM staging.stg_empresa_historico s
    WHERE s.empresa_id = d.empresa_id
      AND s.vigente_desde = d.vigente_desde
);


-- =====================================================
-- ELIMINAR VERSIONES OBSOLETAS DE PAISES
-- =====================================================

DELETE FROM marts.dim_pais d

WHERE NOT EXISTS (
    SELECT 1
    FROM staging.stg_pais_historico s
    WHERE s.pais_id = d.pais_id
      AND s.vigente_desde = d.vigente_desde
);


-- =====================================================
-- FIN DEL PROCESAMIENTO SCD TIPO 2
-- =====================================================