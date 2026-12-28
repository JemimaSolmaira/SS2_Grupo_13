# Evidencias de la plataforma en la nube y del gobierno (integrante 1)

Resultados obtenidos el 27/12/2026 en el workspace del grupo (catálogo `ss2_grupo13`, SQL warehouse «Serverless Starter Warehouse»). Cada sección incluye la consulta con la que se reproduce en el SQL Editor.

## 1. Despliegue del bundle

| Destino | Catálogo | Recursos creados por `databricks bundle deploy` | Schedule |
|---|---|---|---|
| `prod` | `ss2_grupo13` | Job `ss2_final_plataforma`, tableros «Operación de la plataforma» y «Comercio exterior (Fase 2)», alerta `alerta_sla_frescura`, volumen `bronze.marts_fase1` | Activo, `0 0/30 * * * ?` (America/Guatemala) |
| `dev` | `ss2_grupo13_dev` | Los mismos recursos, con el prefijo `[dev <usuario>]` | En pausa (modo development) |

Nada de lo anterior se creó a mano en la consola.

El destino `dev` vive en el mismo workspace, en un catálogo aparte (`ss2_grupo13_dev`). Sus volúmenes `cdc_raw` y `api_raw` tienen una copia de los archivos de prod, así que el Job de dev procesa datos reales sin tocar el catálogo de prod. Los tableros leen el catálogo de cada destino (`dataset_catalog` del bundle), no uno escrito en las consultas.

Comandos:

```bash
cd final/nube
databricks bundle validate -t prod --profile <perfil>
databricks bundle deploy   -t prod --profile <perfil>
databricks bundle run plataforma_final -t prod --profile <perfil>
```

## 2. Corridas del Job

```sql
SELECT trigger_type, result_state, count(*) AS corridas
FROM system.lakeflow_by_principal.job_run_timeline
WHERE job_id = 852597573640487
GROUP BY ALL;
```

El 27/12 a las 20:30, el Job llevaba 7 corridas exitosas, de unos 10 minutos cada una: 4 programadas (`CRON`) y 3 manuales. Tuvo 1 falla, la primera corrida (18:20), antes de que se concediera el permiso de certificación; se corrigió en `plataforma/03_ejecutar_sql.py`.

## 3. Permisos por rol (`gobierno/02_permisos.sql`)

Los roles son grupos **de cuenta**: `ss2_ejecutivo`, `ss2_analista` y `ss2_equipo`. Unity Catalog no acepta grupos locales del workspace.

```sql
SHOW GRANTS ON CATALOG ss2_grupo13;
SHOW GRANTS ON SCHEMA ss2_grupo13.semantica;
SHOW GRANTS ON SCHEMA ss2_grupo13.gold;
SHOW GRANTS `ss2_ejecutivo` ON SCHEMA ss2_grupo13.gold;   -- vacío: el ejecutivo no lee gold
```

| Rol | Catálogo | Esquemas |
|---|---|---|
| `ss2_ejecutivo` | USE CATALOG | `semantica`: USE SCHEMA, SELECT |
| `ss2_analista` | USE CATALOG | `gold`, `semantica`, `analitica`: USE SCHEMA, SELECT |
| `ss2_equipo` | ALL PRIVILEGES | todos (es el único rol que escribe) |

## 4. Protección de datos (`gobierno/03_proteccion_datos.sql`)

**Máscara de columna.** `silver.empresa.razon_social` usa la función `gobierno.mascara_razon_social`:

```sql
SELECT * FROM ss2_grupo13.information_schema.column_masks;
SELECT codigo, razon_social FROM ss2_grupo13.silver.empresa ORDER BY codigo LIMIT 3;
```

| Quién consulta | `EMP-0001` |
|---|---|
| Integrante de `ss2_equipo` | Importadora La Ceiba 1, S.A. |
| Cualquier otro usuario | Empresa EMP-0001 |

**Filtro de filas.** La vista dinámica `gold.v_comercio_regional` muestra todo a `ss2_equipo` y a `ss2_analista`. Un usuario registrado en `gobierno.acceso_regional` solo ve las aduanas de su región. Como integrante del equipo se ven las 5 regiones:

| Región | Líneas |
|---|---:|
| Central | 8,259 |
| Metropolitana | 9,172 |
| Nororiente | 13,136 |
| Suroccidente | 4,902 |
| Suroriente | 4,268 |

Prueba con un usuario regional:

```sql
INSERT INTO ss2_grupo13.gobierno.acceso_regional VALUES ('<correo de prueba>', 'Suroccidente');
-- con ese usuario: SELECT region_aduana, count(*) FROM ss2_grupo13.gold.v_comercio_regional GROUP BY 1;  → solo Suroccidente
```

## 5. Documentación, etiquetas y certificación (`gobierno/01_comentarios_etiquetas_gold.sql`)

El Job reaplica este archivo en cada corrida (tarea `gobierno_gold`), porque las tablas gold se recrean.

```sql
SELECT table_name, comment IS NOT NULL AS con_comentario FROM ss2_grupo13.information_schema.tables WHERE table_schema = 'gold';
SELECT schema_name, table_name, tag_name, tag_value FROM ss2_grupo13.information_schema.table_tags ORDER BY 1, 2, 3;
SELECT schema_name, table_name FROM ss2_grupo13.information_schema.table_tags WHERE tag_name = 'system.certification_status' AND tag_value = 'certified';
```

