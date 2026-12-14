CREATE SCHEMA IF NOT EXISTS marts;

-- =====================================================
-- Marts (modelo dimensional) - comercio_exterior (Grupo 13)
-- Granularidad:
--   fact_operacion_comercio: una línea de declaración (DUA + número de línea)
--   fact_meta_exportacion:   un mes por capítulo SAC
--   fact_tipo_cambio:        un día
-- =====================================================

-- -------------------------
-- Dimensiones
-- -------------------------

CREATE TABLE IF NOT EXISTS marts.dim_fecha (
  fecha_sk       integer     PRIMARY KEY,           -- YYYYMMDD
  fecha          date        NOT NULL UNIQUE,
  anio           smallint    NOT NULL,
  mes            smallint    NOT NULL,
  nombre_mes     varchar(15) NOT NULL,
  trimestre      smallint    NOT NULL,
  dia_semana     smallint    NOT NULL,              -- 0=domingo .. 6=sabado (extract dow)
  nombre_dia     varchar(15) NOT NULL
);

COMMENT ON TABLE marts.dim_fecha IS 'Dimensión calendario diaria (2024-2027).';
COMMENT ON COLUMN marts.dim_fecha.fecha_sk IS 'Llave sustituta YYYYMMDD.';
COMMENT ON COLUMN marts.dim_fecha.fecha IS 'Fecha calendario (llave natural).';

CREATE TABLE IF NOT EXISTS marts.dim_geografia (
  geografia_sk    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  municipio_id    integer     NOT NULL UNIQUE,      -- llave natural
  municipio       varchar(60) NOT NULL,
  departamento_id integer     NOT NULL,
  departamento    varchar(60) NOT NULL,
  region          varchar(30) NOT NULL
);

COMMENT ON TABLE marts.dim_geografia IS 'Dimensión geografía (municipio -> departamento -> región). Tipo 1.';
COMMENT ON COLUMN marts.dim_geografia.municipio_id IS 'Llave natural (oltp.municipio.id).';

CREATE TABLE IF NOT EXISTS marts.dim_pais (
  pais_sk          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  pais_id          integer     NOT NULL,            -- llave natural
  codigo_iso       varchar(3)  NOT NULL,
  nombre           varchar(60) NOT NULL,
  region           varchar(30) NOT NULL,
  acuerdo_comercial varchar(30) NOT NULL,           -- atributo SCD2
  vigente_desde    date        NOT NULL,
  vigente_hasta    date        NOT NULL,            -- exclusiva; 9999-12-31 si es actual
  es_actual        boolean     NOT NULL,
  CHECK (vigente_hasta >= vigente_desde)
);
CREATE INDEX IF NOT EXISTS ix_dim_pais_nat ON marts.dim_pais (pais_id, vigente_desde);

COMMENT ON TABLE marts.dim_pais IS 'Dimensión país. SCD2 por acuerdo_comercial.';
COMMENT ON COLUMN marts.dim_pais.pais_id IS 'Llave natural (oltp.pais.id).';
COMMENT ON COLUMN marts.dim_pais.acuerdo_comercial IS 'Atributo monitoreado SCD2.';
COMMENT ON COLUMN marts.dim_pais.vigente_hasta IS 'Fecha fin de vigencia (exclusiva). 9999-12-31 si actual.';

CREATE TABLE IF NOT EXISTS marts.dim_empresa (
  empresa_sk     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  empresa_id     integer      NOT NULL,             -- llave natural
  codigo         varchar(10)  NOT NULL,
  razon_social   varchar(120) NOT NULL,
  municipio_id   integer      NOT NULL,
  tamano         varchar(15)  NOT NULL,             -- atributo SCD2
  sector         varchar(20)  NOT NULL,
  vigente_desde  date         NOT NULL,
  vigente_hasta  date         NOT NULL,             -- exclusiva; 9999-12-31 si es actual
  es_actual      boolean      NOT NULL,
  CHECK (vigente_hasta >= vigente_desde)
);
CREATE INDEX IF NOT EXISTS ix_dim_empresa_nat ON marts.dim_empresa (empresa_id, vigente_desde);

