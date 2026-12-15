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
