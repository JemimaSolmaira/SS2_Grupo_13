-- =============================================================================
-- Práctica 2 · Distribuidora Quetzal
-- 01_carga.sql: esquema practica2, volumen y una tabla Delta por archivo del kit
--
-- Dónde se ejecuta: SQL Editor de Databricks Free Edition, con el SQL warehouse
-- encendido. Se ejecuta completo de una vez; es idempotente (CREATE OR REPLACE).
--
-- Antes de ejecutar:
--   1. Correr solo el bloque 1 (catálogo, esquema y volumen).
--   2. Subir los 10 CSV del kit, sin modificarlos, al volumen:
--      Catalog > workspace > practica2 > Volumes > datos > Upload to this volume
--   3. Correr el resto del script.
--
-- Catálogo: en Free Edition el catálogo de la cuenta se llama "workspace".
-- Si el suyo tiene otro nombre, cambie la línea USE CATALOG y la ruta de los
-- archivos (/Volumes/<catalogo>/practica2/datos/).
--
-- Tipos: llaves y conteos INT; ticket_id BIGINT; montos en quetzales
-- DECIMAL(12,2), como pide el README del kit (nunca DOUBLE); metas
-- DECIMAL(10,4), porque vienen como fracción (0.012 = 1.2 %); fechas DATE;
-- banderas BOOLEAN.
--
-- Se declara el esquema en read_files para que ninguna columna se infiera, y
-- mode => 'FAILFAST' hace fallar la carga si alguna fila no respeta los tipos,
-- en lugar de dejar nulos en silencio.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Catálogo, esquema y volumen
-- -----------------------------------------------------------------------------
USE CATALOG workspace;

CREATE SCHEMA IF NOT EXISTS practica2
  COMMENT 'Práctica 2: data mart de ventas de Distribuidora Quetzal (kit ss2-practica2-datos), fuente del tablero de Power BI';

USE SCHEMA practica2;

CREATE VOLUME IF NOT EXISTS datos
  COMMENT 'CSV originales del kit ss2-practica2-datos, sin modificar';

-- -----------------------------------------------------------------------------
-- 2. Dimensiones
-- -----------------------------------------------------------------------------

CREATE OR REPLACE TABLE dim_fecha (
  fecha_sk         INT     NOT NULL COMMENT 'Llave AAAAMMDD',
  fecha            DATE    NOT NULL COMMENT 'Fecha del día',
  dia              INT              COMMENT 'Día del mes (1-31)',
  mes              INT              COMMENT 'Número de mes (1-12); ordena nombre_mes',
  nombre_mes       STRING           COMMENT 'Nombre del mes en español',
  trimestre        INT              COMMENT 'Trimestre (1-4)',
  anio             INT              COMMENT 'Año',
  anio_mes         STRING           COMMENT 'Año y mes AAAA-MM',
  dia_semana       INT              COMMENT 'Día de la semana, 1 = lunes',
  nombre_dia       STRING           COMMENT 'Nombre del día',
  es_fin_de_semana BOOLEAN          COMMENT 'Sábado o domingo',
  es_feriado       BOOLEAN          COMMENT 'Feriado en su fecha original, sin traslados',
  nombre_feriado   STRING           COMMENT 'Nombre del feriado; nulo si no es feriado'
) COMMENT 'Dimensión de fechas: un día por fila, del 2025-01-01 al 2026-12-31 (730 filas)';

INSERT INTO dim_fecha
SELECT fecha_sk, fecha, dia, mes, nombre_mes, trimestre, anio, anio_mes, dia_semana, nombre_dia, es_fin_de_semana, es_feriado, nombre_feriado
FROM read_files(
  '/Volumes/workspace/practica2/datos/dim_fecha.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'fecha_sk INT, fecha DATE, dia INT, mes INT, nombre_mes STRING, trimestre INT, anio INT, anio_mes STRING, dia_semana INT, nombre_dia STRING, es_fin_de_semana BOOLEAN, es_feriado BOOLEAN, nombre_feriado STRING'
);