COMMENT ON TABLE marts.dim_empresa IS 'Dimensión empresa. SCD2 por tamano.';
COMMENT ON COLUMN marts.dim_empresa.empresa_id IS 'Llave natural (oltp.empresa.id).';
COMMENT ON COLUMN marts.dim_empresa.tamano IS 'Atributo monitoreado SCD2 (Micro/Pequeña/Mediana/Grande).';
COMMENT ON COLUMN marts.dim_empresa.vigente_hasta IS 'Fecha fin de vigencia (exclusiva). 9999-12-31 si actual.';

CREATE TABLE IF NOT EXISTS marts.dim_producto_sac (
  producto_sk  integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  producto_id  integer      NOT NULL UNIQUE,        -- llave natural
  codigo_sac   varchar(10)  NOT NULL,
  descripcion  varchar(100) NOT NULL,
  capitulo     varchar(60)  NOT NULL,
  seccion      varchar(40)  NOT NULL
);

COMMENT ON TABLE marts.dim_producto_sac IS 'Dimensión producto SAC. Tipo 1.';
COMMENT ON COLUMN marts.dim_producto_sac.producto_id IS 'Llave natural (oltp.producto_sac.id).';

CREATE TABLE IF NOT EXISTS marts.dim_capitulo_sac (
  capitulo_sk integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  capitulo    varchar(60) NOT NULL UNIQUE           -- llave natural (conformada)
);

COMMENT ON TABLE marts.dim_capitulo_sac IS 'Dimensión conformada de capítulo SAC (para metas). Tipo 1.';
COMMENT ON COLUMN marts.dim_capitulo_sac.capitulo IS 'Capítulo SAC (llave natural).';

CREATE TABLE IF NOT EXISTS marts.dim_aduana (
  aduana_sk       integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  aduana_id       integer     NOT NULL UNIQUE,      -- llave natural
  codigo          varchar(5)  NOT NULL,
  nombre          varchar(80) NOT NULL,
  tipo            varchar(20) NOT NULL,
  departamento_id integer     NOT NULL
);

COMMENT ON TABLE marts.dim_aduana IS 'Dimensión aduana. Tipo 1.';
COMMENT ON COLUMN marts.dim_aduana.aduana_id IS 'Llave natural (oltp.aduana.id).';

CREATE TABLE IF NOT EXISTS marts.dim_medio_transporte (
  transporte_sk    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  medio_transporte varchar(15) NOT NULL UNIQUE      -- llave natural
);

COMMENT ON TABLE marts.dim_medio_transporte IS 'Dimensión medio de transporte. Tipo 1. Incluye miembro Desconocido.';
COMMENT ON COLUMN marts.dim_medio_transporte.medio_transporte IS 'Medio normalizado (Marítimo/Terrestre/Aéreo/Desconocido).';

-- -------------------------
-- Hechos
-- -------------------------

