-- ==========================================
-- 02_carga.sql
-- Data Mart de Ventas - Distribuidora Quetzal
-- Carga de datos de ejemplo
-- ==========================================

BEGIN;

SELECT setseed(0.42);

-- ==========================================
-- 1. Carga de la dimension Producto
-- ==========================================

INSERT INTO dw.dim_producto (
    producto_codigo,
    nombre,
    marca,
    categoria,
    subcategoria
)
VALUES

-- Bebidas
('P001', 'Coca-Cola 600 ml', 'Coca-Cola',
 'Bebidas', 'Gaseosas'),

('P002', 'Pepsi 600 ml', 'Pepsi',
 'Bebidas', 'Gaseosas'),

('P003', 'Agua pura 600 ml', 'Salvavidas',
 'Bebidas', 'Agua'),

('P004', 'Jugo de naranja 500 ml', 'Del Valle',
 'Bebidas', 'Jugos'),

-- Snacks
('P005', 'Papalinas originales', 'Lays',
 'Snacks', 'Papalinas'),

('P006', 'Nachos queso', 'Doritos',
 'Snacks', 'Nachos'),

('P007', 'Tortrix limon', 'Tortrix',
 'Snacks', 'Botanas'),

('P008', 'Chocolate con mani', 'Snickers',
 'Snacks', 'Chocolates'),

-- Lacteos
('P009', 'Leche entera 1 litro', 'Dos Pinos',
 'Lácteos', 'Leche'),

('P010', 'Leche descremada 1 litro', 'Dos Pinos',
 'Lácteos', 'Leche'),

('P011', 'Yogur de fresa', 'Yoplait',
 'Lácteos', 'Yogur'),

('P012', 'Queso fresco 250 g', 'Foremost',
 'Lácteos', 'Quesos'),

-- Panaderia
('P013', 'Pan blanco', 'Bimbo',
 'Panadería', 'Pan de molde'),

('P014', 'Pan integral', 'Bimbo',
 'Panadería', 'Pan de molde'),

('P015', 'Galletas de chocolate', 'Oreo',
 'Panadería', 'Galletas'),

('P016', 'Magdalena de vainilla', 'Marinela',
 'Panadería', 'Reposteria'),

-- Limpieza
('P017', 'Detergente en polvo 500 g', 'Ariel',
 'Limpieza', 'Detergentes'),

('P018', 'Jabon de lavanderia', 'Ambar',
 'Limpieza', 'Jabones'),

('P019', 'Cloro 1 litro', 'Magia Blanca',
 'Limpieza', 'Desinfectantes'),

('P020', 'Limpiador multiusos 1 litro', 'Fabuloso',
 'Limpieza', 'Limpiadores');


-- ==========================================
-- 2. Carga de la dimension Tienda
-- ==========================================

INSERT INTO dw.dim_tienda (
    tienda_codigo,
    nombre,
    municipio,
    departamento,
    region
)
VALUES
('T001', 'Quetzal Central',
 'Guatemala', 'Guatemala', 'Metropolitana'),

('T002', 'Quetzal Mixco',
 'Mixco', 'Guatemala', 'Metropolitana'),

('T003', 'Quetzal Escuintla',
 'Escuintla', 'Escuintla', 'Central'),

('T004', 'Quetzal Puerto',
 'San José', 'Escuintla', 'Central'),

('T005', 'Quetzal Xela',
 'Quetzaltenango', 'Quetzaltenango', 'Suroccidente');


-- ==========================================
-- 3. Carga de la dimension Empleado
-- ==========================================

INSERT INTO dw.dim_empleado (
    empleado_codigo,
    nombre,
    puesto
)
VALUES
('E001', 'Andrea Morales', 'Cajero'),
('E002', 'Carlos Lopez', 'Cajero'),
('E003', 'Maria Garcia', 'Cajero'),
('E004', 'Luis Hernandez', 'Cajero'),
('E005', 'Daniela Perez', 'Cajero'),
('E006', 'Jose Ramirez', 'Cajero'),
('E007', 'Sofia Martinez', 'Supervisor de caja'),
('E008', 'Diego Castillo', 'Supervisor de caja');


-- ==========================================
-- 4. Carga de la dimension Cliente
-- SCD Tipo 2
-- ==========================================

