-- Carga inicial del dominio Estadísticas vitales: nacimientos y defunciones
SET timezone TO 'America/Guatemala';

COPY oltp.departamento (id, codigo, nombre, region, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/departamento.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.municipio (id, codigo, nombre, departamento_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/municipio.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.oficina_registro (id, codigo, nombre, municipio_id, tipo, modalidad, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/oficina_registro.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.establecimiento_salud (id, codigo, nombre, municipio_id, tipo, nivel_atencion, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/establecimiento_salud.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.causa_defuncion (id, codigo_cie10, descripcion, capitulo, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/causa_defuncion.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.nacimiento (id, numero_partida, fecha_ocurrencia, fecha_registro, oficina_id, municipio_residencia_id, establecimiento_id, sexo, peso_gramos, semanas_gestacion, tipo_parto, via_parto, asistencia, edad_madre, estado, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/nacimiento.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.defuncion (id, numero_partida, fecha_ocurrencia, fecha_registro, oficina_id, municipio_residencia_id, establecimiento_id, sexo, edad_anios, causa_id, sitio, asistencia_medica, estado, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/defuncion.csv' WITH (FORMAT csv, HEADER true);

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
