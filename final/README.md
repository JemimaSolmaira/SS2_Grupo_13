# Proyecto final — Plataforma analítica en la nube y chat sobre los datos

Grupo 13 · Dominio **comercio exterior** · Databricks Free Edition (catálogo `ss2_grupo13`).

![Arquitectura](docs/arquitectura.png)

## Estructura

| Carpeta | Contenido |
|---|---|
| `nube/` | Declarative Automation Bundle: `databricks.yml` (destinos `dev` y `prod`), `resources/` (Job, tableros, alertas, volumen) y `dashboards/` (tablero de operación) |
| `plataforma/` | Esquemas del catálogo, carga de los marts de la Fase 1 en gold, observabilidad (`operacion_*`), ejecutor de SQL versionado y contrato de relevo con el integrante 2 |
| `gobierno/` | Grupos, comentarios, etiquetas, certificación, `GRANT`, máscara de columna y vista regional |
| `docs/` | Arquitectura, ADR-0003, costos y contratos de tareas |

Las carpetas `semantica/` y `analitica/` implementan las salidas del integrante 2 conforme a [docs/contratos_tareas.md](docs/contratos_tareas.md).

En otras carpetas del repositorio:

- `fase1/dags/final_exportar_marts.py`: exportación de los marts de la Fase 1 al volumen.
- `fase2/airflow/dags/fase2_cdc_pipeline.py`: con `SS2_DISPARAR_JOB=false`, el DAG solo deposita los lotes.

## Despliegue en un workspace nuevo

Requisitos: [Databricks CLI](https://docs.databricks.com/aws/en/dev-tools/cli/install) 0.250 o superior, y un usuario con permisos sobre el catálogo del destino.

1. **Autenticación**, sin tokens en el repositorio:
   ```bash
   databricks auth login --host https://<workspace>.cloud.databricks.com --profile ss2-dev    # o ss2-prod
   ```
   Si el perfil tiene otro nombre, se pasa con `--profile <perfil>` en cada comando del bundle.
2. **Catálogo, esquemas y volúmenes.** El destino necesita el catálogo (`ss2_grupo13` o `ss2_grupo13_dev`) con bronze, silver y gold, y los volúmenes `bronze.cdc_raw` y `bronze.api_raw`. Los esquemas `semantica` y `analitica` se crean una vez con `plataforma/00_esquemas.sql`. El volumen `bronze.marts_fase1` lo crea el bundle.
   
   En el grupo, `dev` usa el catálogo `ss2_grupo13_dev` del mismo workspace, con una copia de los archivos de `cdc_raw` y `api_raw` de prod. Así se prueba un cambio con datos reales sin tocar prod.
3. **Validar y desplegar:**
   ```bash
   cd final/nube
   databricks bundle validate -t dev
   databricks bundle deploy -t dev          # en dev el schedule queda en pausa y los nombres llevan [dev <usuario>]
   databricks bundle run plataforma_final -t dev
   # Solo el propietario del despliegue prod existente, después de aprobar el PR:
   databricks bundle deploy -t prod         # schedule activo cada 30 min
   ```
4. **Gobierno inicial**, una sola vez y como administrador:
   - `gobierno/00_grupos.sh <correos>`. Los grupos deben ser **de cuenta**: Unity Catalog no acepta grupos locales del workspace en un `GRANT`;
   - en el SQL Editor, `gobierno/02_permisos.sql` y `gobierno/03_proteccion_datos.sql`.
   
   El Job reaplica en cada corrida los comentarios, las etiquetas y la certificación (`01_comentarios_etiquetas_gold.sql`).
5. **Marts de la Fase 1.** En `fase1/.env` se completan `DW_MARTS_URI`, `DATABRICKS_HOST` y `DATABRICKS_TOKEN` (ver `.env.example`) y se activa el DAG `final_exportar_marts`. La tarea `marts_fase1` del Job valida conteos y sumas contra el manifiesto.
6. **Airflow de la Fase 2.** Con `SS2_DISPARAR_JOB=false`, el DAG ya no dispara el Job viejo, que se pausa o borra.

## El Job `ss2_final_plataforma`

```text
bronze → silver_actual → silver_historia_calidad → gold → control_gold → marts_fase1 → gobierno_gold
  → metric_views → validar_metric_views → materializar_bi → analitica_descriptiva
  → diagnostico_variacion → diagnostico_pareto → anomalias → pronostico → control_analitica
  → gobierno_semantica_analitica → operacion → [refrescar tablero de operación | refrescar tablero de comercio]
```

El contrato provisional se reemplaza por las tareas de cálculo, validación y gobierno. El pronóstico declara statsmodels 0.14.6 en su entorno serverless. El destino dev queda pausado; el propietario del despliegue existente promueve a prod después de verificar permisos y datos.

- **Schedule:** `0 0/30 * * * ?`, zona America/Guatemala.
- **Reintentos:** 1 o 2 por tarea, con espera de 1 minuto.
- **Tiempo máximo:** por tarea y de 90 minutos para todo el Job.
- **Correo** a quien despliega cuando una tarea falla.
- **Una sola corrida a la vez.**

## Observabilidad y SLA

**SLA de frescura:** un cambio en la fuente está en gold en **45 minutos o menos**.

| Tabla | Grano | Contenido |
|---|---|---|
| `gold.operacion_lotes` | lote | Filas en bronze, resultado de las reglas de calidad, latencia y cumplimiento del SLA |
| `gold.operacion_tareas` | corrida × tarea | Duración y resultado de cada tarea (`system.lakeflow_by_principal`) |
| `gold.operacion_sla` | corrida | Foto de la frescura del último lote |

Alertas SQL definidas en el bundle:

- **SLA incumplido:** se evalúa cada 30 minutos.
- **Anomalías de severidad alta:** evalúa las anomalías de los últimos siete días cada seis horas.

El tablero de AI/BI **«SS2 G13 - Operación de la plataforma»** muestra frescura, calidad, duración y consumo, con la serie diaria, bandas de control y detalle de anomalías. Se actualiza al final de cada corrida.

## Documentos

- [ADR-0003](docs/adr/0003-plataforma-en-la-nube.md): por qué Databricks, consolidación de marts, metric views frente a Power BI, DirectQuery frente a importación y alternativas descartadas.
- [Costos](docs/costos.md): consumo observado, dos optimizaciones medidas y estimación mensual.
- [Contratos de tareas](docs/contratos_tareas.md): entradas que entrega el integrante 1 y salidas que agrega el integrante 2.
- [Evidencias de la plataforma](docs/evidencias_plataforma.md): despliegue en dev y prod, corridas del Job, `SHOW GRANTS`, máscara y filtro de filas, certificación, linaje y SLA, con las consultas para reproducirlas.
- [Informe analítico](docs/informe_analitico.md): hallazgos, escenarios y recomendaciones.
- [Entrega al integrante 3](docs/entrega_integrante3.md): fuentes certificables, consultas de consistencia de BI, pasos de demo/prueba integral y checklist de cierre.
- [Evidencia integrante 3](docs/evidencia_integrante3.md): plantilla de capturas/enlaces para Power BI, self-service y Genie (sin secretos).
- [Evaluación Genie](evaluacion/evaluacion_genie.csv): 20 preguntas con SQL de referencia, Ronda 1 registrada y Ronda 2 pendiente.
