-- Carga inicial del dominio Comercio exterior: exportaciones e importaciones
SET timezone TO 'America/Guatemala';

COPY oltp.departamento (id, codigo, nombre, region, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/departamento.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.municipio (id, codigo, nombre, departamento_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/municipio.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.pais (id, codigo_iso, nombre, region, acuerdo_comercial, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/pais.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.aduana (id, codigo, nombre, tipo, departamento_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/aduana.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.producto_sac (id, codigo_sac, descripcion, capitulo, seccion, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/producto_sac.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.empresa (id, codigo, razon_social, municipio_id, tamano, sector, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/empresa.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.tipo_cambio (fecha, tasa_referencia, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/tipo_cambio.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.declaracion (id, numero_dua, fecha_aceptacion, tipo_operacion, empresa_id, aduana_id, pais_id, regimen, medio_transporte, estado, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/declaracion.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.declaracion_linea (id, declaracion_id, numero_linea, producto_id, peso_neto_kg, unidad, valor_fob_usd, flete_usd, seguro_usd, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/declaracion_linea.csv' WITH (FORMAT csv, HEADER true);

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
