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

-- Diciembre: se abren las inscripciones del ciclo siguiente y se rectifican notas del ciclo que cerró.
CREATE FUNCTION sim.ciclo_abierto() RETURNS integer LANGUAGE sql STABLE AS
$$ SELECT CASE WHEN extract(month FROM current_date) >= 11 THEN extract(year FROM current_date)::integer + 1
               ELSE extract(year FROM current_date)::integer END $$;

CREATE PROCEDURE sim.insertar() LANGUAGE plpgsql AS $$
DECLARE v_est integer; v_id integer; v_grado integer; v_estado text;
BEGIN
  IF random() < 0.35 THEN
    INSERT INTO oltp.estudiante (codigo_personal, sexo, fecha_nacimiento, municipio_residencia_id)
    VALUES ('E' || (sim.ciclo_abierto() - 7) || 'S' || lpad(nextval(pg_get_serial_sequence('oltp.estudiante','id'))::text, 6, '0'),
            sim.uno_de(ARRAY['M','F']), make_date(sim.ciclo_abierto() - 7, sim.entre(1, 12), sim.entre(1, 28)),
            (SELECT id FROM oltp.municipio ORDER BY random() LIMIT 1))
    RETURNING id INTO v_est;
    CALL sim.registrar('INSERT', 'oltp.estudiante', v_est::text);
    v_grado := 1;
  ELSE
    SELECT i.estudiante_id, least(i.grado_id + 1, (SELECT max(id) FROM oltp.grado)) INTO v_est, v_grado
    FROM oltp.inscripcion i
    WHERE i.ciclo = sim.ciclo_abierto() - 1 AND i.estado = 'Promovido'
      AND NOT EXISTS (SELECT 1 FROM oltp.inscripcion x WHERE x.estudiante_id = i.estudiante_id AND x.ciclo = sim.ciclo_abierto())
    ORDER BY random() LIMIT 1;
    IF v_est IS NULL THEN
      SELECT id INTO v_est FROM oltp.estudiante ORDER BY random() LIMIT 1;
      v_grado := sim.entre(1, 11);
    END IF;
  END IF;
  v_estado := CASE WHEN sim.sucio() THEN sim.uno_de(ARRAY['inscrito',' Inscrito','INSCRITO']) ELSE 'Inscrito' END;
  INSERT INTO oltp.inscripcion (estudiante_id, establecimiento_id, grado_id, ciclo, fecha_inscripcion, estado, fecha_estado)
  VALUES (v_est, (SELECT id FROM oltp.establecimiento ORDER BY random() LIMIT 1), v_grado, sim.ciclo_abierto(),
          current_date, v_estado, current_date)
  RETURNING id INTO v_id;
  CALL sim.registrar('INSERT', 'oltp.inscripcion', v_id::text);
END $$;

CREATE PROCEDURE sim.actualizar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  IF random() < 0.7 THEN
    SELECT c.id INTO v_id FROM oltp.calificacion c JOIN oltp.inscripcion i ON i.id = c.inscripcion_id
    WHERE i.ciclo = sim.ciclo_abierto() - 1 ORDER BY random() LIMIT 1;
    UPDATE oltp.calificacion SET nota = least(100, greatest(0, coalesce(nota, 60) + sim.entre(-8, 12))) WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.calificacion', v_id::text, 'rectificación de nota');
  ELSE
    SELECT id INTO v_id FROM oltp.inscripcion WHERE ciclo = sim.ciclo_abierto() ORDER BY random() LIMIT 1;
    UPDATE oltp.inscripcion SET estado = 'Retirado', fecha_estado = current_date WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.inscripcion', coalesce(v_id::text, '-'), 'retiro');
  END IF;
END $$;

CREATE PROCEDURE sim.cambiar_descriptivo() LANGUAGE plpgsql AS $$
DECLARE v_id integer; v_val text;
BEGIN
  IF random() < 0.7 THEN
    SELECT id, sim.uno_de(ARRAY['Matutina','Vespertina','Doble','Nocturna']) INTO v_id, v_val
    FROM oltp.establecimiento ORDER BY random() LIMIT 1;
    UPDATE oltp.establecimiento SET jornada = v_val WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.establecimiento', v_id::text, 'jornada -> ' || v_val);
  ELSE
    SELECT id, CASE sector WHEN 'Oficial' THEN 'Cooperativa' ELSE 'Oficial' END INTO v_id, v_val
    FROM oltp.establecimiento ORDER BY random() LIMIT 1;
    UPDATE oltp.establecimiento SET sector = v_val WHERE id = v_id;
    CALL sim.registrar('UPDATE', 'oltp.establecimiento', v_id::text, 'sector -> ' || v_val);
  END IF;
END $$;

CREATE PROCEDURE sim.borrar() LANGUAGE plpgsql AS $$
DECLARE v_id integer;
BEGIN
  DELETE FROM oltp.inscripcion WHERE id = (SELECT id FROM oltp.inscripcion WHERE ciclo = sim.ciclo_abierto()
    ORDER BY random() LIMIT 1) RETURNING id INTO v_id;
  CALL sim.registrar('DELETE', 'oltp.inscripcion', coalesce(v_id::text, '-'), 'inscripción duplicada');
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
