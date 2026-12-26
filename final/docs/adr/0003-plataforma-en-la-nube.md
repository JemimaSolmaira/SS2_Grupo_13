# ADR-0003: Plataforma analítica en la nube con Databricks

- **Estado:** aceptada
- **Fecha:** 25/12/2026
- **Contexto previo:** ADR-0001 (data warehouse en PostgreSQL, Fase 1) y ADR-0002 (CDC con Debezium hacia un lakehouse, Fase 2)

## Contexto

Al terminar la Fase 2, la analítica estaba repartida en dos lugares:

- Los marts de la Fase 1 en PostgreSQL, en la computadora del grupo.
- La capa gold de la Fase 2 en Databricks.

El tablero de la Fase 2 dependía de que Airflow disparara el Job. El proyecto final pide:

- Una capa gold única y gobernada.
- Métricas definidas una sola vez.
- Operación programada en la nube, definida como código.
- Consumo desde Power BI, Superset o Tableau y Genie sin depender de la computadora del grupo.

Todo sin costo.

## Decisiones

### 1. Toda la analítica se sirve desde Databricks (Unity Catalog)

- En la computadora del grupo solo quedan la base del kit, Kafka y el DAG de Airflow que deposita archivos.
- Silver, gold, la capa semántica, la analítica y los tableros corren en un **Lakeflow Job** con su propio schedule (cada 30 minutos).
- El Job tiene reintentos, tiempo máximo por tarea y correo cuando falla.
- Con `SS2_DISPARAR_JOB=false`, el DAG de la Fase 2 deja de disparar el Job viejo.

### 2. Consolidación de los marts de la Fase 1 (ruta A)

- El DAG `final_exportar_marts` exporta cada tabla de `marts` con `COPY` dentro de una transacción de solo lectura, para que todas salgan del mismo instante.
- Los archivos llegan al volumen `bronze.marts_fase1` junto con un manifiesto de filas, tipos y sumas de control.
- La tarea `marts_fase1` del Job los carga en gold con los tipos traducidos y **falla si el conteo o la suma de `valor_fob_usd` no coinciden** con el data warehouse.
- No es una migración: el data warehouse de la Fase 1 sigue siendo la fuente de esos marts.

### 3. Metric views de Unity Catalog frente al modelo semántico de Power BI

- Los KPI se definen una sola vez en `semantica.mv_*`. Son SQL versionado, gobernado y validado por el Job contra gold.
- Power BI usa medidas DAX para la inteligencia de tiempo, el what-if y los semáforos, pero lee las metric views (o vistas que las materializan) y no redefine la lógica de negocio.

**Descartada: el modelo semántico de Power BI como única definición.** Genie, Superset y AI/BI no lo pueden leer, y habría cuatro definiciones del mismo KPI.

### 4. Power BI: importación con actualización frente a DirectQuery

- **DirectQuery** muestra el dato al instante, pero cada visual consulta el SQL warehouse. Eso lo mantiene encendido y, en la Free Edition, consume cuota; además limita algunas funciones de DAX.
- **Importación** es más rápida e independiente del warehouse entre actualizaciones, pero exige programar la actualización.

**Decisión propuesta** (la confirma quien construye el tablero de Power BI):
- Importación para las tablas de analítica, que cambian una vez por corrida del Job.
- DirectQuery para las metric views del resumen ejecutivo, para que el dato llegue sin pasos manuales.

La medición de la optimización 1 en `docs/costos.md` respalda leer agregados.

### 5. Todo como código

- El bundle (`final/nube/databricks.yml`) define:
  - el Job;
  - los dos tableros de AI/BI;
  - las dos alertas SQL;
  - el volumen de los marts.
- Las metric views y el gobierno de gold son SQL versionado que el Job aplica en cada corrida. Así no se pierden cuando gold se recrea.
- Hay dos destinos:
  - `dev`: workspace propio de un integrante, catálogo `ss2_grupo13_dev`, modo development.
  - `prod`: workspace principal del grupo.

## Alternativas descartadas

| Alternativa | Por qué se descartó |
|---|---|
| **S3 + Glue Data Catalog + Athena + QuickSight** | Pide un método de pago, QuickSight no tiene capa gratuita útil, y habría que mover también el CDC y la capa gold de la Fase 2. Queda como réplica opcional de un KPI (puntos extra). |
| **Mantener PostgreSQL como capa de servicio** | Depende de que la computadora del grupo esté encendida, que es justo lo que el proyecto final quiere eliminar. Además no tiene linaje, etiquetas, metric views ni Genie. |
| **Disparar el Job desde Airflow (como en la Fase 2)** | Si Airflow se apaga, gold deja de actualizarse. El enunciado pide un schedule propio en la nube. |

## Consecuencias

- **Positivas:**
  - Una sola definición por KPI.
  - Linaje de bronze a la metric view.
  - Operación observable (SLA de 45 minutos con alerta).
  - Despliegue reproducible con `databricks bundle deploy`.
- **Negativas:**
  - El SQL warehouse es el componente más caro en un plan pagado (`docs/costos.md`).
  - En la Free Edition, la cuota diaria limita la frecuencia del Job.
  - Las tablas de sistema y algunos permisos dependen de la administradora del metastore.
