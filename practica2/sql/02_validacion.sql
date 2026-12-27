-- =============================================================================
-- Práctica 2 · Distribuidora Quetzal
-- 02_validacion.sql: conteos de filas y sumas de control contra el README del kit
--
-- Se ejecuta en el SQL Editor después de 01_carga.sql. Cada consulta devuelve
-- el valor obtenido, el esperado y el resultado (OK / FALLA). Todas deben dar OK.
-- Si alguna falla, se corrige la carga, nunca los CSV.
--
-- Los valores esperados son los del README del kit; se verificaron también
-- sobre los CSV originales antes de subirlos.
-- =============================================================================

USE CATALOG workspace;
USE SCHEMA practica2;

-- -----------------------------------------------------------------------------
-- 1. Conteos de filas
-- -----------------------------------------------------------------------------
WITH conteos AS (
  SELECT 'fact_ventas'      AS tabla, (SELECT count(*) FROM fact_ventas)      AS obtenido, 686150 AS esperado UNION ALL
  SELECT 'fact_presupuesto',          (SELECT count(*) FROM fact_presupuesto),            2256 UNION ALL
  SELECT 'dim_fecha',                 (SELECT count(*) FROM dim_fecha),                    730 UNION ALL
  SELECT 'dim_tienda',                (SELECT count(*) FROM dim_tienda),                    12 UNION ALL
  SELECT 'dim_producto',              (SELECT count(*) FROM dim_producto),                 126 UNION ALL
  SELECT 'dim_categoria',             (SELECT count(*) FROM dim_categoria),                  8 UNION ALL
  SELECT 'dim_cliente',               (SELECT count(*) FROM dim_cliente),                 5468 UNION ALL
  SELECT 'dim_empleado',              (SELECT count(*) FROM dim_empleado),                 108 UNION ALL
  SELECT 'capacitacion',              (SELECT count(*) FROM capacitacion),                 552 UNION ALL
  SELECT 'metas_bsc',                 (SELECT count(*) FROM metas_bsc),                     10
)
SELECT tabla, obtenido, esperado,
       CASE WHEN obtenido = esperado THEN 'OK' ELSE 'FALLA' END AS resultado
FROM conteos
ORDER BY tabla;

-- -----------------------------------------------------------------------------
-- 2. Sumas de control (exactas, en DECIMAL)
-- -----------------------------------------------------------------------------
WITH sumas AS (
  SELECT 'SUM(venta_neta) de fact_ventas' AS suma,
         (SELECT sum(venta_neta) FROM fact_ventas) AS obtenido,
         CAST(11419895.04 AS DECIMAL(22,2))        AS esperado
  UNION ALL
  SELECT 'SUM(presupuesto_venta) de fact_presupuesto',
         (SELECT sum(presupuesto_venta) FROM fact_presupuesto),
         CAST(12183875.00 AS DECIMAL(22,2))
)
SELECT suma, obtenido, esperado,
       CASE WHEN obtenido = esperado THEN 'OK' ELSE 'FALLA' END AS resultado
FROM sumas;

-- -----------------------------------------------------------------------------
-- 3. Controles adicionales del modelo (deben dar 0 violaciones)
--    No los pide el README del kit; confirman que el modelo de Power BI
--    tendrá relaciones 1:* limpias.
-- -----------------------------------------------------------------------------
SELECT 'llaves duplicadas en dimensiones' AS control,
       (SELECT count(*) - count(DISTINCT fecha_sk)     FROM dim_fecha)
     + (SELECT count(*) - count(DISTINCT tienda_sk)    FROM dim_tienda)
     + (SELECT count(*) - count(DISTINCT producto_sk)  FROM dim_producto)
     + (SELECT count(*) - count(DISTINCT categoria_sk) FROM dim_categoria)
     + (SELECT count(*) - count(DISTINCT cliente_sk)   FROM dim_cliente)
     + (SELECT count(*) - count(DISTINCT empleado_sk)  FROM dim_empleado) AS violaciones
UNION ALL
SELECT 'ventas sin fecha, tienda, producto o cliente en su dimensión', count(*)
FROM fact_ventas v
WHERE NOT EXISTS (SELECT 1 FROM dim_fecha    d WHERE d.fecha_sk    = v.fecha_sk)
   OR NOT EXISTS (SELECT 1 FROM dim_tienda   t WHERE t.tienda_sk   = v.tienda_sk)
   OR NOT EXISTS (SELECT 1 FROM dim_producto p WHERE p.producto_sk = v.producto_sk)
   OR NOT EXISTS (SELECT 1 FROM dim_cliente  c WHERE c.cliente_sk  = v.cliente_sk)
UNION ALL
SELECT 'presupuesto sin fecha, tienda o categoría en su dimensión', count(*)
FROM fact_presupuesto b
WHERE NOT EXISTS (SELECT 1 FROM dim_fecha     d WHERE d.fecha_sk     = b.fecha_sk)
   OR NOT EXISTS (SELECT 1 FROM dim_tienda    t WHERE t.tienda_sk    = b.tienda_sk)
   OR NOT EXISTS (SELECT 1 FROM dim_categoria c WHERE c.categoria_sk = b.categoria_sk)
UNION ALL
SELECT 'presupuesto con fecha que no es primer día del mes', count(*)
FROM fact_presupuesto WHERE fecha_sk % 100 <> 1
UNION ALL
SELECT 'presupuesto duplicado por mes, tienda y categoría', count(*) - count(DISTINCT fecha_sk, tienda_sk, categoria_sk)
FROM fact_presupuesto
UNION ALL
SELECT 'clientes sin exactamente una versión actual', count(*)
FROM (SELECT cliente_id FROM dim_cliente GROUP BY cliente_id
      HAVING count_if(es_actual) <> 1) x
UNION ALL
SELECT 'venta_neta distinta de venta_bruta - descuento', count(*)
FROM fact_ventas WHERE venta_neta <> venta_bruta - descuento;
