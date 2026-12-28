# Relevo al integrante 3 — tableros y Genie
Catálogo de prueba `ss2_grupo13_dev`; producción `ss2_grupo13` después del despliegue del propietario del Job existente. No compartir PAT, secretos ni conexiones con contraseña por Git. La autorización se gestiona mediante los roles definidos por el integrante 1.

## Fuentes
| Objeto | Grano | Uso |
|---|---|---|
| semantica.mv_comercio_exterior | Medidas dinámicas | FOB USD/GTQ, balanza, peso válido, precio, distintos y acumulado histórico |
| semantica.mv_meta_exportaciones | Mes y capítulo | Real vs meta, cumplimiento, brecha |
| semantica.mv_cambios_dua | Día de evento | Anulaciones, rectificaciones |
| semantica.mv_frescura | Lote | Latencia |
| semantica.mv_exportaciones_tamano | Mes/tamaño | Tamaño histórico SCD2 |
| semantica.mv_contexto_anual | Año | Contexto Banco Mundial |
| gold.bi_comercio_mensual | Mes | Power BI: serie, saldo, FOB por moneda, precio |
| gold.bi_meta_mensual | Mes | Semáforos y meta |
| gold.bi_meta_sac | Mes/capítulo | Drill-through por capítulo, sin duplicar metas |
| gold.bi_fob_capitulo_mes | Mes/capítulo | Detalle de comercio por SAC |
| gold.bi_fob_segmento_mes | Mes/capítulo/país/aduana/transporte | Filtros cruzados y detalle, sin metas ni conteo distinto |
| analitica.descriptiva_kpi | Periodo/vista/dimensión/segmento/KPI | Comparaciones y semáforos |
| analitica.diag_variacion_fob | Efecto | Cascada de variación reconciliada |
| analitica.diag_pareto | País | Contribución y Pareto |
| analitica.serie_diaria_control, analitica.anomalias | Día/serie | Banda y detalle |
| analitica.pronostico | Mes/capítulo | FOB futuro, límites, modelo, meta y WAPE |
| analitica.backtest_pronostico | Mes/capítulo/modelo | Evaluación de la predicción |
| analitica.control_calidad | Prueba | Evidencia más reciente de los controles |

Las tablas BI nuevas estarán disponibles tras `03_materializar_bi` y se validan mediante `06_validar_analitica`. Las metric views se consultan con MEASURE(), no SELECT *. Si un lector externo usa materializaciones, sus importes deben coincidir con la metric view. La meta tiene grano mes/capítulo; no relacionarla de forma muchos-a-muchos con las filas de detalle. Mantener dimensiones conformadas y filtros solo donde exista comparabilidad. Para relaciones temporales usar calendario continuo y primer día del mes.

## Referencia de consistencia
```sql
SELECT mes,
       MEASURE(exportaciones_usd) AS exportaciones_usd,
       MEASURE(importaciones_usd) AS importaciones_usd,
       MEASURE(balanza_usd) AS balanza_usd
FROM ss2_grupo13_dev.semantica.mv_comercio_exterior
WHERE mes = DATE '2026-11-01'
GROUP BY mes;
```
Prueba dev: USD 27,826,908.96; USD 83,901,581.95; USD -56,074,672.99. Repetir en catálogo y corte consumidos por el tablero y Genie. Las cifras pueden cambiar por CDC; no codificarlas en visualizaciones.

```sql
SELECT mes, MEASURE(real_con_meta_usd) AS real_comparable,
       MEASURE(meta_positiva_usd) AS meta_comparable,
       MEASURE(cumplimiento_pct) AS cumplimiento_pct
FROM ss2_grupo13_dev.semantica.mv_meta_exportaciones
GROUP BY mes ORDER BY mes;
```
Sin meta positiva, cumplimiento nulo. En DAX, para varios meses o capítulos, utilizar DIVIDE(SUM(real_con_meta_usd), SUM(meta_positiva_usd)); dar formato porcentual, sin multiplicar por 100 si Power BI aplica el formato. Para precio, dividir SUM(fob_peso_valido_usd) entre SUM(peso_exportado_kg). No sumar conteos distintos de declaraciones por capítulo ni promediar ratios.

## What-if: tipo de cambio
Crear parámetro de variación de tasa (por ejemplo -10% a +10%, paso 1%, default 0%) y medida de escenario sobre FOB GTQ a tasa válida. La tasa no altera FOB USD; el escenario no asume que los exportadores cambien comportamiento. No incluir líneas sin tasa en la conversión.

Consulta verificable, ejemplo +5% en noviembre:
```sql
WITH b AS (
  SELECT MEASURE(exportaciones_gtq) AS base_gtq,
         MEASURE(exportaciones_usd) AS base_usd
  FROM ss2_grupo13_dev.semantica.mv_comercio_exterior
  WHERE mes = DATE '2026-11-01'
)
SELECT base_usd, base_gtq, base_gtq * 1.05 AS escenario_gtq,
       base_gtq * 0.05 AS diferencia_gtq
FROM b;
```
Usar medida DAX sobre el resultado de la metric view materializado, no repetir el cálculo de conversión por tasa: FOB escenario GTQ = SUM(exportaciones_gtq) * (1 + valor_parametro_decimal). Si se recalcula la misma meta USD en GTQ con la misma tasa, el porcentaje de cumplimiento no cambia por ese factor; no presentar el efecto nominal como crecimiento real.

