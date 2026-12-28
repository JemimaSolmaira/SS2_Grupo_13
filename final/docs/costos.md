# Costos de la plataforma

La plataforma corre en **Databricks Free Edition**, que no cobra: tiene una cuota diaria y, si se agota, el cómputo se apaga hasta el día siguiente sin borrar datos. Este documento mide el consumo, registra dos optimizaciones con su antes y después, y estima cuánto costaría al mes en un plan pagado.

## 1. Consumo observado

### Historial del Job de procesamiento (Fase 2, disparado por Airflow cada 5 minutos)

Fuente: API de Jobs (`/api/2.1/jobs/runs/list`, Job 747651829197122), corridas exitosas.

| Día | Corridas exitosas | Duración media | Cómputo serverless del día |
|---|---:|---:|---:|
| 20/12/2026 | 67 | 15 s | 17.3 min |
| 21/12/2026 | 90 | 163 s | 244.6 min |
| 22/12/2026 | 91 | 166 s | 251.8 min |

Con el simulador activo, cada corrida dura unos 2 minutos y 45 segundos. El 20/12 las corridas solo validaban, por eso duran 15 s.

### Historial del Job de la plataforma (proyecto final, schedule propio cada 30 minutos)

Fuente: `system.lakeflow_by_principal.job_run_timeline` y `gold.operacion_tareas` (Job 852597573640487), 27/12/2026.

| Corrida (hora de Guatemala) | Disparo | Duración |
|---|---|---:|
| 18:30 | programada | 17.5 min (primera corrida: procesó los lotes acumulados) |
| 19:00 | programada | 4.2 min |
| 19:30 | programada | 3.8 min |
| 20:00 | programada | 3.9 min |
| 20:30 | programada | 9.0 min (justo después de 2 corridas manuales de prueba) |

En régimen, una corrida programada dura **unos 4 minutos**, menos que los 8 que supone la estimación de la sección 3. Por tarea, la media de las corridas exitosas es:

| Tarea | Minutos (media) |
|---|---:|
| bronze | 2.58 |
| gobierno_gold | 1.16 |
| operacion | 1.04 |
| silver_historia_calidad | 0.97 |
| silver_actual | 0.86 |
| contrato_semantica_analitica | 0.76 |
| refrescar_tablero_operacion / comercio | 0.57 / 0.52 |
| gold | 0.46 |
| control_gold | 0.24 |
| marts_fase1 | 0.14 |

La consulta para reproducirlo:

```sql
SELECT task_key, count(*) AS corridas, round(avg(duracion_min), 2) AS min_medio
FROM ss2_grupo13.gold.operacion_tareas
WHERE resultado = 'SUCCEEDED' GROUP BY 1 ORDER BY min_medio DESC;
```

### Consumo en DBU (tabla de sistema)

El tablero de operación (página 2, gráfico 5) y esta consulta leen el consumo real. Necesitan `SELECT` sobre `system.billing`, que solo concede el dueño del catálogo `system` (al 27/12 el permiso no está concedido, por eso el consumo se mide con la duración de las corridas):

```sql
SELECT usage_date, billing_origin_product, sku_name, round(sum(usage_quantity), 3) AS dbu
FROM system.billing.usage
WHERE usage_date >= current_date() - INTERVAL 30 DAYS
GROUP BY ALL ORDER BY usage_date, dbu DESC;
```

El historial de consultas del SQL warehouse se ve en **Query History** o en `system.query.history`.

## 2. Optimizaciones medidas

Las mediciones se hicieron el 25/12/2026 en el Serverless Starter Warehouse. Cada consulta llevaba un filtro distinto para evitar la caché de resultados; los valores vienen de la API de historial de consultas (`/api/2.0/sql/history/queries`, `include_metrics=true`).

### Optimización 1: tabla agregada para los tableros

Las tarjetas y tendencias mensuales leen `gold.comercio_mensual`, una fila por mes, en lugar de agregar en cada consulta la vista por línea `gold.v_lineas`, que une 30 mil líneas con dimensiones y tipo de cambio.

| Consulta | Tiempo total (3 corridas) | Lectura |
|---|---|---|
| Antes: agregar `gold.v_lineas` por mes | 1,145 · 1,003 · 994 ms | Vista que une 4 tablas de silver |
| Después: leer `gold.comercio_mensual` | 371 · 362 · 428 ms | 1 archivo, 4,393 bytes |

