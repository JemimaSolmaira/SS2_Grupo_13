
BEGIN;

-- =====================================================
-- PROYECTO FASE 1 - GRUPO 13
-- Esquema de control de ingesta
-- =====================================================

CREATE SCHEMA IF NOT EXISTS control;

-- =====================================================
-- 1. MARCAS DE AGUA
-- =====================================================

CREATE TABLE IF NOT EXISTS control.marca_agua (
    tabla VARCHAR(150) PRIMARY KEY,

    ultima_marca TIMESTAMPTZ NOT NULL
        DEFAULT '-infinity'::TIMESTAMPTZ,

    fecha_actualizacion TIMESTAMPTZ NOT NULL
        DEFAULT CURRENT_TIMESTAMP
);

-- =====================================================
-- 2. BITACORA DE CARGAS
-- =====================================================

CREATE TABLE IF NOT EXISTS control.bitacora_cargas (
    id_bitacora BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    lote VARCHAR(255) NOT NULL,
    tabla VARCHAR(150) NOT NULL,

    marca_inferior TIMESTAMPTZ,
    marca_superior TIMESTAMPTZ,

    filas_extraidas BIGINT NOT NULL DEFAULT 0,
    filas_cargadas BIGINT NOT NULL DEFAULT 0,
    filas_rechazadas BIGINT NOT NULL DEFAULT 0,

    inicio TIMESTAMPTZ NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    fin TIMESTAMPTZ,

    estado VARCHAR(20) NOT NULL
        DEFAULT 'EN_PROCESO',

    mensaje_error TEXT,

    CONSTRAINT uq_bitacora_lote_tabla
        UNIQUE (lote, tabla),

    CONSTRAINT chk_bitacora_estado
        CHECK (
            estado IN (
                'EN_PROCESO',
                'EXITOSO',
                'FALLIDO'
            )
        ),

    CONSTRAINT chk_bitacora_conteos
        CHECK (
            filas_extraidas >= 0
            AND filas_cargadas >= 0
            AND filas_rechazadas >= 0
        ),

    CONSTRAINT chk_bitacora_fechas
        CHECK (
            fin IS NULL OR fin >= inicio
        )
);

-- =====================================================
-- 3. CUARENTENA
-- =====================================================

CREATE TABLE IF NOT EXISTS control.cuarentena (
    id_cuarentena BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    lote VARCHAR(255) NOT NULL,
    tabla VARCHAR(150) NOT NULL,

    registro JSONB NOT NULL,
    huella_registro VARCHAR(64) NOT NULL,

    motivo TEXT NOT NULL,

    fecha_rechazo TIMESTAMPTZ NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    resuelto BOOLEAN NOT NULL DEFAULT FALSE,

    CONSTRAINT uq_cuarentena_registro
        UNIQUE (lote, tabla, huella_registro)
);

-- =====================================================
-- 4. INDICES
-- =====================================================

CREATE INDEX IF NOT EXISTS idx_bitacora_tabla
    ON control.bitacora_cargas (tabla);

CREATE INDEX IF NOT EXISTS idx_bitacora_estado
    ON control.bitacora_cargas (estado);

CREATE INDEX IF NOT EXISTS idx_cuarentena_tabla
    ON control.cuarentena (tabla);

CREATE INDEX IF NOT EXISTS idx_cuarentena_lote
    ON control.cuarentena (lote);

-- =====================================================
-- 5. DOCUMENTACION
-- =====================================================

COMMENT ON SCHEMA control IS
    'Control y auditoria de los procesos de ingesta';

COMMENT ON TABLE control.marca_agua IS
    'Ultima marca de extraccion exitosa por tabla';

COMMENT ON TABLE control.bitacora_cargas IS
    'Registro de ejecuciones, conteos y estados por lote';

COMMENT ON TABLE control.cuarentena IS
    'Registros rechazados durante la validacion de origen';

COMMIT;
