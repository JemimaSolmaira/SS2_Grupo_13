# Reconciliación de un KPI: fuente, DW de la Fase 1 y gold

Grupo 13 · Dominio `comercio_exterior`

**Indicador:** exportaciones FOB en USD, KPI 1 de [`kpis.md`](kpis.md).
**Periodo:** `fecha_aceptacion` en `[2026-12-01, 2027-01-01)`.
**Corte:** 21/12/2026 13:22:27 (Guatemala), hora del último cambio en la fuente. El simulador quedó detenido hasta terminar los tres cálculos.

## 1. Resultado

| Sistema | FOB exportado (USD) | Líneas | DUA | Diferencia contra la fuente |
|---|---:|---:|---:|---:|
| Fuente (`oltp`) | 53,703,798.42 | 1,076 | 444 | — |
| Gold (CDC) | 53,703,798.42 | 1,076 | 444 | **0.00** |
| DW Fase 1 (marca de agua) | 54,842,991.49 | 1,101 | 456 | **+1,139,193.07 (+2.12 %)** |

**El valor correcto es el de la fuente y gold.** El DW suma 12 DUA que ya no existen.

> **Entorno de esta medición.** Se hizo en un despliegue completo e independiente: fuente del kit, Debezium, Kafka y el consumidor de `airflow/scripts/`, con los notebooks de `lakehouse/` ejecutados en Spark 4.0 y Delta 4.0 locales en lugar de Databricks. Los montos dependen de lo que haya generado el simulador en cada fuente, así que en el despliegue oficial serán otros. Allí se repiten las mismas consultas con el procedimiento de la sección 5.

## 2. Consultas

Las tres usan el mismo periodo, moneda y reglas de calidad: FOB mayor que 0, peso no negativo y número de línea positivo. En el DW y en gold esas reglas ya se aplicaron al cargar.

**Fuente (PostgreSQL, esquema `oltp`)**

```sql
SELECT sum(l.valor_fob_usd) AS exportaciones_usd,
       count(*) AS lineas, count(DISTINCT d.id) AS duas
FROM oltp.declaracion d
JOIN oltp.declaracion_linea l ON l.declaracion_id = d.id
WHERE d.tipo_operacion = 'Exportación'
  AND d.fecha_aceptacion >= DATE '2026-12-01'
  AND d.fecha_aceptacion <  DATE '2027-01-01'
  AND l.valor_fob_usd > 0
  AND (l.peso_neto_kg IS NULL OR l.peso_neto_kg >= 0)
  AND l.numero_linea > 0;
```

**DW de la Fase 1 (PostgreSQL, esquema `marts`)**

```sql
SELECT sum(f.valor_fob_usd) AS exportaciones_usd,
       count(*) AS lineas, count(DISTINCT f.numero_dua) AS duas
FROM marts.fact_operacion_comercio f
JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
WHERE f.tipo_operacion = 'Exportación'
  AND d.fecha >= DATE '2026-12-01'
  AND d.fecha <  DATE '2027-01-01';
```

**Gold (Databricks)**

```sql
SELECT sum(exportaciones_usd) AS exportaciones_usd
FROM ss2_grupo13.gold.comercio_diario
WHERE fecha >= DATE '2026-12-01' AND fecha < DATE '2027-01-01';

-- Conteo de líneas y DUA sobre la vista base de gold
SELECT count(*) AS lineas, count(DISTINCT declaracion_id) AS duas
FROM ss2_grupo13.gold.v_lineas
WHERE tipo_operacion = 'Exportación'
  AND fecha_aceptacion >= DATE '2026-12-01' AND fecha_aceptacion < DATE '2027-01-01';
```

`comercio_diario` tiene una sola fila por fecha, así que la suma no duplica montos.

## 3. ¿De dónde sale la diferencia?

Se comparó línea por línea el DW contra la fuente:

| Causa posible | Líneas | Efecto (USD) |
|---|---:|---:|
| Líneas en el DW que ya no existen en la fuente | 25 (12 DUA) | +1,139,193.07 |
| Líneas en ambos con valor distinto | 0 | 0.00 |
| Líneas válidas de la fuente que faltan en el DW | 0 | 0.00 |
| **Total explicado** | | **+1,139,193.07** |

La diferencia se explica por completo con los **borrados**. El DW extrae las filas con `actualizado_en` mayor que la última marca; una fila borrada ya no está para ser leída, y el DW conserva su última copia. Esta limitación está documentada en el ADR-0001.

Las correcciones de FOB **no** generan diferencia, porque cambian `actualizado_en` y la marca de agua sí las recoge.

### Las 12 DUA

| Cuándo se borraron | DUA | ¿Hay evento `d` en bronze? |
|---|---|---|
| 21/12/2026, con el conector activo | S0008618, S0008760, S0009086, S0009150, S0009320, S0009538, S0009594 | Sí |
| 15/12/2026, antes de registrar el conector | S0008540, S0008588, S0008776, S0008792, S0009274 | No |

Todas llevan el prefijo `DUA-2026-`. En ambos grupos gold es correcto, pero por razones distintas:

- **Con el conector activo:** llegó el evento `d` y silver marcó la DUA con `is_deleted = true`.
- **Antes del conector:** la DUA ya no existía cuando se tomó el snapshot, así que nunca entró a bronze. El CDC no puede contar esas anulaciones y el KPI 3 no las incluye.

### Todo el historial

Sin limitar el mes ni el tipo de operación, el DW conserva **99 líneas** borradas en la fuente, por **52,094,459.94 USD**.

## 4. Efecto del filtro de calidad

Sin el filtro, la fuente suma 51,953,929.78 USD en 1,113 líneas. Las 37 líneas adicionales tienen FOB negativo (errores que el simulador introduce a propósito) y restan 1,749,868.64 USD. No es una diferencia entre sistemas: los tres las excluyen, el DW en `control.cuarentena` y gold en `silver.cuarentena_eventos`.

## 5. Cómo repetirla en vivo

1. Detener el simulador para que la fuente no cambie.
2. Anotar el corte: `SELECT max(ejecutado_en) FROM sim.bitacora;`
3. Ejecutar `fase1_pipeline_comercio_exterior` y `fase2_cdc_pipeline`, y esperar a que terminen bien.
4. Ejecutar las consultas de la sección 2.
5. Si el DW es mayor que la fuente, listar en bronze las DUA borradas:

```sql
SELECT get_json_object(before, '$.numero_dua') AS numero_dua, ts_origen, lsn, lote
FROM ss2_grupo13.bronze.cdc_eventos
WHERE tabla = 'declaracion' AND op = 'd'
ORDER BY lsn;
```

6. Buscar esas mismas DUA en el DW:

```sql
SELECT numero_dua, sum(valor_fob_usd) AS fob_usd
FROM marts.fact_operacion_comercio
WHERE numero_dua IN ('DUA-...')
GROUP BY numero_dua;
```

7. Para demostrar el efecto en el momento, borrar en la fuente una DUA que ya esté en ambos sistemas y repetir los pasos 3 y 4. El monto baja en la fuente y en gold; en el DW no cambia.

Si gold no coincide con la fuente, conviene revisar en este orden: el último lote de `gold.frescura`, la cuarentena y el estado del Job.
