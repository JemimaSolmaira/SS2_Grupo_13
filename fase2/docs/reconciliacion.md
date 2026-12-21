# Reconciliación de un KPI: fuente, DW de la Fase 1 y gold

Grupo 13 · Dominio `comercio_exterior`

**Indicador:** exportaciones FOB en USD, KPI 1 de [`kpis.md`](kpis.md).
**Periodo:** `fecha_aceptacion` en `[2026-12-01, 2027-01-01)`.
**Entorno:** despliegue oficial del grupo y catálogo `ss2_grupo13` de Databricks.
**Corte:** 21/12/2026 14:49:35 (Guatemala), hora del último cambio en la fuente. Las tres consultas se ejecutaron ese día entre las 15:18 y las 15:30, sin cambios nuevos en la fuente.

## 1. Resultado

| Sistema | FOB exportado (USD) | Líneas | DUA | Diferencia contra la fuente |
|---|---:|---:|---:|---:|
| Fuente (`oltp`) | 22,968,505.47 | 456 | 181 | — |
| Gold (CDC) | 22,968,505.47 | 456 | 181 | **0.00** |
| DW Fase 1 (marca de agua) | 23,615,735.77 | 471 | 186 | **+647,230.30 (+2.82 %)** |

**El valor correcto es el de la fuente y gold.** El DW suma 5 DUA que ya no existen.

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
| Líneas en el DW que ya no existen en la fuente | 15 (5 DUA) | +647,230.30 |
| Líneas en ambos con valor distinto | 0 | 0.00 |
| Líneas válidas de la fuente que faltan en el DW | 0 | 0.00 |
| **Total explicado** | | **+647,230.30** |

La diferencia se explica por completo con los **borrados**. El DW extrae las filas con `actualizado_en` mayor que la última marca; una fila borrada ya no está para ser leída, y el DW conserva su última copia. Esta limitación está documentada en el ADR-0001.

Las correcciones de FOB **no** generan diferencia, porque cambian `actualizado_en` y la marca de agua sí las recoge.

### Las 5 DUA

Las cinco tienen su evento `d` en `bronze.cdc_eventos`, así que gold las excluyó:

| DUA | Borrada en la fuente (Guatemala) | Lote |
|---|---|---|
| DUA-2026-S0008528 | 20/12/2026 15:15:28 | `3abf147324f13dff9563` |
| DUA-2026-S0008694 | 21/12/2026 14:42:32 | `ddef659f4fc29e8bd912` |
| DUA-2026-S0008616 | 21/12/2026 14:45:20 | `ddef659f4fc29e8bd912` |
| DUA-2026-S0008648 | 21/12/2026 14:46:33 | `908bc82de5d8cbc3b661` |
| DUA-2026-S0008940 | 21/12/2026 14:47:21 | `908bc82de5d8cbc3b661` |

### Todo el historial

Sin limitar el mes ni el tipo de operación, el DW conserva **88 líneas** borradas en la fuente, por **44,935,765.65 USD**.

### Límite del CDC

El CDC solo registra borrados desde que se activó el conector. Una DUA borrada antes no aparece en el snapshot inicial: gold da el monto correcto, pero el KPI 3 no puede contar esa anulación.

Esto se comprobó en un despliegue local independiente, con otra carga simulada. El DW sumaba 12 DUA borradas de más (1,139,193.07 USD): 7 tenían evento `d` y 5 se habían borrado antes de registrar el conector. Gold coincidió con la fuente en ambos casos.

## 4. Efecto del filtro de calidad

Sin el filtro, la fuente suma 22,197,555.70 USD en 471 líneas. Las 15 líneas adicionales tienen FOB negativo (errores que el simulador introduce a propósito) y restan 770,949.77 USD. No es una diferencia entre sistemas: los tres las excluyen, el DW en `control.cuarentena` y gold en `silver.cuarentena_eventos`.

Que también sean 471 líneas, como en el DW, es coincidencia: allí son 456 válidas más 15 borradas; aquí, 456 válidas más 15 negativas.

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
