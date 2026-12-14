-- =====================================================
-- SCD Tipo 2 - comercio_exterior (Grupo 13)
-- Atributos monitoreados:
--   dim_empresa.tamano
--   dim_pais.acuerdo_comercial
-- Patrón: dos MERGE (cerrar versión vigente cambiada, luego insertar nueva)
-- Política: primera versión desde 2024-01-01; cambios desde actualizado_en::date.
-- Idempotente: sin cambio de atributo no se crea versión.
-- =====================================================

-- =========================
-- dim_empresa (SCD2: tamano)
-- =========================

-- Paso 1: cerrar la versión vigente si el atributo cambió
MERGE INTO marts.dim_empresa d
USING staging.stg_empresa s
   ON d.empresa_id = s.empresa_id AND d.es_actual
WHEN MATCHED AND d.tamano IS DISTINCT FROM s.tamano THEN
  UPDATE SET vigente_hasta = GREATEST(s.actualizado_en::date, d.vigente_desde),
             es_actual     = false;

-- Paso 2: insertar la versión nueva (o la primera, si la entidad no existe)
MERGE INTO marts.dim_empresa d
USING (
  SELECT s.*,
         COALESCE((SELECT max(x.vigente_hasta) FROM marts.dim_empresa x
                   WHERE x.empresa_id = s.empresa_id), DATE '2024-01-01') AS desde
  FROM staging.stg_empresa s
) s
   ON d.empresa_id = s.empresa_id AND d.es_actual
WHEN NOT MATCHED THEN
  INSERT (empresa_id, codigo, razon_social, municipio_id, tamano, sector,
          vigente_desde, vigente_hasta, es_actual)
  VALUES (s.empresa_id, s.codigo, s.razon_social, s.municipio_id, s.tamano, s.sector,
          s.desde, DATE '9999-12-31', true);

-- =========================
-- dim_pais (SCD2: acuerdo_comercial)
-- =========================

-- Paso 1: cerrar la versión vigente si el atributo cambió
MERGE INTO marts.dim_pais d
USING staging.stg_pais s
   ON d.pais_id = s.pais_id AND d.es_actual
WHEN MATCHED AND d.acuerdo_comercial IS DISTINCT FROM s.acuerdo_comercial THEN
  UPDATE SET vigente_hasta = GREATEST(s.actualizado_en::date, d.vigente_desde),
             es_actual     = false;

-- Paso 2: insertar la versión nueva (o la primera, si la entidad no existe)
MERGE INTO marts.dim_pais d
USING (
  SELECT s.*,
         COALESCE((SELECT max(x.vigente_hasta) FROM marts.dim_pais x
                   WHERE x.pais_id = s.pais_id), DATE '2024-01-01') AS desde
  FROM staging.stg_pais s
) s
   ON d.pais_id = s.pais_id AND d.es_actual
WHEN NOT MATCHED THEN
  INSERT (pais_id, codigo_iso, nombre, region, acuerdo_comercial,
          vigente_desde, vigente_hasta, es_actual)
  VALUES (s.pais_id, s.codigo_iso, s.nombre, s.region, s.acuerdo_comercial,
          s.desde, DATE '9999-12-31', true);
