# Contratos de tareas: relevo del integrante 1 al integrante 2

Este documento fija lo que entrega la plataforma (integrante 1) y lo que agrega la capa semántica y analítica (integrante 2).
El Job ya corre con tareas reales hasta gold, marts, gobierno y operación. En el punto de relevo está la tarea
`contrato_semantica_analitica` (`plataforma/04_contrato_semantica_analitica.py`):

- **Falla** si falta alguna de las entradas de la sección 2, que son responsabilidad del integrante 1.
- **Informa** qué salidas de la sección 3 existen todavía. No crea ni simula datos.

## 1. Entorno

| Elemento | Valor |
|---|---|
| Workspace `prod` | Workspace del grupo (perfil `ss2-prod` del CLI; el host está en `~/.databrickscfg`, nunca en Git) |
| Workspace `dev` | Workspace propio de cada integrante (perfil `ss2-dev`), catálogo `ss2_grupo13_dev` |
| Catálogo | `ss2_grupo13` con `bronze`, `silver`, `gold`, `semantica` y `analitica` (`plataforma/00_esquemas.sql`) |
| SQL warehouse | «Serverless Starter Warehouse» (el bundle lo busca por nombre: `${var.warehouse_id}`) |
| Job | `ss2_final_plataforma`, cada 30 minutos, zona America/Guatemala |
| Bundle | `final/nube/` (`databricks.yml` y `resources/`) |
| Volúmenes | `bronze.cdc_raw` (lotes CDC), `bronze.api_raw` (tipo de cambio y metas), `bronze.marts_fase1` (marts de la Fase 1) |

## 2. Entradas que entrega el integrante 1

Conteos tomados el 25/12/2026. Cambian con cada lote del simulador.

| Tabla | Grano | Filas | Columnas de negocio |
|---|---|---|---|
| `gold.v_lineas` | línea de DUA vigente | 30,575 | `fecha_aceptacion`, `tipo_operacion`, `capitulo`, `pais_id`, `aduana_id`, `empresa_id`, `medio_transporte`, `peso_neto_kg`, `valor_fob_usd`, `valor_fob_gtq`, `tasa_cambio` |
| `gold.comercio_diario` | día | 916 | exportaciones, importaciones y balanza en USD y GTQ; `lineas_sin_tasa` |
| `gold.comercio_mensual` | mes | 36 | las mismas medidas por mes |
| `gold.avance_meta_sac` | mes × capítulo SAC | 392 | `real_fob_usd`, `meta_fob_usd`, `cumplimiento_pct`, `sin_meta` |
| `gold.exportaciones_tamano` | mes × tamaño de empresa | 146 | `declaraciones`, `lineas`, `exportaciones_usd`, `origen_tamano` |
| `gold.cambios_dua` | día de evento | 2 | `dua_anuladas`, `rectificaciones`, `fob_rectificado_neto_usd`, `fob_rectificado_abs_usd` |
| `gold.frescura` | lote CDC | 78 | `eventos_cdc`, `max_ts_origen`, `llegada_gold`, `latencia_seg` |
| `silver.metas` | mes × capítulo SAC | 104 | `meta_fob_usd`; de 2026-12 a 2027-12 |
| `silver.pais`, `silver.aduana`, `silver.declaracion_empresa` | catálogos | — | región, acuerdo comercial, tipo de aduana, tamaño de empresa |
| `gold.fact_operacion_comercio` y `gold.dim_*` | marts de la Fase 1 | según corte | `dim_empresa` es SCD2; control en `gold.control_marts_fase1` |
| `gold.operacion_lotes`, `gold.operacion_tareas`, `gold.operacion_sla` | lote / tarea / corrida | — | observabilidad y SLA de frescura (45 minutos) |

Reglas de los datos:

- **Moneda:** el FOB viene en USD. El valor en GTQ usa la tasa del día de aceptación (`tasa_cambio`). Las líneas sin tasa se cuentan en `lineas_sin_tasa`.
- **Fecha:** `fecha_aceptacion` de la DUA. Diciembre de 2026 viene inflado por el simulador. El último mes completo es noviembre de 2026.
- **Metas:** solo existen de 2026-12 a 2027-12. Antes de esa fecha, `avance_meta_sac.sin_meta = true`.
- **Calidad:** reglas en `silver.metricas_calidad`. `fase2/lakehouse/05_control_job.py` exige 104 metas válidas y el resto de controles de la Fase 2.

## 3. Salidas que agrega el integrante 2

| Tarea del Job (reemplaza a `contrato_semantica_analitica`) | Salida esperada |
|---|---|
| `metric_views` | `semantica.mv_comercio_exterior` (mínimo 8 medidas, con una de ventana), `semantica.mv_meta_exportaciones`, `semantica.mv_cambios_dua`, `semantica.mv_frescura` |
| `validar_metric_views` | Falla si una medida de las metric views no coincide con gold |
| `analitica_descriptiva` | `analitica.descriptiva_kpi`: contra meta, mes anterior y año anterior |
| `diagnostico_variacion` | `analitica.diag_variacion_fob`: precio, volumen, mezcla y tipo de cambio, reconciliado |
| `diagnostico_pareto` | `analitica.diag_pareto` (Pareto o contribución por dimensión) |
| `anomalias` | `analitica.anomalias` (fecha, serie, observado, esperado, severidad) y `analitica.serie_diaria_control` |
| `pronostico` | `analitica.pronostico` (valor e intervalo, 5 capítulos SAC, próximo trimestre) y `analitica.backtest_pronostico` |
| `gobierno_semantica_analitica` | Comentarios, etiquetas, permisos y certificación de `semantica` y `analitica` |

Al integrarlas, el integrante 2 también:

1. Agrega `../semantica` y `../analitica` a `sync.paths` en `nube/databricks.yml`.
2. Cambia la dependencia de `operacion` a su última tarea.
3. Agrega la alerta de anomalías en `nube/resources/alertas.yml`. Para no despertar el warehouse de más, debe correr cada 6 horas.
4. Completa el espacio reservado del tablero de operación (`nube/dashboards/operacion.lvdash.json`) con la serie diaria contra la banda de control y la tabla de anomalías.

Los notebooks reciben el parámetro `catalogo` (`${var.catalogo}`), para que el mismo código corra en `dev` y en `prod`.
