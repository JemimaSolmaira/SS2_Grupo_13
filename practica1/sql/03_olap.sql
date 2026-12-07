-- ==========================================
-- 03_olap.sql
-- Data Mart de Ventas - Distribuidora Quetzal
-- Consultas OLAP (Integrante C)
-- ==========================================
-- Cada consulta indica la pregunta de negocio que responde y
-- la operacion OLAP que aplica (seccion 3.3 del enunciado):
--
--   1. Roll-up    : ventas por anio -> trimestre -> mes (ROLLUP)
--   2. Drill-down : 2a ventas por categoria
--                   2b detalle por producto dentro de una categoria
--   3. Slice      : anio 2026, ventas por geografia y ticket promedio
--   4. Dice       : 2 departamentos x 3 categorias x 1 trimestre,
--                   ventas y descuentos
--   5. SCD tipo 2 : ventas por segmento al momento de la compra
--                   comparadas con el segmento actual
--
-- Ejecutar:
--   docker compose exec db psql -U quetzal -d dw_quetzal -f /sql/03_olap.sql
-- ==========================================


-- ==========================================
-- Consulta 1 - ROLL-UP
-- Pregunta: ¿Cuanto se vendio (monto neto y unidades)
--           por mes, trimestre y anio?
-- Se agregan las ventas subiendo por la jerarquia de dim_fecha
-- (mes -> trimestre -> anio -> total general) con ROLLUP.
-- Las filas de subtotal se identifican con GROUPING().
-- ==========================================

SELECT
    CASE WHEN GROUPING(f.anio) = 1
         THEN 'TOTAL GENERAL'
         ELSE f.anio::text
    END AS anio,

    CASE WHEN GROUPING(f.anio) = 1 THEN ''
         WHEN GROUPING(f.trimestre) = 1 THEN 'Total anio'
         ELSE 'T' || f.trimestre
    END AS trimestre,

    CASE WHEN GROUPING(f.trimestre) = 1 THEN ''
         WHEN GROUPING(f.mes) = 1 THEN 'Total trimestre'
         ELSE MIN(f.nombre_mes)
    END AS mes,

    COUNT(DISTINCT v.ticket_numero) AS tickets,
    SUM(v.cantidad)                 AS unidades,
    SUM(v.monto_neto)               AS monto_neto

FROM dw.fact_ventas v
JOIN dw.dim_fecha f
    ON f.fecha_sk = v.fecha_sk

GROUP BY ROLLUP (f.anio, f.trimestre, f.mes)

ORDER BY
    f.anio      NULLS LAST,
    f.trimestre NULLS LAST,
    f.mes       NULLS LAST;


-- ==========================================
-- Consulta 2 - DRILL-DOWN
-- Pregunta: ¿Que categorias y que productos dentro de cada
--           categoria generan mas ventas?
-- Se navega la jerarquia de dim_producto de lo general a lo
-- particular: primero el total por categoria (2a) y luego se
-- baja al detalle por producto dentro de una categoria (2b).
-- ==========================================

-- 2a. Nivel categoria

SELECT
    p.categoria,
    SUM(v.cantidad)                   AS unidades,
    SUM(v.monto_neto)                 AS monto_neto,
    ROUND(
        100.0 * SUM(v.monto_neto)
        / SUM(SUM(v.monto_neto)) OVER (),
        2
    )                                 AS pct_del_total,
    RANK() OVER (
        ORDER BY SUM(v.monto_neto) DESC
    )                                 AS ranking

FROM dw.fact_ventas v
JOIN dw.dim_producto p
    ON p.producto_sk = v.producto_sk

GROUP BY p.categoria

ORDER BY monto_neto DESC;


-- 2b. Drill-down a nivel producto dentro de la categoria
--     'Limpieza' (la de mayor venta en 2a).
--     Para bajar en otra categoria se cambia el filtro.

SELECT
    p.categoria,
    p.subcategoria,
    p.nombre                          AS producto,
    SUM(v.cantidad)                   AS unidades,
    SUM(v.monto_neto)                 AS monto_neto,
    ROUND(
        100.0 * SUM(v.monto_neto)
        / SUM(SUM(v.monto_neto)) OVER (),
        2
    )                                 AS pct_en_categoria,
    RANK() OVER (
        ORDER BY SUM(v.monto_neto) DESC
    )                                 AS ranking

FROM dw.fact_ventas v
JOIN dw.dim_producto p
    ON p.producto_sk = v.producto_sk

WHERE p.categoria = 'Limpieza'          -- categoria a detallar

GROUP BY p.categoria, p.subcategoria, p.nombre

ORDER BY monto_neto DESC;


-- ==========================================
-- Consulta 3 - SLICE
-- Preguntas: ¿Como se distribuyen las ventas por tienda,
--            municipio, departamento y region?
--            ¿Cual es el ticket promedio por tienda?
-- Se fija una sola dimension (dim_fecha.anio = 2026) y se
-- analiza el corte resultante sobre la jerarquia geografica de
-- dim_tienda con ROLLUP. El ticket promedio es no aditivo: se
-- recalcula en cada nivel como SUM(neto) / COUNT(DISTINCT ticket).
-- ==========================================

SELECT
    COALESCE(t.region, 'TOTAL 2026')           AS region,
    CASE WHEN GROUPING(t.region) = 1 THEN ''
         ELSE COALESCE(t.departamento, 'Total region')
    END                                         AS departamento,
    CASE WHEN GROUPING(t.departamento) = 1 THEN ''
         ELSE COALESCE(t.municipio, 'Total depto.')
    END                                         AS municipio,
    CASE WHEN GROUPING(t.municipio) = 1 THEN ''
         ELSE COALESCE(t.nombre, 'Total municipio')
    END                                         AS tienda,

    COUNT(DISTINCT v.ticket_numero)             AS tickets,
    SUM(v.monto_neto)                           AS monto_neto,
    ROUND(
        SUM(v.monto_neto)
        / COUNT(DISTINCT v.ticket_numero),
        2
    )                                           AS ticket_promedio

