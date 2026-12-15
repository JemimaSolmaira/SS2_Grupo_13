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
DECLARE v_muni integer; v_ofi integer; v_est integer; v_oc date; v_id integer; v_sexo text; v_peso integer;
        v_sem integer; v_via text; v_edad integer; v_sitio text;
BEGIN
  SELECT m.id, o.id INTO v_muni, v_ofi FROM oltp.municipio m JOIN oltp.oficina_registro o ON o.municipio_id = m.id
  ORDER BY random() LIMIT 1;
  v_oc := current_date - sim.entre(0, 25);
  v_sexo := sim.uno_de(ARRAY['M','F']);
  IF random() < 0.7 THEN
    v_est := CASE WHEN random() < 0.72 THEN (SELECT id FROM oltp.establecimiento_salud ORDER BY random() LIMIT 1) END;
    v_sem := sim.entre(34, 41);
    v_peso := (3050 + (v_sem - 39) * 180 + (random() - 0.5) * 900)::integer;
    v_via := CASE WHEN v_est IS NULL THEN 'Vaginal' ELSE sim.uno_de(ARRAY['Vaginal','Vaginal','Cesárea']) END;
    IF sim.sucio() THEN
      CASE sim.entre(1, 4)
        WHEN 1 THEN v_peso := NULL;
        WHEN 2 THEN v_peso := 99999;
        WHEN 3 THEN v_sexo := sim.uno_de(ARRAY['m',' F','Femenino']);
        ELSE v_via := sim.uno_de(ARRAY['cesarea','CESÁREA ']);
      END CASE;
    END IF;
    INSERT INTO oltp.nacimiento (numero_partida, fecha_ocurrencia, fecha_registro, oficina_id, municipio_residencia_id,
      establecimiento_id, sexo, peso_gramos, semanas_gestacion, tipo_parto, via_parto, asistencia, edad_madre, estado)
    VALUES ('N-' || extract(year FROM current_date) || '-S' || lpad(nextval(pg_get_serial_sequence('oltp.nacimiento','id'))::text, 7, '0'),
      v_oc, current_date, v_ofi, v_muni, v_est, v_sexo, v_peso, v_sem, 'Simple', v_via,
      CASE WHEN v_est IS NULL THEN 'Comadrona' ELSE 'Médico' END, sim.entre(15, 42), 'Inscrito')
    RETURNING id INTO v_id;
    CALL sim.registrar('INSERT', 'oltp.nacimiento', v_id::text);
  ELSE
    v_edad := sim.entre(1, 98);
    v_sitio := sim.uno_de(ARRAY['Hospital','Domicilio','Domicilio','Vía pública']);
    IF sim.sucio() THEN v_sitio := sim.uno_de(ARRAY['hospital','DOMICILIO']); END IF;
    IF sim.sucio() THEN v_edad := 150; END IF;
    INSERT INTO oltp.defuncion (numero_partida, fecha_ocurrencia, fecha_registro, oficina_id, municipio_residencia_id,
      establecimiento_id, sexo, edad_anios, causa_id, sitio, asistencia_medica, estado)
    VALUES ('D-' || extract(year FROM current_date) || '-S' || lpad(nextval(pg_get_serial_sequence('oltp.defuncion','id'))::text, 7, '0'),
      current_date - sim.entre(0, 6), current_date, v_ofi, v_muni,
      CASE WHEN v_sitio ILIKE '%hospital%' THEN (SELECT id FROM oltp.establecimiento_salud ORDER BY random() LIMIT 1) END,
      v_sexo, v_edad, (SELECT id FROM oltp.causa_defuncion ORDER BY random() LIMIT 1), v_sitio,
      v_sitio ILIKE '%hospital%', 'Inscrito')
    RETURNING id INTO v_id;
    CALL sim.registrar('INSERT', 'oltp.defuncion', v_id::text);
  END IF;
END $$;

CREATE PROCEDURE sim.actualizar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  IF random() < 0.6 THEN
    SELECT id INTO v_id FROM oltp.nacimiento WHERE fecha_registro >= current_date - 120 ORDER BY random() LIMIT 1;
    UPDATE oltp.nacimiento SET peso_gramos = coalesce(peso_gramos, 3000) + sim.entre(-150, 150), estado = 'Rectificado'
    WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.nacimiento', v_id::text, 'rectificación de peso');
  ELSE
    SELECT id INTO v_id FROM oltp.defuncion WHERE fecha_registro >= current_date - 120 ORDER BY random() LIMIT 1;
    UPDATE oltp.defuncion SET causa_id = (SELECT id FROM oltp.causa_defuncion ORDER BY random() LIMIT 1), estado = 'Rectificado'
    WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.defuncion', v_id::text, 'rectificación de causa');
  END IF;
END $$;

CREATE PROCEDURE sim.cambiar_descriptivo() LANGUAGE plpgsql AS $$
DECLARE v_id integer; v_val text;
BEGIN
  IF random() < 0.6 THEN
    SELECT id, CASE modalidad WHEN 'Presencial' THEN 'Digital' ELSE 'Presencial' END INTO v_id, v_val
    FROM oltp.oficina_registro ORDER BY random() LIMIT 1;
    UPDATE oltp.oficina_registro SET modalidad = v_val WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.oficina_registro', v_id::text, 'modalidad -> ' || v_val);
  ELSE
    SELECT id INTO v_id FROM oltp.establecimiento_salud ORDER BY random() LIMIT 1;
    UPDATE oltp.establecimiento_salud SET nivel_atencion = least(3, greatest(1, nivel_atencion + sim.uno_de(ARRAY['-1','1'])::integer))
    WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.establecimiento_salud', v_id::text, 'nivel de atención');
  END IF;
END $$;

CREATE PROCEDURE sim.borrar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  IF random() < 0.6 THEN
    DELETE FROM oltp.nacimiento WHERE id = (SELECT id FROM oltp.nacimiento WHERE fecha_registro >= current_date - 60
      ORDER BY random() LIMIT 1) RETURNING id INTO v_id;
    CALL sim.registrar('DELETE', 'oltp.nacimiento', coalesce(v_id::text, '-'), 'partida anulada');
  ELSE
    DELETE FROM oltp.defuncion WHERE id = (SELECT id FROM oltp.defuncion WHERE fecha_registro >= current_date - 60
      ORDER BY random() LIMIT 1) RETURNING id INTO v_id;
    CALL sim.registrar('DELETE', 'oltp.defuncion', coalesce(v_id::text, '-'), 'partida anulada');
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
