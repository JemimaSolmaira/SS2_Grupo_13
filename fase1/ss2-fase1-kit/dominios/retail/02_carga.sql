-- Carga inicial del dominio Retail: ventas de Distribuidora Quetzal
SET timezone TO 'America/Guatemala';

COPY oltp.departamento (id, codigo, nombre, region, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/departamento.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.municipio (id, codigo, nombre, departamento_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/municipio.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.tienda (id, codigo, nombre, municipio_id, formato, fecha_apertura, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/tienda.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.categoria (id, nombre, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/categoria.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.subcategoria (id, nombre, categoria_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/subcategoria.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.producto (id, codigo, nombre, marca, subcategoria_id, precio_lista, activo, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/producto.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.cliente (id, codigo, nombre, segmento, municipio_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/cliente.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.empleado (id, codigo, nombre, puesto, tienda_id, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/empleado.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.ticket (id, numero, fecha_hora, tienda_id, cliente_id, empleado_id, medio_pago, estado, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/ticket.csv' WITH (FORMAT csv, HEADER true);
COPY oltp.ticket_detalle (id, ticket_id, producto_id, cantidad, precio_unitario, descuento, creado_en, actualizado_en)
  FROM '/docker-entrypoint-initdb.d/datos/ticket_detalle.csv' WITH (FORMAT csv, HEADER true);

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
