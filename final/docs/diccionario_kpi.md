# Diccionario de KPI

Fuente: las definiciones YAML de `semantica/01_metric_views.py` y Gold de la Fase 2. Las metas provienen de `silver.metas` vía `gold.avance_meta_sac`; no se inventan ni se imputan.

## Umbrales propuestos (pendientes de aprobación de negocio)

- Cumplimiento FOB: verde ≥ 100%, amarillo ≥ 90% y < 100%, rojo < 90%; sin meta positiva = sin evaluación. Estos umbrales son propuesta, no metas nuevas. No aplicar a meses incompletos como si estuvieran cerrados.
- Latencia: SLA de plataforma ≤ 2,700 segundos (45 min) por lote; mayor = incumplimiento. No aplicar el SLA de lote a un promedio sin indicarlo.
- Otros KPI: mostrar referencia previa y tendencia; no asignar semáforos de cumplimiento sin meta autorizada.

## mv_comercio_exterior

FOB y volumen de líneas DUA activas y válidas; moneda según tasa vigente. No contiene metas.

| Medida | Fórmula | Unidad y alcance |
|---|---|---|
| `exportaciones_usd` | `SUM(CASE WHEN tipo_operacion = 'Exportación' THEN valor_fob_usd END)` | USD. Suma de FOB USD de exportación; nulo sin exportaciones. |
| `importaciones_usd` | `SUM(CASE WHEN tipo_operacion = 'Importación' THEN valor_fob_usd END)` | USD. Suma de FOB USD de importación. |
| `balanza_usd` | `COALESCE(MEASURE(exportaciones_usd), 0) - COALESCE(MEASURE(importaciones_usd), 0)` | USD. Exportaciones menos importaciones. |
| `exportaciones_gtq` | `SUM(CASE WHEN tipo_operacion = 'Exportación' THEN valor_fob_gtq END)` | GTQ. FOB GTQ por línea redondeado en Gold; no incluye líneas sin tasa. |
| `importaciones_gtq` | `SUM(CASE WHEN tipo_operacion = 'Importación' THEN valor_fob_gtq END)` | GTQ. FOB GTQ de importación, excluye líneas sin tasa. |
| `balanza_gtq` | `COALESCE(MEASURE(exportaciones_gtq), 0) - COALESCE(MEASURE(importaciones_gtq), 0)` | GTQ. FOB exportaciones GTQ menos importaciones GTQ. |
| `lineas_sin_tasa` | `COUNT_IF(tasa_cambio IS NULL)` | Número (ver descripción). Cuenta líneas de operaciones reconocidas sin tasa vigente. |
| `peso_exportado_kg` | `SUM(CASE WHEN tipo_operacion = 'Exportación' AND peso_neto_kg > 0 THEN peso_neto_kg END)` | Número (ver descripción). Suma de pesos positivos de exportaciones. |
| `fob_peso_valido_usd` | `SUM(CASE WHEN tipo_operacion = 'Exportación' AND peso_neto_kg > 0 THEN valor_fob_usd END)` | USD. FOB USD de exportaciones con peso positivo, base comparable de precio. |
| `precio_usd_kg` | `TRY_DIVIDE(MEASURE(fob_peso_valido_usd), MEASURE(peso_exportado_kg))` | Número (ver descripción). FOB de líneas con peso positivo dividido por sus kg; no es promedio de precios individuales. |
| `declaraciones` | `COUNT(DISTINCT declaracion_id)` | Número (ver descripción). Conteo distinto, no sumar por capítulos. |
| `exportaciones_acumuladas_usd` | `SUM(CASE WHEN tipo_operacion = 'Exportación' THEN valor_fob_usd END)` | USD. Acumulado histórico por mes, no reinicia al cambiar de año. |

Grano de origen: línea DUA; las dimensiones determinan el grano de consulta.

## mv_meta_exportaciones

Real y meta mensual por capítulo; no unir metas a líneas DUA.

