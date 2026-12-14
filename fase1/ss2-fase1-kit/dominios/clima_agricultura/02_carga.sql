-- Carga inicial del dominio Clima y agricultura: estaciones meteorológicas y precios de mercado
SET timezone TO 'America/Guatemala';

COPY oltp.departamento (id, codigo, nombre, region, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/departamento.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.municipio (id, codigo, nombre, departamento_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/municipio.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.estacion (id, codigo, nombre, municipio_id, altitud_m, tipo, activa, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/estacion.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.lectura_diaria (id, estacion_id, fecha, temp_max_c, temp_min_c, precipitacion_mm, humedad_relativa, viento_kmh, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/lectura_diaria.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.mercado (id, nombre, municipio_id, tipo, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/mercado.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.producto_agricola (id, nombre, categoria, unidad_medida, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/producto_agricola.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.precio_mercado (id, fecha, mercado_id, producto_id, precio_minimo, precio_maximo, precio_frecuente, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/precio_mercado.csv' WITH (FORMAT csv, HEADER true);

-- Ajusta las secuencias de identidad al máximo id cargado.
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT table_name FROM information_schema.columns
           WHERE table_schema = 'oltp' AND column_name = 'id' AND is_identity = 'YES' LOOP
    EXECUTE format('SELECT setval(pg_get_serial_sequence(%L, %L), (SELECT coalesce(max(id), 1) FROM oltp.%I))',
                   'oltp.' || r.table_name, 'id', r.table_name);
  END LOOP;
END $$;

-- Triggers de actualizado_en en todas las tablas del esquema oltp.
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT table_name FROM information_schema.columns
           WHERE table_schema = 'oltp' AND column_name = 'actualizado_en' LOOP
    EXECUTE format('CREATE TRIGGER trg_%s_actualizado BEFORE UPDATE ON oltp.%I
                    FOR EACH ROW EXECUTE FUNCTION oltp.fn_marcar_actualizacion()', r.table_name, r.table_name);
  END LOOP;
END $$;

-- Publicación lista para la Fase 2 (Debezium). En la Fase 1 no se usa.
CREATE PUBLICATION ss2_publicacion FOR TABLES IN SCHEMA oltp;

ANALYZE;