**Activos certificados (`system.certification_status = certified`):**
- `gold.comercio_diario`
- `gold.comercio_mensual`
- `gold.avance_meta_sac`
- `gold.cambios_dua`
- `gold.frescura`
- `gold.v_lineas`

`gold.fact_operacion_comercio` se certifica en cuanto exista, cuando corra el DAG `final_exportar_marts`.

## 6. Linaje de Unity Catalog

Fuente: API `/api/2.0/lineage-tracking/table-lineage`, o la pestaña **Lineage** de cada tabla en Catalog Explorer.

```text
volumen bronze.cdc_raw (archivos de Debezium)
  → bronze.cdc_eventos
  → bronze.cdc_eventos_validos            (y silver.cuarentena_eventos para los rechazados)
  → silver.declaracion, silver.declaracion_linea, silver.tipo_cambio, silver.producto_sac, …
  → gold.v_lineas
  → gold.comercio_diario → gold.comercio_mensual → gold.comercio_contexto_anual
                         → gold.avance_meta_sac, gold.exportaciones_tamano, gold.v_comercio_regional
```

El último tramo, de `gold.v_lineas` a la metric view de `semantica`, aparece cuando el integrante 2 cree las metric views.

## 7. Observabilidad y SLA

```sql
SELECT lote, latencia_min, cumple_sla FROM ss2_grupo13.gold.operacion_lotes ORDER BY ingestado_en DESC LIMIT 3;
SELECT * FROM ss2_grupo13.gold.operacion_tareas ORDER BY inicio DESC LIMIT 20;
```

- 131 lotes registrados.
- Los últimos 3 lotes tardaron entre 4.6 y 12.6 minutos y cumplen el SLA de 45 minutos.
- La duración por tarea se lee de `system.lakeflow_by_principal` (63 filas al 27/12).
- La alerta `alerta_sla_frescura` evalúa `gold.operacion_sla` cada 30 minutos. Si la consulta no devuelve filas, la alerta se dispara, porque no hay datos frescos.

## 8. Verificación de tres días de corridas programadas

La rúbrica pide evidencia de ejecuciones exitosas en **tres días distintos**. Registrar al menos una corrida `By scheduler` exitosa por día.

| Fecha | Hora | Run ID | Disparador | Estado | Duración | Evidencia |
|---|---|---:|---|---|---:|---|
| 27/12/2026 | 6:30 p. m. | 410832176832306 | By scheduler | Succeeded | 17 min 30 s | Job › Runs (primera de 10 programadas exitosas del día) |
| 28/12/2026 | 3:00 p. m. | 952390917344001 | By scheduler | Succeeded | 20 min 41 s | ![PENDIENTE captura run 28/12](./img/job_run_2026-12-28_1500.png) |
| 29/12/2026 | <!-- completar --> | <!-- completar --> | By scheduler | PENDIENTE | <!-- --> | <!-- captura cuando ocurra --> |

Notas:
- La fila del 28/12/2026 corresponde a una corrida programada exitosa observada; la captura debe guardarse en `final/docs/img/job_run_2026-12-28_1500.png` (o ruta equivalente) y enlazarse.
- Las corridas fallidas del mismo día no se presentan como exitosas.
- No usar capturas con secretos/tokens.

## 9. Limitaciones conocidas

- **Tres días de corridas programadas:** el Job en la nube se desplegó el 27/12, así que el historial programado empieza ese día. Antes, la Fase 2 corría con un Job disparado por Airflow (`ss2_fase2_procesamiento_cdc`), con corridas exitosas del 20 al 22/12 y el 27/12 (ver `docs/costos.md`). Falta confirmar/capturar la corrida programada exitosa del tercer día (29/12/2026 o la fecha que corresponda).
- **Totales por día** (Jobs API, `runs/list`): el 27/12 hubo 10 corridas programadas exitosas y 1 fallida; el 28/12, 24 programadas exitosas y 4 fallidas.
- **Corridas fallidas del 28/12 (10:30, 11:00, 11:30 y 12:30):** una tarea de analítica esperaba cómputo serverless sin ejecutar nada hasta vencer su límite. Se corrigió con `retry_on_timeout`, límites de 3 minutos y 3 reintentos (PR #25 y #26). Desde las 13:00 todas las corridas terminan bien, algunas después de 1 reintento.
- **Cuota diaria de Free Edition:** el 28/12, después de la corrida de las 15:00, el Job dejó de lanzar corridas y el SQL warehouse rechazó consultas. Es el límite diario de cómputo de Free Edition: el cómputo se apaga hasta el día siguiente sin borrar datos. Con 21 tareas, una corrida usa unos 20 minutos de cómputo serverless cada 30 minutos.
- **Tablas de sistema:** `system.billing` y `system.lakeflow` requieren permisos que solo concede el dueño del catálogo `system`. La duración de las tareas se lee de `system.lakeflow_by_principal`. El consumo en DBU queda pendiente de ese permiso.