## Pronóstico y alertas
```sql
SELECT capitulo, mes, valor_pronosticado, limite_inferior, limite_superior,
       meta_fob_usd, cumplimiento_pronosticado_pct,
       modelo, wape_baseline_pct, wape_modelo_pct
FROM ss2_grupo13_dev.analitica.pronostico ORDER BY capitulo, mes;
```
Usar los valores, límites y errores de las filas generadas, no valores escritos a mano. En el tablero, señalar claramente que se pronostican los cinco capítulos principales, no todo el comercio.

## Seguridad y entrega
El rol analista puede consultar Gold, semántica y analítica según los GRANT del administrador. El rol ejecutivo tiene acceso a semántica, no automáticamente a analítica/Gold. Cualquier dashboard que publique cifras agregadas usando credenciales del propietario exige revisar quién tiene acceso al dashboard; no otorgar accesos generales a detalle de empresas. El propietario debe comprobar las etiquetas y certificación, linaje y SHOW GRANTS. El integrante 3 prepara sus preguntas, SQL de referencia y resultados esperados para evaluación de Genie sin usar cifras inventadas.

## Demo / prueba integral (pasos)

> Documentar aquí la prueba integral (puede usarse en lugar de `demo.md`).

1. **Cambio controlado en base del kit** (indicar tabla/campo/valor y hora):
   - Cambio: <!-- PENDIENTE -->
   - Hora: <!-- PENDIENTE -->
2. **CDC/Kafka**: confirmar captura del cambio (topic/offset/evento). Evidencia: <!-- captura/log -->
3. **Airflow**: corrida del DAG que deposita lote. Run ID/hora: <!-- PENDIENTE -->
4. **Volumen/lakehouse**: archivo/lote visible en bronze/raw. Ruta: <!-- PENDIENTE -->
5. **Job Databricks**: `ss2_final_plataforma` ejecutado (programado o manual según caso). Run ID/hora: <!-- PENDIENTE -->
6. **Gold/metric view**: consulta antes/después mostrando el cambio. SQL/captura: <!-- PENDIENTE -->
7. **Tableros/Genie**: reflejo del cambio en Power BI/self-service/Genie. Captura: <!-- PENDIENTE -->

| Etapa | Inicio | Fin | Duración | Evidencia |
|---|---|---|---:|---|
| Cambio en fuente | PENDIENTE | PENDIENTE | PENDIENTE | |
| CDC/Kafka | PENDIENTE | PENDIENTE | PENDIENTE | |
| Airflow/depósito | PENDIENTE | PENDIENTE | PENDIENTE | |
| Job (bronze->gold/semántica) | PENDIENTE | PENDIENTE | PENDIENTE | |
| Visible en tablero/chat | PENDIENTE | PENDIENTE | PENDIENTE | |
| **Latencia total** | PENDIENTE | PENDIENTE | **PENDIENTE** | |

## Genie Q20 — resolución

- Pregunta: “¿En cuántos meses de 2026 el cumplimiento de la meta fue menor al 90%?”
- **Respuesta esperada (prod, `ss2_grupo13`, 28/12/2026):** `meses_bajo_90 = 0`.
- Desglose: enero–noviembre sin cumplimiento comparable (`NULL`, sin meta positiva); diciembre = 1,372.61% (> 90%). Los meses `NULL` no cuentan como `< 90`.
- SQL de referencia (acotado a 2026):
  ```sql
  WITH m AS (
    SELECT mes, MEASURE(cumplimiento_pct) AS cumplimiento_pct
    FROM ss2_grupo13.semantica.mv_meta_exportaciones
    WHERE mes >= DATE '2026-01-01' AND mes < DATE '2027-01-01'
    GROUP BY mes
  )
  SELECT COUNT(*) AS meses_bajo_90 FROM m WHERE cumplimiento_pct < 90;
  ```
- Nota: un resultado anterior de 12 se obtuvo sin límite superior de año y no corresponde solo a 2026. Genie respondió 0 en Ronda 1: marcado como correcto.

## Evidencias y cierre

- Evidencia visual/enlaces: [evidencia_integrante3.md](evidencia_integrante3.md).
- Evaluación Genie: [../evaluacion/evaluacion_genie.csv](../evaluacion/evaluacion_genie.csv).
- Consistencia: [consistencia.md](consistencia.md).
- Evidencias plataforma/Job: [evidencias_plataforma.md](evidencias_plataforma.md).

### Checklist antes de entrega final

- [ ] PBIX final en `final/tableros/FaseFinal.pbix` (versión entregable).
- [ ] Power BI con todos los requisitos (BSC, forecast, what-if, DAX temporal, drill-through).
- [ ] Self-service con 6 visualizaciones y filtros cruzados; evidencia de pregunta nueva.
- [ ] Genie Ronda 2 registrada y exactitud calculada (`aciertos/20`) en ambas rondas.
- [ ] Consistencia de 3 KPI completada en Gold, metric view, Power BI, Preset/Superset y Genie (mismo periodo/filtro).
- [ ] Q20 verificada en prod y respuesta esperada fijada.
- [ ] Tres días distintos de corridas programadas exitosas (`By scheduler`) documentadas.
- [ ] Demo/prueba integral documentada con tiempos por etapa y latencia total.
- [ ] Capturas/enlaces en `evidencia_integrante3.md` (sin tokens/contraseñas).
- [ ] ADR/README actualizados; ZIP/tag final solo cuando la integración esté validada.