CREATE OR REPLACE TABLE dim_tienda (
  tienda_sk      INT    NOT NULL COMMENT 'Llave de la tienda',
  codigo_tienda  STRING          COMMENT 'Código de negocio (T01-T12)',
  nombre_tienda  STRING          COMMENT 'Nombre de la tienda',
  municipio      STRING          COMMENT 'Municipio',
  departamento   STRING          COMMENT 'Departamento',
  region         STRING          COMMENT 'Región; jerarquía región > departamento > tienda',
  fecha_apertura DATE            COMMENT 'Fecha de apertura; Santa Elena abrió el 2025-07-01'
) COMMENT 'Dimensión de tiendas: 12 tiendas con su ubicación y fecha de apertura';

INSERT INTO dim_tienda
SELECT tienda_sk, codigo_tienda, nombre_tienda, municipio, departamento, region, fecha_apertura
FROM read_files(
  '/Volumes/workspace/practica2/datos/dim_tienda.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'tienda_sk INT, codigo_tienda STRING, nombre_tienda STRING, municipio STRING, departamento STRING, region STRING, fecha_apertura DATE'
);

CREATE OR REPLACE TABLE dim_categoria (
  categoria_sk     INT    NOT NULL COMMENT 'Llave de la categoría',
  codigo_categoria STRING          COMMENT 'Código de negocio (C01-C08)',
  nombre_categoria STRING          COMMENT 'Nombre de la categoría'
) COMMENT 'Dimensión de categorías de producto (8 filas); también filtra el presupuesto';

INSERT INTO dim_categoria
SELECT categoria_sk, codigo_categoria, nombre_categoria
FROM read_files(
  '/Volumes/workspace/practica2/datos/dim_categoria.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'categoria_sk INT, codigo_categoria STRING, nombre_categoria STRING'
);

CREATE OR REPLACE TABLE dim_producto (
  producto_sk     INT           NOT NULL COMMENT 'Llave del producto',
  codigo_producto STRING                 COMMENT 'Código de negocio (P0001-P0126)',
  nombre_producto STRING                 COMMENT 'Nombre del producto',
  categoria_sk    INT                    COMMENT 'Categoría del producto (FK a dim_categoria)',
  subcategoria    STRING                 COMMENT 'Subcategoría',
  marca           STRING                 COMMENT 'Marca',
  precio_lista    DECIMAL(12,2)          COMMENT 'Precio de lista vigente al inicio de 2026, en quetzales; no usar para ventas',
  costo_lista     DECIMAL(12,2)          COMMENT 'Costo de lista vigente al inicio de 2026, en quetzales; no usar para margen'
) COMMENT 'Dimensión de productos: 126 productos con subcategoría, marca y precios de lista';

INSERT INTO dim_producto
SELECT producto_sk, codigo_producto, nombre_producto, categoria_sk, subcategoria, marca, precio_lista, costo_lista
FROM read_files(
  '/Volumes/workspace/practica2/datos/dim_producto.csv',
  format => 'csv', header => true, mode => 'FAILFAST', quote => '"',
  schema => 'producto_sk INT, codigo_producto STRING, nombre_producto STRING, categoria_sk INT, subcategoria STRING, marca STRING, precio_lista DECIMAL(12,2), costo_lista DECIMAL(12,2)'
);

CREATE OR REPLACE TABLE dim_cliente (
  cliente_sk     INT     NOT NULL COMMENT 'Llave sustituta de la versión (SCD2); 0 = Consumidor final',
  cliente_id     STRING           COMMENT 'Llave de negocio: identifica al cliente en todas sus versiones',
  nombre_cliente STRING           COMMENT 'Nombre del cliente',
  municipio      STRING           COMMENT 'Municipio del cliente',
  segmento       STRING           COMMENT 'Segmento en la versión: Básico, Frecuente, Premium o Sin identificar',
  fecha_inicio   DATE             COMMENT 'Inicio de vigencia de la versión',
  fecha_fin      DATE             COMMENT 'Fin de vigencia, inclusive; nulo en la versión vigente',
  es_actual      BOOLEAN          COMMENT 'true en la versión vigente del cliente'
) COMMENT 'Dimensión de clientes SCD tipo 2 sobre el segmento: una fila por versión; la clave 0 es Consumidor final';

