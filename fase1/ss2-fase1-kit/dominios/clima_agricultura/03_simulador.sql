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
DECLARE v_est record; v_fecha date; v_id integer; v_pp numeric; v_moda numeric; v_mer integer; v_prod integer;
BEGIN
  IF random() < 0.5 THEN
    SELECT e.id, e.altitud_m, max(l.fecha) AS ultima INTO v_est
    FROM oltp.estacion e LEFT JOIN oltp.lectura_diaria l ON l.estacion_id = e.id
    WHERE e.activa GROUP BY e.id, e.altitud_m ORDER BY random() LIMIT 1;
    v_fecha := least(coalesce(v_est.ultima, current_date - 1) + 1, current_date);
    v_pp := CASE WHEN random() < 0.3 THEN round((random() * 30)::numeric, 1) ELSE 0 END;
    IF sim.sucio() THEN v_pp := -999; END IF;
    INSERT INTO oltp.lectura_diaria (estacion_id, fecha, temp_max_c, temp_min_c, precipitacion_mm, humedad_relativa, viento_kmh)
    VALUES (v_est.id, v_fecha, round((32 - v_est.altitud_m * 0.0062 + random() * 2)::numeric, 1),
            round((22 - v_est.altitud_m * 0.0062 - random() * 2)::numeric, 1), v_pp,
            round((55 + random() * 40)::numeric, 1), round((random() * 20)::numeric, 1))
    RETURNING id INTO v_id;
    CALL sim.registrar('INSERT', 'oltp.lectura_diaria', v_id::text, v_fecha::text);
  ELSE
    SELECT id INTO v_mer FROM oltp.mercado ORDER BY random() LIMIT 1;
    SELECT id INTO v_prod FROM oltp.producto_agricola ORDER BY random() LIMIT 1;
    SELECT precio_frecuente INTO v_moda FROM oltp.precio_mercado
    WHERE mercado_id = v_mer AND producto_id = v_prod AND precio_frecuente IS NOT NULL ORDER BY fecha DESC LIMIT 1;
    v_moda := round(coalesce(v_moda, 200) * (0.97 + random() * 0.06)::numeric, 2);
    INSERT INTO oltp.precio_mercado (fecha, mercado_id, producto_id, precio_minimo, precio_maximo, precio_frecuente)
    VALUES (current_date, v_mer, v_prod,
            CASE WHEN sim.sucio() THEN round(v_moda * 1.1, 2) ELSE round(v_moda * 0.92, 2) END,
            round(v_moda * 1.07, 2), CASE WHEN sim.sucio() THEN NULL ELSE v_moda END)
    RETURNING id INTO v_id;
    CALL sim.registrar('INSERT', 'oltp.precio_mercado', v_id::text);
  END IF;
END $$;

CREATE PROCEDURE sim.actualizar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  IF random() < 0.5 THEN
    SELECT id INTO v_id FROM oltp.lectura_diaria WHERE fecha >= current_date - 60 ORDER BY random() LIMIT 1;
    UPDATE oltp.lectura_diaria SET precipitacion_mm = round((abs(coalesce(precipitacion_mm, 0)) * 0.9 + random() * 5)::numeric, 1)
    WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.lectura_diaria', v_id::text, 'control de calidad de precipitación');
  ELSE
    SELECT id INTO v_id FROM oltp.precio_mercado WHERE fecha >= current_date - 30 ORDER BY random() LIMIT 1;
    UPDATE oltp.precio_mercado SET precio_frecuente = round(coalesce(precio_frecuente, precio_maximo) * 1.02, 2)
    WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.precio_mercado', v_id::text, 'corrección de precio');
  END IF;
END $$;

CREATE PROCEDURE sim.cambiar_descriptivo() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  IF random() < 0.75 THEN
    SELECT id INTO v_id FROM oltp.estacion WHERE tipo = 'Convencional' ORDER BY random() LIMIT 1;
    IF v_id IS NOT NULL THEN
      UPDATE oltp.estacion SET tipo = 'Automática' WHERE id = v_id;
      CALL sim.registrar('UPDATE', 'oltp.estacion', v_id::text, 'tipo -> Automática');
    END IF;
  ELSE
    SELECT id INTO v_id FROM oltp.mercado ORDER BY random() LIMIT 1;
    UPDATE oltp.mercado SET tipo = CASE tipo WHEN 'Mayorista' THEN 'Minorista' ELSE 'Mayorista' END WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.mercado', v_id::text, 'cambio de tipo de mercado');
  END IF;
END $$;

CREATE PROCEDURE sim.borrar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  IF random() < 0.5 THEN
    DELETE FROM oltp.precio_mercado WHERE id = (SELECT id FROM oltp.precio_mercado WHERE fecha >= current_date - 30
      ORDER BY random() LIMIT 1) RETURNING id INTO v_id;
    CALL sim.registrar('DELETE', 'oltp.precio_mercado', coalesce(v_id::text, '-'), 'registro erróneo');
  ELSE
    DELETE FROM oltp.lectura_diaria WHERE id = (SELECT id FROM oltp.lectura_diaria WHERE fecha >= current_date - 30
      ORDER BY random() LIMIT 1) RETURNING id INTO v_id;
    CALL sim.registrar('DELETE', 'oltp.lectura_diaria', coalesce(v_id::text, '-'), 'lectura invalidada');
  END IF;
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