FROM dw.fact_ventas v
JOIN dw.dim_fecha f
    ON f.fecha_sk = v.fecha_sk
JOIN dw.dim_tienda t
    ON t.tienda_sk = v.tienda_sk

WHERE f.anio = 2026                -- slice

GROUP BY ROLLUP (t.region, t.departamento, t.municipio, t.nombre)

ORDER BY
    t.region       NULLS LAST,
    t.departamento NULLS LAST,
    t.municipio    NULLS LAST,
    t.nombre       NULLS LAST;


-- ==========================================
-- Consulta 4 - DICE
-- Pregunta: ¿Cuanto se otorgo en descuentos y en que
--           categorias?
-- Se extrae un subcubo filtrando tres dimensiones a la vez:
--   * Tienda   : departamentos Guatemala y Escuintla
--   * Producto : categorias Bebidas, Snacks y Lacteos
--   * Fecha    : cuarto trimestre de 2025
-- Para cada combinacion departamento x categoria se muestran
-- las ventas y los descuentos otorgados.
-- ==========================================

SELECT
    t.departamento,
    p.categoria,
    COUNT(DISTINCT v.ticket_numero)   AS tickets,
    SUM(v.cantidad)                   AS unidades,
    SUM(v.monto_bruto)                AS monto_bruto,
    SUM(v.descuento)                  AS descuento,
    SUM(v.monto_neto)                 AS monto_neto,
    ROUND(
        100.0 * SUM(v.descuento) / SUM(v.monto_bruto),
        2
    )                                 AS pct_descuento

FROM dw.fact_ventas v
JOIN dw.dim_fecha f
    ON f.fecha_sk = v.fecha_sk
JOIN dw.dim_tienda t
    ON t.tienda_sk = v.tienda_sk
JOIN dw.dim_producto p
    ON p.producto_sk = v.producto_sk

WHERE t.departamento IN ('Guatemala', 'Escuintla')          -- dim 1
  AND p.categoria    IN ('Bebidas', 'Snacks', 'Lácteos')    -- dim 2
  AND f.anio = 2025 AND f.trimestre = 4                     -- dim 3

GROUP BY t.departamento, p.categoria

ORDER BY t.departamento, monto_neto DESC;


-- ==========================================
-- Consulta 5 - SCD TIPO 2
-- Pregunta: ¿Cuanto compran los clientes de cada segmento,
--           tomando el segmento que tenian en el momento de la
--           compra y no el actual?
-- Cada venta apunta (cliente_sk) a la version del cliente
-- vigente en la fecha de la venta, asi que agrupar por esa
-- version da el segmento HISTORICO. Para el segmento ACTUAL se
-- une por cliente_codigo con la version es_actual = TRUE.
-- Se excluye 'SIN-CLIENTE' (ventas sin cliente identificado).
-- ==========================================

-- 5a. Comparacion por segmento: historico vs actual

WITH ventas AS (
    SELECT
        c.segmento        AS segmento_historico,
        ca.segmento       AS segmento_actual,
        v.monto_neto
    FROM dw.fact_ventas v
    JOIN dw.dim_cliente c                 -- version al comprar
        ON c.cliente_sk = v.cliente_sk
    JOIN dw.dim_cliente ca                -- version actual
        ON ca.cliente_codigo = c.cliente_codigo
       AND ca.es_actual
    WHERE c.cliente_codigo <> 'SIN-CLIENTE'
),

por_historico AS (
    SELECT segmento_historico AS segmento,
           SUM(monto_neto)    AS neto_historico
    FROM ventas
    GROUP BY segmento_historico
),

por_actual AS (
    SELECT segmento_actual    AS segmento,
           SUM(monto_neto)    AS neto_actual
    FROM ventas
    GROUP BY segmento_actual
)

SELECT
    COALESCE(segmento, 'TOTAL')                   AS segmento,
    COALESCE(SUM(h.neto_historico), 0)            AS neto_segmento_al_comprar,
    COALESCE(SUM(a.neto_actual), 0)               AS neto_segmento_actual,
    COALESCE(SUM(h.neto_historico), 0)
      - COALESCE(SUM(a.neto_actual), 0)           AS diferencia

FROM por_historico h
FULL JOIN por_actual a USING (segmento)

GROUP BY ROLLUP (segmento)

ORDER BY GROUPING(segmento), segmento;


-- 5b. Detalle de los clientes con cambio de segmento: cada
--     version tiene su propia cliente_sk y sus propias ventas.

SELECT
    c.cliente_codigo,
    c.nombre,
    c.segmento,
    c.fecha_inicio,
    c.fecha_fin,
    c.es_actual,
    COUNT(DISTINCT v.ticket_numero)  AS tickets,
    COALESCE(SUM(v.monto_neto), 0)   AS monto_neto

FROM dw.dim_cliente c
LEFT JOIN dw.fact_ventas v
    ON v.cliente_sk = c.cliente_sk

WHERE c.cliente_codigo IN (
    SELECT cliente_codigo
    FROM dw.dim_cliente
    GROUP BY cliente_codigo
    HAVING COUNT(*) > 1
)

GROUP BY
    c.cliente_codigo, c.nombre, c.segmento,
    c.fecha_inicio, c.fecha_fin, c.es_actual

ORDER BY c.cliente_codigo, c.fecha_inicio;
