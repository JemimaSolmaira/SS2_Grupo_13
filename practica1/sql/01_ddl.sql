-- ==========================================
-- 01_ddl.sql - Data Mart de Ventas - Distribuidora Quetzal
-- ==========================================

-- Creacion del esquema

DROP SCHEMA IF EXISTS dw CASCADE;

CREATE SCHEMA dw;

-- ==========================================
-- Dimension Fecha
-- ==========================================

CREATE TABLE dw.dim_fecha (
    fecha_sk      INT PRIMARY KEY,
    fecha         DATE NOT NULL UNIQUE,
    dia           SMALLINT NOT NULL,
    mes           SMALLINT NOT NULL,
    nombre_mes    VARCHAR(12) NOT NULL,
    trimestre     SMALLINT NOT NULL,
    anio          SMALLINT NOT NULL,
    dia_semana    SMALLINT NOT NULL,
    nombre_dia    VARCHAR(12) NOT NULL,
    es_fin_semana BOOLEAN NOT NULL
);

INSERT INTO dw.dim_fecha
SELECT
    to_char(f, 'YYYYMMDD')::int,
    f,
    EXTRACT(DAY FROM f)::int,
    EXTRACT(MONTH FROM f)::int,
    (ARRAY[
        'enero','febrero','marzo','abril',
        'mayo','junio','julio','agosto',
        'septiembre','octubre','noviembre',
        'diciembre'
    ])[EXTRACT(MONTH FROM f)::int],
    EXTRACT(QUARTER FROM f)::int,
    EXTRACT(YEAR FROM f)::int,
    EXTRACT(ISODOW FROM f)::int,
    (ARRAY[
        'lunes','martes','miercoles',
        'jueves','viernes','sabado','domingo'
    ])[EXTRACT(ISODOW FROM f)::int],
    EXTRACT(ISODOW FROM f)::int IN (6, 7)
FROM (
    SELECT g::date AS f
    FROM generate_series(
        DATE '2025-01-01',
        DATE '2026-12-31',
        INTERVAL '1 day'
    ) AS g
) d;


-- ==========================================
-- Dimension Producto
-- ==========================================

CREATE TABLE dw.dim_producto (
    producto_sk     SERIAL PRIMARY KEY,
    producto_codigo VARCHAR(20) NOT NULL UNIQUE,
    nombre          VARCHAR(80) NOT NULL,
    marca           VARCHAR(50) NOT NULL,
    categoria       VARCHAR(50) NOT NULL,
    subcategoria    VARCHAR(50) NOT NULL
);


-- ==========================================
-- Dimension Tienda
-- ==========================================

CREATE TABLE dw.dim_tienda (
    tienda_sk     SERIAL PRIMARY KEY,
    tienda_codigo VARCHAR(20) NOT NULL UNIQUE,
    nombre        VARCHAR(80) NOT NULL,
    municipio     VARCHAR(50) NOT NULL,
    departamento  VARCHAR(50) NOT NULL,
    region        VARCHAR(50) NOT NULL
);

-- ==========================================
-- Dimension Empleado
-- ==========================================

CREATE TABLE dw.dim_empleado (
    empleado_sk     SERIAL PRIMARY KEY,
    empleado_codigo VARCHAR(20) NOT NULL UNIQUE,
    nombre          VARCHAR(80) NOT NULL,
    puesto          VARCHAR(50) NOT NULL
);


-- ==========================================
-- Dimension Markegint
-- ==========================================

CREATE TABLE dw.dim_campana (
    campana_sk     SERIAL PRIMARY KEY,
    campana_codigo VARCHAR(20) NOT NULL UNIQUE,
    nombre        VARCHAR(80) NOT NULL,
    producto      VARCHAR(50) NOT NULL,
    fecha_inicio  DATE NOT NULL ,
    canal         VARCHAR(50) NOT NULL,
    fecha_final   DATE NOT NULL 
);


-- ==========================================
-- Dimension Cliente - SCD Tipo 2
-- ==========================================

CREATE TABLE dw.dim_cliente (
    cliente_sk     SERIAL PRIMARY KEY,
    cliente_codigo VARCHAR(20) NOT NULL,
    nombre         VARCHAR(80) NOT NULL,
    segmento       VARCHAR(20) NOT NULL
        CHECK (
            segmento IN (
                'Básico',
                'Frecuente',
                'Premium',
                'Sin segmento'
            )
        ),
    municipio      VARCHAR(50),
    fecha_inicio   DATE NOT NULL,
    fecha_fin      DATE NOT NULL
        DEFAULT DATE '9999-12-31',
    es_actual      BOOLEAN NOT NULL DEFAULT TRUE,

    CHECK (fecha_fin >= fecha_inicio)
);

CREATE UNIQUE INDEX ux_dim_cliente_actual
ON dw.dim_cliente (cliente_codigo)
WHERE es_actual;


-- ==========================================
-- Tabla de Hechos - Ventas
-- ==========================================

CREATE TABLE dw.fact_ventas (
    venta_sk BIGSERIAL PRIMARY KEY,

    fecha_sk INT NOT NULL
        REFERENCES dw.dim_fecha (fecha_sk),

    producto_sk INT NOT NULL
        REFERENCES dw.dim_producto (producto_sk),

    tienda_sk INT NOT NULL
        REFERENCES dw.dim_tienda (tienda_sk),

    cliente_sk INT NOT NULL
        REFERENCES dw.dim_cliente (cliente_sk),

    empleado_sk INT NOT NULL
        REFERENCES dw.dim_empleado (empleado_sk),

    campana_sk INT NOT NULL
        REFERENCES dw.dim_campana (campana_sk),

    ticket_numero VARCHAR(20) NOT NULL,

    cantidad INT NOT NULL
        CHECK (cantidad > 0),

    precio_unitario NUMERIC(10,2) NOT NULL
        CHECK (precio_unitario >= 0),

    descuento NUMERIC(10,2) NOT NULL
        DEFAULT 0
        CHECK (descuento >= 0),

    monto_bruto NUMERIC(12,2) NOT NULL,

    monto_neto NUMERIC(12,2) NOT NULL
);


-- ==========================================
-- Indices de la tabla de hechos
-- ==========================================

CREATE INDEX ix_fact_fecha
ON dw.fact_ventas (fecha_sk);

CREATE INDEX ix_fact_producto
ON dw.fact_ventas (producto_sk);

CREATE INDEX ix_fact_tienda
ON dw.fact_ventas (tienda_sk);

CREATE INDEX ix_fact_cliente
ON dw.fact_ventas (cliente_sk);

CREATE INDEX ix_fact_empleado
ON dw.fact_ventas (empleado_sk);

CREATE INDEX ix_fact_campana
ON dw.fact_ventas (campana_sk);

CREATE INDEX ix_fact_ticket
ON dw.fact_ventas (ticket_numero);