
BEGIN;

-- =====================================================
-- PROYECTO FASE 1 - GRUPO 13
-- Capa RAW
-- =====================================================

CREATE SCHEMA IF NOT EXISTS raw;

COMMENT ON SCHEMA raw IS
    'Capa de aterrizaje de datos extraidos desde OLTP';

-- =====================================================
-- FUNCION PARA CREAR PARTICIONES POR LOTE
-- =====================================================

CREATE OR REPLACE FUNCTION raw.crear_particion_lote(
    p_tabla TEXT,
    p_lote TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_particion TEXT;
BEGIN

    v_particion :=
        LEFT(p_tabla, 26)
        || '_p_'
        || MD5(p_tabla || ':' || p_lote);

    EXECUTE FORMAT(
        'CREATE TABLE IF NOT EXISTS raw.%I
         PARTITION OF raw.%I
         FOR VALUES IN (%L)',
        v_particion,
        p_tabla,
        p_lote
    );

    RETURN v_particion;

END;
$$;

COMMENT ON FUNCTION raw.crear_particion_lote(TEXT, TEXT)
IS 'Crea una particion de almacenamiento para cada lote';

COMMIT;