-- 4.1 Cliente no identificado

INSERT INTO dw.dim_cliente (
    cliente_codigo,
    nombre,
    segmento,
    municipio,
    fecha_inicio,
    fecha_fin,
    es_actual
)
VALUES (
    'SIN-CLIENTE',
    'Cliente no identificado',
    'Sin segmento',
    NULL,
    DATE '2025-01-01',
    DATE '9999-12-31',
    TRUE
);

-- ==========================================
-- 4.2 Versiones iniciales de los clientes
-- ==========================================

INSERT INTO dw.dim_cliente (
    cliente_codigo,
    nombre,
    segmento,
    municipio,
    fecha_inicio,
    fecha_fin,
    es_actual
)
VALUES
('CLI001', 'Ana Lopez', 'Básico',
 'Guatemala', '2025-01-01', '9999-12-31', TRUE),

('CLI002', 'Pedro Garcia', 'Básico',
 'Mixco', '2025-01-01', '9999-12-31', TRUE),

('CLI003', 'Lucia Morales', 'Frecuente',
 'Escuintla', '2025-01-01', '9999-12-31', TRUE),

('CLI004', 'Miguel Perez', 'Básico',
 'Quetzaltenango', '2025-01-01', '9999-12-31', TRUE),

('CLI005', 'Gabriela Ruiz', 'Frecuente',
 'Guatemala', '2025-01-01', '9999-12-31', TRUE),

('CLI006', 'Fernando Castro', 'Premium',
 'Mixco', '2025-01-01', '9999-12-31', TRUE),

('CLI007', 'Andrea Gomez', 'Frecuente',
 'Escuintla', '2025-01-01', '9999-12-31', TRUE),

('CLI008', 'Jorge Ramirez', 'Básico',
 'San José', '2025-01-01', '9999-12-31', TRUE),

('CLI009', 'Paola Hernandez', 'Premium',
 'Quetzaltenango', '2025-01-01', '9999-12-31', TRUE),

('CLI010', 'Daniel Castillo', 'Básico',
 'Guatemala', '2025-01-01', '9999-12-31', TRUE),

('CLI011', 'Sofia Martinez', 'Frecuente',
 'Mixco', '2025-01-01', '9999-12-31', TRUE),

('CLI012', 'Ricardo Mendez', 'Premium',
 'Escuintla', '2025-01-01', '9999-12-31', TRUE),

('CLI013', 'Valeria Flores', 'Básico',
 'Quetzaltenango', '2025-01-01', '9999-12-31', TRUE),

('CLI014', 'Diego Alvarez', 'Frecuente',
 'Guatemala', '2025-01-01', '9999-12-31', TRUE),

('CLI015', 'Camila Reyes', 'Premium',
 'Mixco', '2025-01-01', '9999-12-31', TRUE),

('CLI016', 'Jose Aguilar', 'Básico',
 'Escuintla', '2025-01-01', '9999-12-31', TRUE),

('CLI017', 'Isabel Molina', 'Frecuente',
 'San José', '2025-01-01', '9999-12-31', TRUE),

('CLI018', 'Luis Herrera', 'Premium',
 'Quetzaltenango', '2025-01-01', '9999-12-31', TRUE),

('CLI019', 'Monica Diaz', 'Básico',
 'Guatemala', '2025-01-01', '9999-12-31', TRUE),

('CLI020', 'Pablo Romero', 'Frecuente',
 'Mixco', '2025-01-01', '9999-12-31', TRUE),

('CLI021', 'Natalia Vargas', 'Premium',
 'Escuintla', '2025-01-01', '9999-12-31', TRUE),

('CLI022', 'Oscar Fuentes', 'Básico',
 'San José', '2025-01-01', '9999-12-31', TRUE),

('CLI023', 'Elena Cabrera', 'Frecuente',
 'Quetzaltenango', '2025-01-01', '9999-12-31', TRUE),

('CLI024', 'Mario Ortiz', 'Premium',
 'Guatemala', '2025-01-01', '9999-12-31', TRUE),

('CLI025', 'Alejandra Soto', 'Básico',
 'Mixco', '2025-01-01', '9999-12-31', TRUE),

('CLI026', 'David Estrada', 'Frecuente',
 'Escuintla', '2025-01-01', '9999-12-31', TRUE),

