CREATE SCHEMA IF NOT EXISTS staging;

-- =====================================================
-- Staging: última versión por llave natural + limpieza
-- Dominio: comercio_exterior (Grupo 13)
-- =====================================================

CREATE OR REPLACE VIEW staging.stg_departamento AS
SELECT id AS departamento_id,
       TRIM(codigo)                          AS codigo,
       INITCAP(TRIM(nombre))                 AS nombre,
       INITCAP(TRIM(region))                 AS region,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.departamento r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_municipio AS
SELECT id AS municipio_id,
       TRIM(codigo)                          AS codigo,
       INITCAP(TRIM(nombre))                 AS nombre,
       departamento_id,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.municipio r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_pais AS
SELECT id AS pais_id,
       UPPER(TRIM(codigo_iso))               AS codigo_iso,
       INITCAP(TRIM(nombre))                 AS nombre,
       INITCAP(TRIM(region))                 AS region,
       TRIM(acuerdo_comercial)               AS acuerdo_comercial,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.pais r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_aduana AS
SELECT id AS aduana_id,
       TRIM(codigo)                          AS codigo,
       INITCAP(TRIM(nombre))                 AS nombre,
       INITCAP(TRIM(tipo))                   AS tipo,
       departamento_id,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.aduana r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_producto_sac AS
SELECT id AS producto_id,
       TRIM(codigo_sac)                      AS codigo_sac,
       TRIM(descripcion)                     AS descripcion,
       INITCAP(TRIM(capitulo))               AS capitulo,
       INITCAP(TRIM(seccion))                AS seccion,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.producto_sac r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_empresa AS
SELECT id AS empresa_id,
       TRIM(codigo)                          AS codigo,
       INITCAP(TRIM(razon_social))           AS razon_social,
       municipio_id,
       INITCAP(TRIM(tamano))                 AS tamano,
       INITCAP(TRIM(sector))                 AS sector,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.empresa r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_tipo_cambio AS
SELECT fecha,
       tasa_referencia,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY fecha
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.tipo_cambio r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_declaracion AS
SELECT id AS declaracion_id,
       TRIM(numero_dua)                    AS numero_dua,
       fecha_aceptacion,
       TRIM(tipo_operacion)                AS tipo_operacion,
       empresa_id,
       aduana_id,
       pais_id,
       TRIM(regimen)                       AS regimen,
       CASE LOWER(TRANSLATE(TRIM(medio_transporte), 'áéíóúÁÉÍÓÚ', 'aeiouAEIOU'))
            WHEN 'maritimo'   THEN 'Marítimo'
            WHEN 'terrestre'  THEN 'Terrestre'
            WHEN 'aereo'      THEN 'Aéreo'
            ELSE 'Desconocido' END         AS medio_transporte,
       TRIM(estado)                        AS estado,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.declaracion r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_declaracion_linea AS
SELECT id AS linea_id,
       declaracion_id,
       numero_linea,
       producto_id,
       NULLIF(peso_neto_kg, 0)                         AS peso_neto_kg,   -- 0 = dato faltante
       CASE WHEN UPPER(TRIM(unidad)) IN ('KG','KGS','KILOGRAMOS') THEN 'KG'
            ELSE UPPER(TRIM(unidad)) END               AS unidad,
       valor_fob_usd,
       flete_usd,
       seguro_usd,
       creado_en,
       actualizado_en
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (PARTITION BY id
           ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS rn
  FROM raw.declaracion_linea r) x
WHERE rn = 1;

