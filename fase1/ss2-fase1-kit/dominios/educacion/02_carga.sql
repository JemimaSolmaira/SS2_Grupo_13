-- Carga inicial del dominio Educación: matrícula y resultados
SET timezone TO 'America/Guatemala';

COPY oltp.departamento (id, codigo, nombre, region, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/departamento.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.municipio (id, codigo, nombre, departamento_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/municipio.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.grado (id, nivel, nombre, orden, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/grado.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.area_curricular (id, nombre, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/area_curricular.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.establecimiento (id, codigo, nombre, municipio_id, sector, area, jornada, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/establecimiento.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.estudiante (id, codigo_personal, sexo, fecha_nacimiento, municipio_residencia_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/estudiante.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.inscripcion (id, estudiante_id, establecimiento_id, grado_id, ciclo, fecha_inscripcion, estado, fecha_estado, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/inscripcion.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.calificacion (id, inscripcion_id, area_id, bimestre, nota, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/calificacion.csv' WITH (FORMAT csv, HEADER true);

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