('CLI027', 'Carolina Rojas', 'Premium',
 'Quetzaltenango', '2025-01-01', '9999-12-31', TRUE),

('CLI028', 'Roberto Leon', 'Básico',
 'Guatemala', '2025-01-01', '9999-12-31', TRUE),

('CLI029', 'Patricia Cruz', 'Frecuente',
 'Mixco', '2025-01-01', '9999-12-31', TRUE),

('CLI030', 'Javier Santos', 'Premium',
 'Escuintla', '2025-01-01', '9999-12-31', TRUE);

-- ==========================================
-- 4.3 Cierre de versiones historicas
-- SCD Tipo 2
-- ==========================================

UPDATE dw.dim_cliente
SET
    fecha_fin = DATE '2025-12-31',
    es_actual = FALSE
WHERE cliente_codigo IN (
    'CLI001',
    'CLI002',
    'CLI003',
    'CLI004',
    'CLI005'
)
AND es_actual = TRUE;

-- ==========================================
-- 4.3 Cierre de versiones historicas
-- SCD Tipo 2
-- ==========================================

UPDATE dw.dim_cliente
SET
    fecha_fin = DATE '2025-12-31',
    es_actual = FALSE
WHERE cliente_codigo IN (
    'CLI001',
    'CLI002',
    'CLI003',
    'CLI004',
    'CLI005'
)
AND es_actual = TRUE;


-- ==========================================
-- 4.4 Creacion de nuevas versiones vigentes
-- SCD Tipo 2
-- ==========================================

INSERT INTO dw.dim_cliente (
    cliente_codigo,
    nombre,
    segmento,
    municipio,
    fecha_inicio,
    fecha_fin,
    es_actual
)
SELECT
    cliente_codigo,
    nombre,

    CASE cliente_codigo
        WHEN 'CLI001' THEN 'Frecuente'
        WHEN 'CLI002' THEN 'Premium'
        WHEN 'CLI003' THEN 'Premium'
        WHEN 'CLI004' THEN 'Frecuente'
        WHEN 'CLI005' THEN 'Básico'
    END,

    municipio,
    DATE '2026-01-01',
    DATE '9999-12-31',
    TRUE

FROM dw.dim_cliente

WHERE cliente_codigo IN (
    'CLI001',
    'CLI002',
    'CLI003',
    'CLI004',
    'CLI005'
)
AND es_actual = FALSE
AND fecha_fin = DATE '2025-12-31';

-- ==========================================
-- 5. Generacion de tickets
-- ==========================================

CREATE TEMP TABLE tmp_tickets (
    ticket_numero  VARCHAR(20) PRIMARY KEY,
    fecha          DATE NOT NULL,
    tienda_sk      INT NOT NULL,
    empleado_sk    INT NOT NULL,
    cliente_codigo VARCHAR(20) NOT NULL,
    n_lineas       INT NOT NULL
) ON COMMIT DROP;


-- 5.1 Generacion de tickets aleatorios

WITH catalogos AS (
    SELECT
        (
            SELECT array_agg(tienda_sk ORDER BY tienda_sk)
            FROM dw.dim_tienda
        ) AS tiendas,

        (
            SELECT array_agg(empleado_sk ORDER BY empleado_sk)
            FROM dw.dim_empleado
        ) AS empleados,

        (
            SELECT array_agg(
                cliente_codigo ORDER BY cliente_codigo
            )
            FROM dw.dim_cliente
            WHERE es_actual = TRUE
              AND cliente_codigo <> 'SIN-CLIENTE'
        ) AS clientes
)

INSERT INTO tmp_tickets (
    ticket_numero,
    fecha,
    tienda_sk,
    empleado_sk,
    cliente_codigo,
    n_lineas
)

SELECT
    'T' || LPAD(g::text, 5, '0'),

    DATE '2025-01-01'
        + floor(
            random() *
            (DATE '2026-12-04' - DATE '2025-01-01' + 1)
        )::int,

    tiendas[
        floor(random() * cardinality(tiendas))::int + 1
    ],

    empleados[
        floor(random() * cardinality(empleados))::int + 1
    ],

    CASE
        WHEN random() < 0.15
            THEN 'SIN-CLIENTE'
        ELSE clientes[
            floor(random() * cardinality(clientes))::int + 1
        ]
    END,

    floor(random() * 3)::int + 2

