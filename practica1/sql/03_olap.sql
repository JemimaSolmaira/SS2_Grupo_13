-- ==========================================
-- 03_olap.sql
-- Data Mart de Ventas - Distribuidora Quetzal
-- Consultas OLAP (Integrante C)
-- ==========================================
-- Cada consulta aplica una operacion OLAP distinta y responde
-- una o mas preguntas de negocio de docs/diseño.md:
--
--   1. Roll-up    : ventas por anio -> trimestre -> mes
--   2. Drill-down : categoria -> subcategoria -> producto (ranking)
--   3. Slice      : anio 2026, ventas por geografia y ticket promedio
--   4. Dice       : segmento del cliente al momento de la compra (SCD2)
--   5. Pivot      : descuentos por categoria x trimestre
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
-- Se baja por la jerarquia de dim_producto
-- (categoria -> subcategoria -> producto). Se muestra el peso
-- de cada producto dentro de su categoria y su ranking.
-- ==========================================

WITH por_producto AS (
    SELECT
        p.categoria,
        p.subcategoria,
        p.nombre             AS producto,
        SUM(v.cantidad)      AS unidades,
        SUM(v.monto_neto)    AS monto_neto
    FROM dw.fact_ventas v
    JOIN dw.dim_producto p
        ON p.producto_sk = v.producto_sk
    GROUP BY p.categoria, p.subcategoria, p.nombre
)

SELECT
    categoria,
    SUM(monto_neto) OVER (PARTITION BY categoria)
        AS neto_categoria,
    subcategoria,
    SUM(monto_neto) OVER (PARTITION BY categoria, subcategoria)
        AS neto_subcategoria,
    producto,
    unidades,
    monto_neto,
    ROUND(
        100.0 * monto_neto
        / SUM(monto_neto) OVER (PARTITION BY categoria),
        2
    ) AS pct_en_categoria,
    RANK() OVER (
        PARTITION BY categoria
        ORDER BY monto_neto DESC
    ) AS rank_en_categoria

FROM por_producto

ORDER BY
    neto_categoria    DESC,
    neto_subcategoria DESC,
    monto_neto        DESC;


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
-- Pregunta: ¿Cuanto compran los clientes de cada segmento,
--           tomando el segmento que tenian al momento de la
--           compra y no el actual?
-- Se filtra sobre varias dimensiones a la vez (subcubo):
--   * Cliente : solo clientes identificados
--   * Tienda  : region Metropolitana y Central
--   * Fecha   : anios 2025 y 2026
-- El join por cliente_sk devuelve la version SCD2 vigente en la
-- fecha de la venta. Se compara contra el segmento actual para
-- evidenciar la diferencia que produce la historia.
-- ==========================================

SELECT
    f.anio,
    c.segmento                          AS segmento_en_compra,
    COUNT(DISTINCT c.cliente_codigo)    AS clientes,
    COUNT(DISTINCT v.ticket_numero)     AS tickets,
    SUM(v.monto_neto)                   AS monto_neto,

    -- monto de ventas de clientes cuyo segmento
    -- actual ya no es el que tenian al comprar
    COALESCE(
        SUM(v.monto_neto) FILTER (
            WHERE ca.segmento <> c.segmento
        ), 0
    )                                   AS neto_segmento_cambio

FROM dw.fact_ventas v
JOIN dw.dim_fecha f
    ON f.fecha_sk = v.fecha_sk
JOIN dw.dim_tienda t
    ON t.tienda_sk = v.tienda_sk
JOIN dw.dim_cliente c                    -- version al comprar
    ON c.cliente_sk = v.cliente_sk
JOIN dw.dim_cliente ca                   -- version actual
    ON ca.cliente_codigo = c.cliente_codigo
   AND ca.es_actual

WHERE c.cliente_codigo <> 'SIN-CLIENTE'
  AND t.region IN ('Metropolitana', 'Central')
  AND f.anio IN (2025, 2026)

GROUP BY f.anio, c.segmento

ORDER BY f.anio, monto_neto DESC;


-- Detalle de los clientes con cambio de segmento (SCD2):
-- la misma persona aparece con el segmento que tenia en cada
-- periodo y sus compras quedan ligadas a esa version.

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


-- ==========================================
-- Consulta 5 - PIVOT
-- Pregunta: ¿Cuanto se otorgo en descuentos y en que
--           categorias?
-- Se rota la dimension tiempo de filas a columnas: cada
-- categoria es una fila y cada trimestre de 2026 una columna,
-- usando agregados condicionales (FILTER). Se agregan el total
-- de 2025 y 2026 y el % de descuento sobre el monto bruto.
-- ==========================================

SELECT
    COALESCE(p.categoria, 'TOTAL')              AS categoria,

    SUM(v.descuento) FILTER (WHERE f.anio = 2025)
                                                AS desc_2025,
    SUM(v.descuento) FILTER (WHERE f.anio = 2026 AND f.trimestre = 1)
                                                AS "2026_T1",
    SUM(v.descuento) FILTER (WHERE f.anio = 2026 AND f.trimestre = 2)
                                                AS "2026_T2",
    SUM(v.descuento) FILTER (WHERE f.anio = 2026 AND f.trimestre = 3)
                                                AS "2026_T3",
    SUM(v.descuento) FILTER (WHERE f.anio = 2026 AND f.trimestre = 4)
                                                AS "2026_T4",
    SUM(v.descuento) FILTER (WHERE f.anio = 2026)
                                                AS desc_2026,

    SUM(v.descuento)                            AS desc_total,
    ROUND(
        100.0 * SUM(v.descuento) / SUM(v.monto_bruto),
        2
    )                                           AS pct_sobre_bruto

FROM dw.fact_ventas v
JOIN dw.dim_fecha f
    ON f.fecha_sk = v.fecha_sk
JOIN dw.dim_producto p
    ON p.producto_sk = v.producto_sk

GROUP BY ROLLUP (p.categoria)

ORDER BY
    GROUPING(p.categoria),
    desc_total DESC;
