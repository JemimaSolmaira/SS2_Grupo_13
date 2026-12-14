-- =====================================================
-- Metas de exportación - comercio_exterior (Grupo 13)
-- Granularidad: mes (primer día) x capítulo SAC
-- Fuente: datos/metas.csv (preparado por Integrante 03)
-- Columnas esperadas: mes,capitulo,meta_fob_usd
-- =====================================================

-- Tabla de aterrizaje para el CSV (se carga con COPY / tarea Python del DAG)
CREATE TABLE IF NOT EXISTS raw.metas (
  mes          date           NOT NULL,
  capitulo     varchar(60)    NOT NULL,
  meta_fob_usd numeric(16,2)  NOT NULL,
  _lote_id     text           NOT NULL DEFAULT 'manual',
  _fecha_extraccion timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- Staging de metas: tipado/normalización + última versión por (mes, capítulo)
CREATE OR REPLACE VIEW staging.stg_metas AS
SELECT
  date_trunc('month', mes)::date             AS mes,
  INITCAP(TRIM(capitulo))                    AS capitulo,
  meta_fob_usd
FROM (
  SELECT r.*,
         ROW_NUMBER() OVER (
           PARTITION BY date_trunc('month', mes)::date, INITCAP(TRIM(capitulo))
           ORDER BY _fecha_extraccion DESC, _lote_id DESC
         ) AS rn
  FROM raw.metas r
) x
WHERE rn = 1;

-- Validaciones básicas (deben dar 0 filas en operación normal)
-- 1) mes debe ser día 1
-- SELECT * FROM staging.stg_metas WHERE EXTRACT(DAY FROM mes) <> 1;
-- 2) sin duplicados por (mes, capitulo)
-- SELECT mes, capitulo, count(*) FROM staging.stg_metas GROUP BY 1,2 HAVING count(*) > 1;

-- Carga al mart (MERGE por mes x capítulo)
MERGE INTO marts.fact_meta_exportacion f
USING (
  SELECT d.fecha_sk,
         c.capitulo_sk,
         s.meta_fob_usd
  FROM staging.stg_metas s
  JOIN marts.dim_fecha d       ON d.fecha = s.mes
  JOIN marts.dim_capitulo_sac c ON c.capitulo = s.capitulo
) s ON f.fecha_sk = s.fecha_sk AND f.capitulo_sk = s.capitulo_sk
WHEN MATCHED AND f.meta_fob_usd IS DISTINCT FROM s.meta_fob_usd THEN
  UPDATE SET meta_fob_usd = s.meta_fob_usd
WHEN NOT MATCHED THEN
  INSERT (fecha_sk, capitulo_sk, meta_fob_usd)
  VALUES (s.fecha_sk, s.capitulo_sk, s.meta_fob_usd);