FROM generate_series(1, 250) AS g
CROSS JOIN catalogos;


-- ==========================================
-- 5.2 Tickets garantizados para SCD Tipo 2
-- ==========================================

INSERT INTO tmp_tickets (
    ticket_numero,
    fecha,
    tienda_sk,
    empleado_sk,
    cliente_codigo,
    n_lineas
)

SELECT
    'SCD' || LPAD(g::text, 3, '0')
        || '-' || p.anio::text,

    make_date(p.anio, 6, 15),

    (
        SELECT tienda_sk
        FROM dw.dim_tienda
        WHERE tienda_codigo = 'T001'
    ),

    (
        SELECT empleado_sk
        FROM dw.dim_empleado
        WHERE empleado_codigo = 'E001'
    ),

    'CLI' || LPAD(g::text, 3, '0'),

    2

FROM generate_series(1, 5) AS g

CROSS JOIN (
    VALUES (2025), (2026)
) AS p(anio);

-- ==========================================
-- 6. Generacion de lineas de venta
-- ==========================================

CREATE TEMP TABLE tmp_lineas
ON COMMIT DROP
AS

WITH catalogo_productos AS (
    SELECT array_agg(
        producto_sk ORDER BY producto_sk
    ) AS productos
    FROM dw.dim_producto
)

SELECT
    t.ticket_numero,
    t.fecha,
    t.tienda_sk,
    t.empleado_sk,
    t.cliente_codigo,

    l.numero_linea,

    p.productos[
        floor(
            random() * cardinality(p.productos)
        )::int + 1
    ] AS producto_sk,

    floor(random() * 6)::int + 1 AS cantidad,

    random() < 0.25 AS aplica_descuento

FROM tmp_tickets t

CROSS JOIN LATERAL
    generate_series(1, t.n_lineas)
    AS l(numero_linea)

CROSS JOIN catalogo_productos p;

-- ==========================================
-- 7. Calculo de medidas y carga de hechos
-- ==========================================

WITH precios (
    producto_codigo,
    precio_unitario
) AS (

    VALUES
    ('P001', 8.00),
    ('P002', 7.50),
    ('P003', 5.00),
    ('P004', 9.50),
    ('P005', 10.00),
    ('P006', 12.00),
    ('P007', 5.00),
    ('P008', 12.50),
    ('P009', 15.00),
    ('P010', 16.00),
    ('P011', 8.00),
    ('P012', 22.00),
    ('P013', 18.00),
    ('P014', 22.00),
    ('P015', 10.00),
    ('P016', 7.00),
    ('P017', 25.00),
    ('P018', 9.00),
    ('P019', 12.00),
    ('P020', 20.00)
),

montos AS (

    SELECT
        l.*,

        pr.precio_unitario,

        l.cantidad * pr.precio_unitario
            AS monto_bruto

    FROM tmp_lineas l

    JOIN dw.dim_producto p
        ON p.producto_sk = l.producto_sk

    JOIN precios pr
        ON pr.producto_codigo = p.producto_codigo
),

descuentos AS (

    SELECT
        m.*,

        CASE
            WHEN aplica_descuento
                THEN ROUND(monto_bruto * 0.10, 2)
            ELSE 0.00
        END AS descuento

    FROM montos m
)

INSERT INTO dw.fact_ventas (
    fecha_sk,
    producto_sk,
    tienda_sk,
    cliente_sk,
    empleado_sk,
    ticket_numero,
    cantidad,
    precio_unitario,
    descuento,
    monto_bruto,
    monto_neto
)

SELECT
    d.fecha_sk,
    v.producto_sk,
    v.tienda_sk,
    c.cliente_sk,
    v.empleado_sk,
    v.ticket_numero,
    v.cantidad,
    v.precio_unitario,
    v.descuento,
    v.monto_bruto,
    v.monto_bruto - v.descuento

FROM descuentos v

JOIN dw.dim_fecha d
    ON d.fecha = v.fecha

JOIN dw.dim_cliente c
    ON c.cliente_codigo = v.cliente_codigo
    AND v.fecha BETWEEN c.fecha_inicio
                    AND c.fecha_fin;

COMMIT;