| Medida | Fórmula | Unidad y alcance |
|---|---|---|
| `real_fob_usd` | `SUM(real_fob_usd)` | USD. Suma del real de todos los capítulos, incluso sin meta. |
| `meta_fob_usd` | `SUM(meta_fob_usd)` | USD. Suma de las metas existentes, no se imputan metas ausentes. |
| `real_con_meta_usd` | `SUM(CASE WHEN meta_fob_usd > 0 THEN real_fob_usd END)` | USD. Real de los pares mes y capítulo con meta positiva. |
| `meta_positiva_usd` | `SUM(CASE WHEN meta_fob_usd > 0 THEN meta_fob_usd END)` | USD. Solo metas positivas para evaluar cumplimiento. |
| `cumplimiento_pct` | `ROUND(100 * TRY_DIVIDE(MEASURE(real_con_meta_usd), MEASURE(meta_positiva_usd)), 2)` | Número (ver descripción). Porcentaje 0–100 o mayor; ponderado por meta positiva. Nulo si no hay meta positiva. |
| `brecha_meta_usd` | `MEASURE(real_con_meta_usd) - MEASURE(meta_positiva_usd)` | USD. Real comparable menos meta positiva; nulo sin meta positiva. |
| `fob_sin_meta_usd` | `SUM(CASE WHEN sin_meta THEN real_fob_usd ELSE 0 END)` | USD. FOB sin meta asignada; se reporta separado. |

Grano de origen: mes × capítulo SAC; las dimensiones determinan el grano de consulta.

## mv_cambios_dua

Eventos CDC válidos por fecha del cambio en Guatemala, no por fecha de aceptación.

| Medida | Fórmula | Unidad y alcance |
|---|---|---|
| `dua_anuladas` | `SUM(dua_anuladas)` | Número (ver descripción). Suma de DUA distintas anuladas por día; no es distinct global. |
| `rectificaciones` | `SUM(rectificaciones)` | Número (ver descripción). Updates válidos con cambio de FOB. |
| `fob_rectificado_neto_usd` | `SUM(fob_rectificado_neto_usd)` | USD. Suma de diferencias después menos antes. |
| `fob_rectificado_abs_usd` | `SUM(fob_rectificado_abs_usd)` | USD. Suma de magnitudes absolutas de rectificación. |

Grano de origen: día de evento; las dimensiones determinan el grano de consulta.

## mv_frescura

Frescura por lote de CDC real, medida desde el último cambio hasta Gold.

| Medida | Fórmula | Unidad y alcance |
|---|---|---|
| `eventos_cdc` | `SUM(eventos_cdc)` | Número (ver descripción). Cantidad de eventos de lotes reales. |
| `lotes` | `COUNT(*)` | Número (ver descripción). Una fila por lote en Gold. |
| `latencia_promedio_seg` | `AVG(latencia_seg)` | Número (ver descripción). Promedio por lote, no ponderado por eventos. |
| `latencia_max_seg` | `MAX(latencia_seg)` | Número (ver descripción). Mayor latencia entre lotes. |

Grano de origen: lote CDC; las dimensiones determinan el grano de consulta.

## mv_exportaciones_tamano

Exportaciones por tamaño de empresa SCD2 vigente a la fecha de declaración.

| Medida | Fórmula | Unidad y alcance |
|---|---|---|
| `exportaciones_usd` | `SUM(exportaciones_usd)` | USD. Suma FOB de registros en Gold por tamaño histórico. |
| `declaraciones` | `SUM(declaraciones)` | Número (ver descripción). Suma de conteos por mes, tamaño y origen de Gold. |
| `lineas` | `SUM(lineas)` | Número (ver descripción). Suma de líneas de exportación agrupadas por tamaño. |

Grano de origen: mes × tamaño × origen; las dimensiones determinan el grano de consulta.

## mv_contexto_anual

Contexto anual sintético y externo de Banco Mundial; no sumar porcentajes macroeconómicos.

| Medida | Fórmula | Unidad y alcance |
|---|---|---|
| `exportaciones_fob_usd` | `SUM(exportaciones_fob_usd)` | USD. FOB sintético anual de Gold. |
| `importaciones_fob_usd` | `SUM(importaciones_fob_usd)` | USD. FOB sintético anual de Gold. |
| `bm_exportaciones_pct_pib` | `CASE WHEN COUNT(DISTINCT anio) = 1 THEN MAX(bm_exportaciones_pct_pib) END` | Número (ver descripción). Indicador externo anual, no equivalente a FOB sintético. Nulo si se agrupan varios años. |
| `bm_pib_crecimiento_pct` | `CASE WHEN COUNT(DISTINCT anio) = 1 THEN MAX(bm_pib_crecimiento_pct) END` | Número (ver descripción). Indicador externo anual. Nulo si se agrupan varios años. |
| `bm_inflacion_pct` | `CASE WHEN COUNT(DISTINCT anio) = 1 THEN MAX(bm_inflacion_pct) END` | Número (ver descripción). Indicador externo anual. Nulo si se agrupan varios años. |

Grano de origen: año; las dimensiones determinan el grano de consulta.