INSERT INTO dim_cliente
SELECT cliente_sk, cliente_id, nombre_cliente, municipio, segmento, fecha_inicio, fecha_fin, es_actual
FROM read_files(
  '/Volumes/workspace/practica2/datos/dim_cliente.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'cliente_sk INT, cliente_id STRING, nombre_cliente STRING, municipio STRING, segmento STRING, fecha_inicio DATE, fecha_fin DATE, es_actual BOOLEAN'
);

CREATE OR REPLACE TABLE dim_empleado (
  empleado_sk     INT    NOT NULL COMMENT 'Llave del empleado',
  codigo_empleado STRING          COMMENT 'Código de negocio',
  nombre_empleado STRING          COMMENT 'Nombre del empleado',
  puesto          STRING          COMMENT 'Puesto',
  tienda_sk       INT             COMMENT 'Tienda donde trabaja (FK a dim_tienda)',
  fecha_ingreso   DATE            COMMENT 'Fecha de ingreso; no hay bajas en el periodo'
) COMMENT 'Dimensión de empleados por tienda (108 filas)';

INSERT INTO dim_empleado
SELECT empleado_sk, codigo_empleado, nombre_empleado, puesto, tienda_sk, fecha_ingreso
FROM read_files(
  '/Volumes/workspace/practica2/datos/dim_empleado.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'empleado_sk INT, codigo_empleado STRING, nombre_empleado STRING, puesto STRING, tienda_sk INT, fecha_ingreso DATE'
);

-- -----------------------------------------------------------------------------
-- 3. Hechos y tablas de soporte
-- -----------------------------------------------------------------------------

CREATE OR REPLACE TABLE fact_ventas (
  venta_sk         INT           NOT NULL COMMENT 'Llave de la línea de venta',
  ticket_id        BIGINT        NOT NULL COMMENT 'Ticket; los tickets distintos sin devoluciones son los tickets del negocio',
  linea            INT                    COMMENT 'Número de línea dentro del ticket',
  fecha_sk         INT                    COMMENT 'Fecha de la venta o de la devolución (FK a dim_fecha)',
  tienda_sk        INT                    COMMENT 'Tienda (FK a dim_tienda)',
  producto_sk      INT                    COMMENT 'Producto (FK a dim_producto)',
  cliente_sk       INT                    COMMENT 'Versión del cliente al comprar (FK a dim_cliente.cliente_sk); 0 = Consumidor final',
  empleado_sk      INT                    COMMENT 'Empleado que atendió (FK a dim_empleado)',
  es_devolucion    BOOLEAN                COMMENT 'true si la línea es una devolución',
  ticket_origen_id BIGINT                 COMMENT 'Ticket que se devuelve; nulo en las ventas',
  cantidad         INT                    COMMENT 'Unidades; negativas en devoluciones',
  precio_unitario  DECIMAL(12,2)          COMMENT 'Precio por unidad, en quetzales',
  venta_bruta      DECIMAL(12,2)          COMMENT 'Venta bruta de la línea, en quetzales',
  descuento        DECIMAL(12,2)          COMMENT 'Descuento de la línea, en quetzales',
  venta_neta       DECIMAL(12,2)          COMMENT 'venta_bruta - descuento, en quetzales; negativa en devoluciones',
  costo            DECIMAL(12,2)          COMMENT 'Costo de la línea, en quetzales'
) COMMENT 'Hecho de ventas: una fila por línea de ticket, del 2025-01-01 al 2026-11-30 (686,150 filas), devoluciones con montos negativos';

INSERT INTO fact_ventas
SELECT venta_sk, ticket_id, linea, fecha_sk, tienda_sk, producto_sk, cliente_sk, empleado_sk, es_devolucion, ticket_origen_id, cantidad, precio_unitario, venta_bruta, descuento, venta_neta, costo
FROM read_files(
  '/Volumes/workspace/practica2/datos/fact_ventas.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'venta_sk INT, ticket_id BIGINT, linea INT, fecha_sk INT, tienda_sk INT, producto_sk INT, cliente_sk INT, empleado_sk INT, es_devolucion BOOLEAN, ticket_origen_id BIGINT, cantidad INT, precio_unitario DECIMAL(12,2), venta_bruta DECIMAL(12,2), descuento DECIMAL(12,2), venta_neta DECIMAL(12,2), costo DECIMAL(12,2)'
);