CREATE OR REPLACE VIEW staging.stg_empresa_historico AS
WITH base AS (
    SELECT id AS empresa_id,
           TRIM(codigo) AS codigo,
           INITCAP(TRIM(razon_social)) AS razon_social,
           municipio_id AS municipio_id,
           INITCAP(TRIM(tamano)) AS tamano,
           INITCAP(TRIM(sector)) AS sector,
           actualizado_en, _fecha_extraccion, _lote_id,
           GREATEST(DATE '2024-01-01',
             (actualizado_en AT TIME ZONE 'America/Guatemala')::date) AS dia
    FROM raw.empresa
), orden AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY empresa_id
             ORDER BY actualizado_en, _fecha_extraccion, _lote_id) AS primero,
           ROW_NUMBER() OVER (PARTITION BY empresa_id, dia
             ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS ultimo_dia
    FROM base
), candidatos AS (
    SELECT empresa_id, codigo, razon_social, municipio_id, tamano, sector, DATE '2024-01-01' AS desde, 0 AS prioridad
    FROM orden WHERE primero = 1
    UNION ALL
    SELECT empresa_id, codigo, razon_social, municipio_id, tamano, sector, dia AS desde, 1 AS prioridad
    FROM orden WHERE ultimo_dia = 1
), por_fecha AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY empresa_id, desde ORDER BY prioridad DESC) AS rn
    FROM candidatos
), comparados AS (
    SELECT *, LAG(tamano) OVER (PARTITION BY empresa_id ORDER BY desde) AS anterior,
           ROW_NUMBER() OVER (PARTITION BY empresa_id ORDER BY desde) AS posicion
    FROM por_fecha WHERE rn = 1
), cambios AS (
    SELECT * FROM comparados
    WHERE posicion = 1 OR tamano IS DISTINCT FROM anterior
), vigencias AS (
    SELECT *, LEAD(desde) OVER (PARTITION BY empresa_id ORDER BY desde) AS siguiente
    FROM cambios
)
SELECT empresa_id, codigo, razon_social, municipio_id, tamano, sector, desde AS vigente_desde,
       COALESCE(siguiente, DATE '9999-12-31') AS vigente_hasta,
       siguiente IS NULL AS es_actual
FROM vigencias;

-- pais: historial diario de cambios observados en RAW.
CREATE OR REPLACE VIEW staging.stg_pais_historico AS
WITH base AS (
    SELECT id AS pais_id,
           UPPER(TRIM(codigo_iso)) AS codigo_iso,
           INITCAP(TRIM(nombre)) AS nombre,
           INITCAP(TRIM(region)) AS region,
           TRIM(acuerdo_comercial) AS acuerdo_comercial,
           actualizado_en, _fecha_extraccion, _lote_id,
           GREATEST(DATE '2024-01-01',
             (actualizado_en AT TIME ZONE 'America/Guatemala')::date) AS dia
    FROM raw.pais
), orden AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY pais_id
             ORDER BY actualizado_en, _fecha_extraccion, _lote_id) AS primero,
           ROW_NUMBER() OVER (PARTITION BY pais_id, dia
             ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC) AS ultimo_dia
    FROM base
), candidatos AS (
    SELECT pais_id, codigo_iso, nombre, region, acuerdo_comercial, DATE '2024-01-01' AS desde, 0 AS prioridad
    FROM orden WHERE primero = 1
    UNION ALL
    SELECT pais_id, codigo_iso, nombre, region, acuerdo_comercial, dia AS desde, 1 AS prioridad
    FROM orden WHERE ultimo_dia = 1
), por_fecha AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY pais_id, desde ORDER BY prioridad DESC) AS rn
    FROM candidatos
), comparados AS (
    SELECT *, LAG(acuerdo_comercial) OVER (PARTITION BY pais_id ORDER BY desde) AS anterior,
           ROW_NUMBER() OVER (PARTITION BY pais_id ORDER BY desde) AS posicion
    FROM por_fecha WHERE rn = 1
), cambios AS (
    SELECT * FROM comparados
    WHERE posicion = 1 OR acuerdo_comercial IS DISTINCT FROM anterior
), vigencias AS (
    SELECT *, LEAD(desde) OVER (PARTITION BY pais_id ORDER BY desde) AS siguiente
    FROM cambios
)
SELECT pais_id, codigo_iso, nombre, region, acuerdo_comercial, desde AS vigente_desde,
       COALESCE(siguiente, DATE '9999-12-31') AS vigente_hasta,
       siguiente IS NULL AS es_actual
FROM vigencias;