CREATE TABLE IF NOT EXISTS marts.fact_operacion_comercio (
  linea_id            integer       PRIMARY KEY,    -- llave del evento (MERGE)
  fecha_sk            integer       NOT NULL REFERENCES marts.dim_fecha(fecha_sk),
  geografia_sk        integer       NOT NULL REFERENCES marts.dim_geografia(geografia_sk),
  pais_sk             bigint        NOT NULL REFERENCES marts.dim_pais(pais_sk),
  empresa_sk          bigint        NOT NULL REFERENCES marts.dim_empresa(empresa_sk),
  producto_sk         integer       NOT NULL REFERENCES marts.dim_producto_sac(producto_sk),
  aduana_sk           integer       NOT NULL REFERENCES marts.dim_aduana(aduana_sk),
  transporte_sk       integer       NOT NULL REFERENCES marts.dim_medio_transporte(transporte_sk),
  numero_dua          varchar(20)   NOT NULL,       -- degenerado
  numero_linea        smallint      NOT NULL,       -- degenerado
  tipo_operacion      varchar(15)   NOT NULL,       -- degenerado
  regimen             varchar(15)   NOT NULL,       -- degenerado
  estado              varchar(15)   NOT NULL,       -- degenerado
  valor_fob_usd       numeric(16,2) NOT NULL,       -- medida aditiva
  flete_usd           numeric(14,2),                -- medida aditiva
  seguro_usd          numeric(14,2),                -- medida aditiva
  peso_neto_kg        numeric(14,2),                -- medida aditiva (NULL si faltante)
  tasa_cambio         numeric(8,5),                 -- no aditiva
  valor_fob_gtq       numeric(18,2),                -- medida aditiva (derivada)
  actualizado_origen  timestamptz   NOT NULL        -- marca para carga incremental
);

CREATE INDEX IF NOT EXISTS ix_fact_op_fecha     ON marts.fact_operacion_comercio (fecha_sk);
CREATE INDEX IF NOT EXISTS ix_fact_op_empresa   ON marts.fact_operacion_comercio (empresa_sk);
CREATE INDEX IF NOT EXISTS ix_fact_op_pais      ON marts.fact_operacion_comercio (pais_sk);
CREATE INDEX IF NOT EXISTS ix_fact_op_producto  ON marts.fact_operacion_comercio (producto_sk);

COMMENT ON TABLE marts.fact_operacion_comercio IS 'Hecho de operación de comercio exterior (1 fila = 1 línea de DUA).';
COMMENT ON COLUMN marts.fact_operacion_comercio.linea_id IS 'Llave de negocio del evento (declaracion_linea.id); usada para MERGE incremental.';
COMMENT ON COLUMN marts.fact_operacion_comercio.tasa_cambio IS 'Tasa de cambio del día de aceptación (no aditiva).';
COMMENT ON COLUMN marts.fact_operacion_comercio.valor_fob_gtq IS 'FOB en GTQ = valor_fob_usd * tasa_cambio.';
COMMENT ON COLUMN marts.fact_operacion_comercio.actualizado_origen IS 'Máximo actualizado_en origen (línea/declaración) para carga incremental.';

CREATE TABLE IF NOT EXISTS marts.fact_meta_exportacion (
  meta_id      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fecha_sk     integer       NOT NULL REFERENCES marts.dim_fecha(fecha_sk), -- primer día del mes
  capitulo_sk  integer       NOT NULL REFERENCES marts.dim_capitulo_sac(capitulo_sk),
  meta_fob_usd numeric(16,2) NOT NULL,
  CONSTRAINT uq_fact_meta_mes_capitulo UNIQUE (fecha_sk, capitulo_sk)
);

COMMENT ON TABLE marts.fact_meta_exportacion IS 'Hecho de meta de exportación (granularidad: mes × capítulo SAC).';
COMMENT ON COLUMN marts.fact_meta_exportacion.fecha_sk IS 'Fecha del primer día del mes de la meta.';
COMMENT ON COLUMN marts.fact_meta_exportacion.meta_fob_usd IS 'Meta FOB en USD para el mes/capítulo.';

CREATE TABLE IF NOT EXISTS marts.fact_tipo_cambio (
  fecha_sk        integer       PRIMARY KEY REFERENCES marts.dim_fecha(fecha_sk),
  fecha           date          NOT NULL UNIQUE,
  tasa_referencia numeric(8,5)  NOT NULL,
  actualizado_en  timestamptz   NOT NULL
);

COMMENT ON TABLE marts.fact_tipo_cambio IS 'Hecho/dimensión de tipo de cambio diario (granularidad: 1 día).';
COMMENT ON COLUMN marts.fact_tipo_cambio.tasa_referencia IS 'Tasa de referencia del día (no aditiva).';