**Resultado:** el tiempo baja de unos 1.05 s a 0.39 s (**−63 %**). El ahorro se repite en cada visual del tablero, en cada refresco y en cada pregunta de Genie, y además reduce el tiempo que el warehouse pasa encendido.

### Optimización 2: liquid clustering y OPTIMIZE contra archivos pequeños

Para reproducir el problema se copió `bronze.cdc_eventos` en una tabla de prueba partida en 200 archivos, sin compactación automática, como llegan los lotes de 5 minutos. Luego se aplicó `CLUSTER BY (tabla, op)` y `OPTIMIZE FULL`. La consulta medida es la que hace silver al buscar las rectificaciones de una tabla (`tabla = 'declaracion_linea' AND op = 'u'`).

| | Archivos | Tamaño | Archivos leídos | Bytes leídos | Tiempo total |
|---|---:|---:|---:|---:|---|
| Antes | 200 | 11.3 MB | 200 | 11,295,122 | 586 · 394 · 435 ms |
| Después | 1 | 7.8 MB | 1 | ≤ 7,845,052 | 545 · 421 · 386 ms |

**Resultado:**
- Se abren **199 archivos menos** (−99.5 %).
- La tabla ocupa **31 % menos**, porque la compresión mejora al ordenar los datos.
- El tiempo casi no cambia (unos 0.47 s contra 0.45 s): con 52 mil eventos, el costo fijo de la consulta domina.

El beneficio crece con el volumen. Con lotes cada 5 minutos, bronze acumularía unos 290 archivos por día sin compactar.

En la tabla real, `bronze.cdc_eventos` ya tiene **clustering automático y compactación predictiva** (`clusterByAuto = true`, 8 archivos). Por eso la prueba se hizo sobre una copia, que se borró después.

### Hallazgo de costo: alinear las alertas con el Job

Un SQL warehouse se apaga tras 10 minutos sin uso. Si una alerta lo despierta cada 30 minutos, queda encendido unos 11 minutos de cada 30. Por eso las alertas del bundle están desfasadas 5 minutos después de cada corrida del Job (`0 5/30 * * * ?`), para aprovechar el warehouse que ya encendió la tarea de refresco del tablero. La alerta de anomalías que agrega el integrante 2 debería correr solo cada 6 horas.

## 3. Estimación mensual en un plan pagado (AWS, Premium, pago por uso)

Precios de referencia:

- [Databricks SQL](https://www.databricks.com/product/pricing/databricks-sql): serverless SQL a **0.70 USD/DBU**, con el cómputo incluido.
- [Lakeflow Jobs](https://www.databricks.com/product/pricing/lakeflow-jobs) y [ejemplo de servicios administrados](https://www.databricks.com/product/pricing/managed-services): Jobs serverless a **0.35 USD/DBU**, con el cómputo incluido. Es la tarifa que usa Databricks en sus ejemplos.

Consultados el 25/12/2026. Hay que confirmarlos en la [página de precios](https://www.databricks.com/product/pricing) antes de usarlos.

| Componente | Supuesto | Cálculo | USD/mes |
|---|---|---|---:|
| Job de la plataforma (serverless) | 48 corridas al día de unos 8 min (lakehouse ~3 min + analítica y tableros ~5 min); **1 DBU por hora de tarea** | 48 × 8 min × 30 días = 192 h → 192 DBU × 0.35 | **67** |
| SQL warehouse (2X-Small, 4 DBU/h) | Encendido unos 15 min por corrida del Job (refresco de 2 tableros y alertas) y 2 h diarias de consultas, tableros, Power BI y Genie | (48 × 0.25 h + 2 h) × 30 = 420 h → 1,680 DBU × 0.70 | **1,176** |
| Almacenamiento (S3) | < 1 GB en Delta, más su historial | ~0.023 USD/GB | **< 1** |
| **Total estimado** | | | **≈ 1,245 USD/mes** |

**Qué pesa más:** el SQL warehouse, alrededor del 94 %. Si se refresca cada hora en vez de cada 30 minutos y la ventana de consultas se limita a horario laboral, baja a unos **650 USD/mes**. Por eso la tabla agregada de la optimización 1 vale más que cualquier ahorro en el Job.

**Supuestos que hay que confirmar con `system.billing.usage`:** la tasa real de DBU por hora de las tareas serverless y las horas reales de encendido del warehouse. El consumo de la Free Edition no se cobra, pero la tabla de sistema registra los DBU, así que sirve para recalcular esta estimación con datos medidos.
