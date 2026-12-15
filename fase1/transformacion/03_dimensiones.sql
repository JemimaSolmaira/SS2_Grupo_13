-- =====================================================
-- Carga de dimensiones (tipo 1 / estáticas) - comercio_exterior
-- Idempotente: se puede reejecutar.
-- =====================================================

-- Miembro desconocido para transporte (sk=-1) por si hiciera falta
INSERT INTO marts.dim_medio_transporte (transporte_sk, medio_transporte)
OVERRIDING SYSTEM VALUE
VALUES (-1, 'Desconocido')
ON CONFLICT DO NOTHING;

-- dim_fecha: calendario diario 2024-2027
INSERT INTO marts.dim_fecha (
  fecha_sk, fecha, anio, mes, nombre_mes, trimestre, dia_semana, nombre_dia
)
SELECT
  to_char(d, 'YYYYMMDD')::int                         AS fecha_sk,
  d::date                                             AS fecha,
  EXTRACT(YEAR FROM d)::smallint                      AS anio,
  EXTRACT(MONTH FROM d)::smallint                     AS mes,
  TRIM(to_char(d, 'TMMonth'))                         AS nombre_mes,
  EXTRACT(QUARTER FROM d)::smallint                   AS trimestre,
  EXTRACT(DOW FROM d)::smallint                       AS dia_semana,
  TRIM(to_char(d, 'TMDay'))                           AS nombre_dia
FROM generate_series('2024-01-01'::date, '2027-12-31'::date, interval '1 day') AS d
ON CONFLICT (fecha_sk) DO NOTHING;

-- dim_geografia (municipio + departamento + region) - tipo 1
MERGE INTO marts.dim_geografia g
USING (
  SELECT m.municipio_id,
         m.nombre    AS municipio,
         d.departamento_id,
         d.nombre    AS departamento,
         d.region
  FROM staging.stg_municipio m
  JOIN staging.stg_departamento d ON d.departamento_id = m.departamento_id
) s ON g.municipio_id = s.municipio_id
WHEN MATCHED AND (
  g.municipio     IS DISTINCT FROM s.municipio OR
  g.departamento  IS DISTINCT FROM s.departamento OR
  g.region        IS DISTINCT FROM s.region OR
  g.departamento_id IS DISTINCT FROM s.departamento_id
) THEN UPDATE SET
  municipio     = s.municipio,
  departamento_id = s.departamento_id,
  departamento  = s.departamento,
  region        = s.region
WHEN NOT MATCHED THEN INSERT (municipio_id, municipio, departamento_id, departamento, region)
  VALUES (s.municipio_id, s.municipio, s.departamento_id, s.departamento, s.region);

-- dim_producto_sac - tipo 1
MERGE INTO marts.dim_producto_sac d
USING staging.stg_producto_sac s ON d.producto_id = s.producto_id
WHEN MATCHED AND (
  d.codigo_sac  IS DISTINCT FROM s.codigo_sac OR
  d.descripcion IS DISTINCT FROM s.descripcion OR
  d.capitulo    IS DISTINCT FROM s.capitulo OR
  d.seccion     IS DISTINCT FROM s.seccion
) THEN UPDATE SET
  codigo_sac  = s.codigo_sac,
  descripcion = s.descripcion,
  capitulo    = s.capitulo,
  seccion     = s.seccion
WHEN NOT MATCHED THEN INSERT (producto_id, codigo_sac, descripcion, capitulo, seccion)
  VALUES (s.producto_id, s.codigo_sac, s.descripcion, s.capitulo, s.seccion);

-- dim_capitulo_sac (conformada, derivada de producto_sac) - tipo 1
MERGE INTO marts.dim_capitulo_sac d
USING (SELECT DISTINCT capitulo FROM staging.stg_producto_sac) s ON d.capitulo = s.capitulo
WHEN NOT MATCHED THEN INSERT (capitulo) VALUES (s.capitulo);

-- dim_aduana - tipo 1
MERGE INTO marts.dim_aduana d
USING staging.stg_aduana s ON d.aduana_id = s.aduana_id
WHEN MATCHED AND (
  d.codigo          IS DISTINCT FROM s.codigo OR
  d.nombre          IS DISTINCT FROM s.nombre OR
  d.tipo            IS DISTINCT FROM s.tipo OR
  d.departamento_id IS DISTINCT FROM s.departamento_id
) THEN UPDATE SET
  codigo          = s.codigo,
  nombre          = s.nombre,
  tipo            = s.tipo,
  departamento_id = s.departamento_id
WHEN NOT MATCHED THEN INSERT (aduana_id, codigo, nombre, tipo, departamento_id)
  VALUES (s.aduana_id, s.codigo, s.nombre, s.tipo, s.departamento_id);

-- dim_medio_transporte - tipo 1 (normalizado en staging)
MERGE INTO marts.dim_medio_transporte d
USING (SELECT DISTINCT medio_transporte FROM staging.stg_declaracion) s
   ON d.medio_transporte = s.medio_transporte
WHEN NOT MATCHED THEN INSERT (medio_transporte) VALUES (s.medio_transporte);