CREATE OR REPLACE TABLE fact_presupuesto (
  fecha_sk           INT           NOT NULL COMMENT 'Primer día del mes AAAAMMDD (FK a dim_fecha)',
  anio               INT                    COMMENT 'Año',
  mes                INT                    COMMENT 'Mes (1-12)',
  tienda_sk          INT           NOT NULL COMMENT 'Tienda (FK a dim_tienda)',
  categoria_sk       INT           NOT NULL COMMENT 'Categoría (FK a dim_categoria)',
  presupuesto_venta  DECIMAL(12,2)          COMMENT 'Presupuesto de ventas netas del mes, en quetzales',
  presupuesto_margen DECIMAL(12,2)          COMMENT 'Presupuesto de margen bruto del mes, en quetzales'
) COMMENT 'Hecho de presupuesto: una fila por mes, tienda y categoría, enero 2025 a diciembre 2026 (2,256 filas); no tiene detalle por día ni por producto';

INSERT INTO fact_presupuesto
SELECT fecha_sk, anio, mes, tienda_sk, categoria_sk, presupuesto_venta, presupuesto_margen
FROM read_files(
  '/Volumes/workspace/practica2/datos/fact_presupuesto.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'fecha_sk INT, anio INT, mes INT, tienda_sk INT, categoria_sk INT, presupuesto_venta DECIMAL(12,2), presupuesto_margen DECIMAL(12,2)'
);

CREATE OR REPLACE TABLE capacitacion (
  capacitacion_sk INT    NOT NULL COMMENT 'Llave del registro de capacitación',
  empleado_sk     INT             COMMENT 'Empleado capacitado (FK a dim_empleado)',
  fecha_sk        INT             COMMENT 'Fecha del curso (FK a dim_fecha)',
  curso           STRING          COMMENT 'Nombre del curso',
  horas           INT             COMMENT 'Horas del curso'
) COMMENT 'Cursos recibidos por los empleados: una fila por curso y empleado (552 filas)';

INSERT INTO capacitacion
SELECT capacitacion_sk, empleado_sk, fecha_sk, curso, horas
FROM read_files(
  '/Volumes/workspace/practica2/datos/capacitacion.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'capacitacion_sk INT, empleado_sk INT, fecha_sk INT, curso STRING, horas INT'
);

CREATE OR REPLACE TABLE metas_bsc (
  indicador_id  INT           NOT NULL COMMENT 'Identificador del indicador (1-10)',
  perspectiva   STRING                 COMMENT 'Perspectiva del Balanced Scorecard',
  indicador     STRING                 COMMENT 'Nombre del indicador',
  unidad        STRING                 COMMENT 'porcentaje, quetzales u horas',
  meta          DECIMAL(10,4)          COMMENT 'Meta; los porcentajes van como fracción (0.12 = 12 %)',
  umbral_alerta DECIMAL(10,4)          COMMENT 'Umbral entre amarillo y rojo; misma unidad que la meta',
  sentido       STRING                 COMMENT 'mayor: más es mejor; menor: menos es mejor'
) COMMENT 'Metas, umbrales y sentido de los 10 indicadores del Balanced Scorecard; los semáforos se calculan desde aquí';

INSERT INTO metas_bsc
SELECT indicador_id, perspectiva, indicador, unidad, meta, umbral_alerta, sentido
FROM read_files(
  '/Volumes/workspace/practica2/datos/metas_bsc.csv',
  format => 'csv', header => true, mode => 'FAILFAST',
  schema => 'indicador_id INT, perspectiva STRING, indicador STRING, unidad STRING, meta DECIMAL(10,4), umbral_alerta DECIMAL(10,4), sentido STRING'
);

-- Revisión rápida: debe listar las 10 tablas con su comentario
SHOW TABLES IN practica2;
