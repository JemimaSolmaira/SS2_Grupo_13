-- =====================================================================
-- Simulador de transacciones. Uso:
--   CALL sim.simular();        -- 20 operaciones
--   CALL sim.simular(200);     -- 200 operaciones
-- Mezcla aproximada: 65 % inserciones, 23 % actualizaciones de hechos,
-- 7 % cambios en entidades descriptivas (útiles para SCD tipo 2) y 5 % borrados.
-- Algunas inserciones traen problemas de calidad, como en un sistema real.
-- Cada operación queda en sim.bitacora.
-- =====================================================================
SET timezone TO 'America/Guatemala';

CREATE TABLE sim.bitacora (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ejecutado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  operacion    varchar(10) NOT NULL,
  tabla        varchar(60) NOT NULL,
  llave        text        NOT NULL,
  detalle      text
);

CREATE FUNCTION sim.entre(a integer, b integer) RETURNS integer LANGUAGE sql VOLATILE AS
$$ SELECT a + floor(random() * (b - a + 1))::integer $$;

CREATE FUNCTION sim.uno_de(opciones text[]) RETURNS text LANGUAGE sql VOLATILE AS
$$ SELECT opciones[1 + floor(random() * array_length(opciones, 1))::integer] $$;

CREATE FUNCTION sim.sucio(p numeric DEFAULT 0.04) RETURNS boolean LANGUAGE sql VOLATILE AS
$$ SELECT random() < p $$;

CREATE PROCEDURE sim.registrar(p_op text, p_tabla text, p_llave text, p_detalle text DEFAULT NULL)
LANGUAGE sql AS $$ INSERT INTO sim.bitacora (operacion, tabla, llave, detalle) VALUES (p_op, p_tabla, p_llave, p_detalle) $$;

CREATE PROCEDURE sim.insertar() LANGUAGE plpgsql AS $$
DECLARE v_tienda record; v_id integer; v_prod record; v_cant integer; v_desc numeric;
BEGIN
  SELECT t.id, t.codigo INTO v_tienda FROM oltp.tienda t ORDER BY random() LIMIT 1;
  INSERT INTO oltp.ticket (numero, fecha_hora, tienda_id, cliente_id, empleado_id, medio_pago, estado)
  VALUES ('TK-' || v_tienda.codigo || '-S' || lpad(nextval(pg_get_serial_sequence('oltp.ticket','id'))::text, 7, '0'),
          now(), v_tienda.id,
          CASE WHEN random() < 0.55 THEN (SELECT id FROM oltp.cliente ORDER BY random() LIMIT 1) END,
          (SELECT id FROM oltp.empleado WHERE tienda_id = v_tienda.id ORDER BY random() LIMIT 1),
          CASE WHEN sim.sucio() THEN sim.uno_de(ARRAY['efectivo','TARJETA','Efect.'])
               ELSE sim.uno_de(ARRAY['Efectivo','Efectivo','Tarjeta','Transferencia']) END,
          'Pagado')
  RETURNING id INTO v_id;
  CALL sim.registrar('INSERT', 'oltp.ticket', v_id::text);
  FOR i IN 1..sim.entre(1, 5) LOOP
    SELECT id, precio_lista INTO v_prod FROM oltp.producto WHERE activo ORDER BY random() LIMIT 1;
    v_cant := sim.uno_de(ARRAY['1','1','1','2','2','3','6'])::integer;
    v_desc := CASE WHEN random() < 0.18 THEN round(v_prod.precio_lista * v_cant * 0.1, 2) ELSE 0 END;
    IF sim.sucio(0.02) THEN v_cant := 0; END IF;
    INSERT INTO oltp.ticket_detalle (ticket_id, producto_id, cantidad, precio_unitario, descuento)
    VALUES (v_id, v_prod.id, v_cant, v_prod.precio_lista, v_desc);
  END LOOP;
END $$;

CREATE PROCEDURE sim.actualizar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  SELECT id INTO v_id FROM oltp.ticket WHERE estado = 'Pagado' AND fecha_hora >= now() - interval '30 days'
  ORDER BY random() LIMIT 1;
  UPDATE oltp.ticket SET estado = 'Devuelto' WHERE id = v_id;
  CALL sim.registrar('UPDATE', 'oltp.ticket', coalesce(v_id::text, '-'), 'devolución');
END $$;

CREATE PROCEDURE sim.cambiar_descriptivo() LANGUAGE plpgsql AS $$
DECLARE v_id integer; v_val text;
BEGIN
  IF random() < 0.65 THEN
    SELECT id, CASE segmento WHEN 'Básico' THEN 'Frecuente' WHEN 'Frecuente' THEN sim.uno_de(ARRAY['Premium','Básico'])
                ELSE 'Frecuente' END INTO v_id, v_val
    FROM oltp.cliente ORDER BY random() LIMIT 1;
    UPDATE oltp.cliente SET segmento = v_val WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.cliente', v_id::text, 'segmento -> ' || v_val);
  ELSE
    SELECT id INTO v_id FROM oltp.producto ORDER BY random() LIMIT 1;
    UPDATE oltp.producto SET precio_lista = round(precio_lista * (1 + sim.entre(-10, 15) / 100.0), 2) WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.producto', v_id::text, 'cambio de precio de lista');
  END IF;
END $$;

CREATE PROCEDURE sim.borrar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  DELETE FROM oltp.ticket WHERE id = (SELECT id FROM oltp.ticket WHERE fecha_hora >= now() - interval '30 days'
    ORDER BY random() LIMIT 1) RETURNING id INTO v_id;
  CALL sim.registrar('DELETE', 'oltp.ticket', coalesce(v_id::text, '-'), 'ticket anulado (borra su detalle)');
END $$;

CREATE PROCEDURE sim.simular(p_operaciones integer DEFAULT 20)
LANGUAGE plpgsql AS $$
DECLARE r double precision;
BEGIN
  IF p_operaciones < 1 OR p_operaciones > 5000 THEN
    RAISE EXCEPTION 'p_operaciones debe estar entre 1 y 5000';
  END IF;
  FOR i IN 1..p_operaciones LOOP
    r := random();
    IF r < 0.65 THEN CALL sim.insertar();
    ELSIF r < 0.88 THEN CALL sim.actualizar();
    ELSIF r < 0.95 THEN CALL sim.cambiar_descriptivo();
    ELSE CALL sim.borrar();
    END IF;
  END LOOP;
  RAISE NOTICE 'Simulador: % operaciones aplicadas', p_operaciones;
END $$;

CREATE VIEW sim.resumen AS
SELECT date_trunc('hour', ejecutado_en) AS hora, operacion, tabla, count(*) AS operaciones
FROM sim.bitacora GROUP BY 1, 2, 3 ORDER BY 1 DESC, 2, 3;
