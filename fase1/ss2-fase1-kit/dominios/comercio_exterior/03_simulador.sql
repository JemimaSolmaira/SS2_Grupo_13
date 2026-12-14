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
DECLARE v_id integer; v_tipo text; v_adu record; v_n integer; v_prod integer; v_peso numeric; v_fob numeric;
        v_unidad text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM oltp.tipo_cambio WHERE fecha = current_date) THEN
    INSERT INTO oltp.tipo_cambio (fecha, tasa_referencia)
    SELECT current_date, round((tasa_referencia + (random() - 0.5) * 0.01)::numeric, 5)
    FROM oltp.tipo_cambio ORDER BY fecha DESC LIMIT 1;
    CALL sim.registrar('INSERT', 'oltp.tipo_cambio', current_date::text);
  END IF;
  v_tipo := sim.uno_de(ARRAY['Exportación','Importación']);
  SELECT id, tipo INTO v_adu FROM oltp.aduana ORDER BY random() LIMIT 1;
  INSERT INTO oltp.declaracion (numero_dua, fecha_aceptacion, tipo_operacion, empresa_id, aduana_id, pais_id, regimen,
    medio_transporte, estado)
  VALUES ('DUA-' || extract(year FROM current_date) || '-S' || lpad(nextval(pg_get_serial_sequence('oltp.declaracion','id'))::text, 7, '0'),
    current_date, v_tipo, (SELECT id FROM oltp.empresa ORDER BY random() LIMIT 1), v_adu.id,
    (SELECT id FROM oltp.pais ORDER BY random() LIMIT 1), sim.uno_de(ARRAY['Definitivo','Definitivo','Definitivo','Zona franca']),
    CASE WHEN sim.sucio() THEN 'MARITIMO' ELSE CASE v_adu.tipo WHEN 'Marítima' THEN 'Marítimo' WHEN 'Aérea' THEN 'Aéreo' ELSE 'Terrestre' END END,
    'Aceptada')
  RETURNING id INTO v_id;
  CALL sim.registrar('INSERT', 'oltp.declaracion', v_id::text);
  FOR v_n IN 1..sim.entre(1, 4) LOOP
    SELECT id INTO v_prod FROM oltp.producto_sac ORDER BY random() LIMIT 1;
    v_peso := round((exp(8.3 + random() * 2 - 1))::numeric, 2);
    v_fob := round(v_peso * (0.5 + random() * 20)::numeric, 2);
    v_unidad := 'KG';
    IF sim.sucio() THEN v_fob := -v_fob; END IF;
    IF sim.sucio() THEN v_unidad := sim.uno_de(ARRAY['kg','Kilogramos']); END IF;
    INSERT INTO oltp.declaracion_linea (declaracion_id, numero_linea, producto_id, peso_neto_kg, unidad, valor_fob_usd,
      flete_usd, seguro_usd)
    VALUES (v_id, v_n, v_prod, v_peso, v_unidad, v_fob, round(abs(v_fob) * 0.05, 2), round(abs(v_fob) * 0.007, 2));
  END LOOP;
END $$;

CREATE PROCEDURE sim.actualizar() LANGUAGE plpgsql AS $$
DECLARE v_lin record;
BEGIN
  SELECT l.id, l.declaracion_id INTO v_lin FROM oltp.declaracion_linea l JOIN oltp.declaracion d ON d.id = l.declaracion_id
  WHERE d.fecha_aceptacion >= current_date - 90 ORDER BY random() LIMIT 1;
  UPDATE oltp.declaracion_linea SET valor_fob_usd = round(abs(coalesce(valor_fob_usd, 1000)) * (0.9 + random() * 0.2)::numeric, 2)
  WHERE id = v_lin.id;
  UPDATE oltp.declaracion SET estado = 'Rectificada' WHERE id = v_lin.declaracion_id;
  CALL sim.registrar('UPDATE', 'oltp.declaracion_linea', v_lin.id::text, 'rectificación de valor FOB');
END $$;

CREATE PROCEDURE sim.cambiar_descriptivo() LANGUAGE plpgsql AS $$
DECLARE v_id integer; v_val text;
BEGIN
  IF random() < 0.8 THEN
    SELECT id, CASE tamano WHEN 'Micro' THEN 'Pequeña' WHEN 'Pequeña' THEN 'Mediana' WHEN 'Mediana' THEN 'Grande' ELSE 'Mediana' END
    INTO v_id, v_val FROM oltp.empresa ORDER BY random() LIMIT 1;
    UPDATE oltp.empresa SET tamano = v_val WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.empresa', v_id::text, 'tamaño -> ' || v_val);
  ELSE
    SELECT id INTO v_id FROM oltp.pais WHERE acuerdo_comercial = 'Ninguno' ORDER BY random() LIMIT 1;
    IF v_id IS NOT NULL THEN
      UPDATE oltp.pais SET acuerdo_comercial = 'Acuerdo de alcance parcial' WHERE id = v_id;
      CALL sim.registrar('UPDATE', 'oltp.pais', v_id::text, 'nuevo acuerdo comercial');
    END IF;
  END IF;
END $$;

CREATE PROCEDURE sim.borrar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  DELETE FROM oltp.declaracion WHERE id = (SELECT id FROM oltp.declaracion WHERE fecha_aceptacion >= current_date - 45
    ORDER BY random() LIMIT 1) RETURNING id INTO v_id;
  CALL sim.registrar('DELETE', 'oltp.declaracion', coalesce(v_id::text, '-'), 'DUA anulada (borra sus líneas)');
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
