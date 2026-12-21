# Proyecto SS2 – Grupo 13 – Fase 2

## Descripción

Implementación de una arquitectura de captura de cambios (CDC) para el dominio de comercio exterior, utilizando PostgreSQL, Debezium, Apache Kafka, Apache Airflow y Databricks.

La solución reutiliza la infraestructura de la fase 1 e incorpora la captura de eventos transaccionales, el procesamiento por lotes y su almacenamiento en Unity Catalog.

## Tecnologías

- PostgreSQL 16.
- Apache Kafka 3.9.1.
- Debezium 3.0.
- Apache Airflow 3.1.3.
- Databricks Free Edition.
- Delta Lake.
- Python.
- dlt 1.33.0.
- Docker Compose.

## Arquitectura de ingesta

PostgreSQL → Debezium → Kafka → Airflow → Databricks.

La fuente complementaria del Banco Mundial se incorpora mediante un pipeline incremental con dlt, orquestado por Airflow.

## Levantar la base transaccional

Si el contenedor de la fase 1 ya existe, iniciarlo sin eliminar sus datos:

    docker start ss2_fuente

En una instalación nueva, configurar el archivo `.env` del kit de origen y levantar su Docker Compose.

Verificar que la publicación `ss2_publicacion` contenga las nueve tablas del esquema `oltp` y que estas tengan configurado `REPLICA IDENTITY FULL`.

## Levantar Kafka y Kafka Connect

Desde el directorio `fase2`:

    docker compose up -d

Verificar los contenedores:

    docker compose ps

Los servicios utilizan la red compartida `ss2_red`.

## Registrar el conector Debezium

Configurar la contraseña de PostgreSQL mediante la variable `FUENTE_PASSWORD` en el archivo `.env` local.

Desde Git Bash:

    bash cdc/registrar_conector.sh

Verificar el estado del conector:

    curl http://localhost:8083/connectors/ss2-comercio-exterior/status

El conector y sus tareas deben encontrarse en estado RUNNING.

## Construir la imagen personalizada de Airflow

Desde el directorio `fase2`:

    docker build -t ss2-airflow-fase2:1.0 ./airflow

La imagen incorpora las dependencias de Kafka, Databricks y dlt.

## Levantar Airflow

Reutilizar la infraestructura de la fase 1 mediante la configuración complementaria de Docker Compose:

    docker compose -p ss2-comercio --env-file ../fase1/.env -f ../fase1/docker-compose.yml -f ./docker-compose.airflow.json up -d

En instalaciones existentes, utilizar el nombre del proyecto Compose correspondiente para conservar sus volúmenes y conexiones.

Acceder a Airflow mediante:

http://localhost:8080

## Configuración de Databricks

Crear o reutilizar el catálogo `ss2_grupo13` con los esquemas:

- bronze
- silver
- gold

Crear los siguientes volúmenes en el esquema Bronze:

- cdc_raw: eventos provenientes de Kafka.
- api_raw: indicadores del Banco Mundial.
- bitacora_raw: registros de las ejecuciones.

En Airflow, configurar una conexión de tipo Databricks con el identificador `databricks_default`, la URL del workspace y un token válido.

Las credenciales no deben almacenarse en el repositorio.

## Configuración de los Jobs

Los Jobs actualmente utilizados son:

| Job | ID |
|---|---|
| ss2_fase2_procesamiento_cdc | 747651829197122 |
| ss2_fase2_bitacora_gold | 979614504732599 |

Los IDs corresponden al workspace actual. Si se utiliza otro workspace, deben actualizarse en el DAG `fase2_cdc_pipeline.py`.

Los notebooks exportados se encuentran en el directorio `lakehouse/`.

## DAG de procesamiento CDC

DAG: `fase2_cdc_pipeline`

Frecuencia: cada cinco minutos.

Tareas:

1. ingesta_kafka.
2. ejecutar_databricks.
3. registrar_bitacora.
4. actualizar_bitacora_gold.
5. verificar_estado_final.

El consumidor procesa hasta 20,000 mensajes por lote durante un máximo de 60 segundos de consumo. Los offsets se confirman después de almacenar correctamente los archivos en Databricks.

Los tombstones se contabilizan y se descartan como mensajes de valor nulo. Los eventos DELETE se conservan para aplicar los borrados en Silver.

## Ingesta incremental del Banco Mundial

DAG: `fase2_api_pipeline`

Frecuencia: diaria.

Indicadores:

- Crecimiento porcentual del PIB.
- Inflación.
- Exportaciones como porcentaje del PIB.

La ingesta utiliza un pipeline dlt con estado persistente y una ventana de revisión de dos años.

Los archivos se almacenan en el volumen `api_raw`. El estado incremental se conserva localmente en `airflow/data/dlt_state/` y no debe eliminarse entre ejecuciones.

La consolidación de las revisiones de los indicadores se realizará en Silver por indicador y año.

## Bitácora de ejecuciones

La bitácora registra:

- Identificador del lote.
- Tópico de Kafka.
- Inserciones, actualizaciones y eliminaciones.
- Eventos de snapshot.
- Tombstones.
- Archivo procesado.
- Estado del Job.
- Duración de la ingesta y del Job.
- Latencia máxima observada por tópico.
- Mensajes de error.

La tabla operativa de consulta es `ss2_grupo13.gold.bitacora_ingesta`.


## Lakehouse: bronze, silver y gold
 
Los notebooks viven en `fase2/lakehouse/` y se ejecutan en orden desde el Job `ss2_fase2_procesamiento_cdc` (ID `747651829197122`, el mismo que dispara el DAG `fase2_cdc_pipeline`).
 
| Orden | Notebook | Qué hace |
|---|---|---|
| 00 | `00_config.py` | Catálogo `ss2_grupo13`, esquemas, rutas de volúmenes, las 9 tablas con su llave y el esquema tipado de cada una. Sin secretos. |
| 01 | `01_bronze.py` | Bronze append-only en `bronze.cdc_eventos`. Identidad física `topic + partition + offset`, insert-only con `MERGE ... WHEN NOT MATCHED`, y registro de archivos en `bronze.cdc_archivos_procesados`. |
| 02 | `02_silver_actual.py` | Reglas de calidad y cuarentena, y una tabla silver por tabla oltp. Deduplica por llave con `ROW_NUMBER` (LSN y offset de desempate) y aplica `MERGE` con baja lógica (`is_deleted`). |
| 03 | `03_silver_historia_calidad.py` | Historia SCD2 de empresa, vista `silver.declaracion_empresa`, `silver.metas` y la variante dlt (`bronze.banco_mundial` → `silver.banco_mundial`). |
| 04 | `04_gold.py` | Siete tablas gold y la vista base `gold.v_lineas`. Se reconstruyen desde silver válida en cada corrida. |
| 05 | `05_control_job.py` | Verificaciones que hacen fallar el Job si algo no cuadra, y devuelve estado, último lote y latencia. |
 
### Job de Databricks
 
Cinco tasks encadenados sobre cómputo serverless: `bronze` → `silver_actual` → `silver_historia_calidad` → `gold` → `control`. Cada uno ejecuta su notebook desde el Git folder del repositorio. El Job debe correr con un usuario *Run as* que sea dueño de las tablas del catálogo (o que tenga permisos sobre los esquemas `bronze`, `silver` y `gold`).
 
La configuración exportada, sin token, está en `lakehouse/job_procesamiento_cdc.json`. El DAG espera el estado `SUCCEEDED` antes de continuar.
 
### Pasos de preparación
 
1. Subir `fase1/datos/metas.csv` al volumen `/Volumes/ss2_grupo13/bronze/api_raw/` con el nombre `metas.csv`. Es una carga única de un archivo estático.
2. Ejecutar el DAG `fase2_api_pipeline` al menos una vez, para que existan los JSONL de dlt en `api_raw`.
3. Ejecutar el DAG `fase2_cdc_pipeline`. Desde la segunda corrida el flujo es incremental.
 
### Reglas y decisiones
 
- **Calidad:** llave positiva y no nula (`fecha` no nula en `tipo_cambio`); `valor_fob_usd` mayor a 0; `peso_neto_kg` no negativo; `numero_linea` positivo; `tipo_operacion` Exportación o Importación; `fecha_aceptacion` no futura; `tasa_referencia` entre 5 y 10. Un `d` se valida solo por su llave, no por tener `after` nulo.
- **Cuarentena:** los eventos inválidos se guardan en `silver.cuarentena_eventos` con motivo, datos originales y lote, y no se descartan en silencio. `silver.metricas_calidad` registra total, válidos y rechazados por lote y tabla.
- **Actualización inválida:** no se aplica a silver ni se conserva silenciosamente como dato vigente. Su llave queda en `silver.llaves_en_cuarentena` y gold la excluye hasta que llegue un evento válido que la corrija.
- **Borrados:** el evento `d` marca `is_deleted = true` en silver y permanece en bronze. El `MERGE` solo actúa si el evento es más nuevo que el último procesado, por lo que un evento antiguo no revive una fila borrada.
- **Tombstones:** el consumidor de Airflow los cuenta pero no los escribe en los JSONL, por lo que no existen en bronze. No afectan el estado actual.
- **Historia de empresa (SCD2):** se reconstruye con todos los eventos válidos de empresa, con timestamp de origen (no se trunca a fecha). Una actualización de `tamano` cierra la versión y abre otra; un borrado la cierra con `marca_baja`. El snapshot solo conoce el valor vigente en ese momento, así que la primera versión de cada empresa empieza el `2024-01-01` y se marca `es_baseline = true`. No se presenta como CDC.
- **Asociación temporal:** `fecha_aceptacion` es una fecha sin hora. Se toma el cierre del día en Guatemala (23:59:59, UTC−6), salvo en las declaraciones generadas el mismo día, donde se usa `creado_en`. `silver.declaracion_empresa.origen_tamano` indica si el tamaño viene de `cdc`, de `baseline_aproximado` o es `desconocido`.
- **Tipo de cambio:** se usa la última tasa con fecha menor o igual a la de aceptación. Si no existe, el GTQ queda nulo (no se convierte a cero) y la línea se cuenta en `lineas_sin_tasa`.
- **Metas:** `datos/metas.csv` (104 combinaciones de mes y capítulo, de diciembre de 2026 a diciembre de 2027) se carga a `silver.metas`. Los capítulos sin meta se conservan identificados con `sin_meta = true`.
 
### Contrato de las tablas gold
 
Filtros comunes: solo líneas y declaraciones activas (no borradas), con `valor_fob_usd > 0` y fuera de `silver.llaves_en_cuarentena`. Los montos en USD y GTQ tienen dos decimales. Confirmar los tipos exactos con `DESCRIBE TABLE`.
 
**`gold.comercio_diario`** (grano: día de aceptación)
 
| Columna | Tipo | Descripción |
|---|---|---|
| fecha | DATE | Fecha de aceptación de la declaración |
| exportaciones_usd, importaciones_usd | DECIMAL | Suma de FOB en USD por tipo de operación |
| balanza_usd | DECIMAL | exportaciones_usd − importaciones_usd |
| exportaciones_gtq, importaciones_gtq | DECIMAL | FOB por línea × tasa vigente, redondeado a 2 decimales, y luego sumado |
| balanza_gtq | DECIMAL | exportaciones_gtq − importaciones_gtq |
| lineas_sin_tasa | BIGINT | Líneas sin tasa de cambio (su GTQ no se incluye) |
 
```sql
SELECT fecha, exportaciones_usd, balanza_usd FROM ss2_grupo13.gold.comercio_diario ORDER BY fecha DESC LIMIT 10;
```
 
**`gold.comercio_mensual`** (grano: mes). Mismas columnas que la diaria, con `mes DATE` (primer día del mes) en lugar de `fecha`.
 
```sql
SELECT mes, exportaciones_usd, importaciones_usd, balanza_usd FROM ss2_grupo13.gold.comercio_mensual ORDER BY mes;
```
 
**`gold.avance_meta_sac`** (grano: mes × capítulo SAC)
 
| Columna | Tipo | Descripción |
|---|---|---|
| mes | DATE | Primer día del mes |
| capitulo | STRING | Capítulo SAC (formato `initcap`, por ejemplo `09 Café, Té Y Especias`) |
| real_fob_usd | DECIMAL | Exportaciones FOB del mes; 0 si no hubo ventas |
| meta_fob_usd | DECIMAL | Meta del mes; nula si no hay meta |
| cumplimiento_pct | DECIMAL | 100 × real / meta; nulo si no hay meta |
| sin_meta | BOOLEAN | Verdadero cuando ese mes y capítulo no tienen meta |
 
El real se agrega antes de unir con la meta. Los porcentajes no se suman: para agregar por periodo, recalcular `100 × SUM(real) / SUM(meta)`.
 
```sql
SELECT mes, capitulo, real_fob_usd, meta_fob_usd, cumplimiento_pct
FROM ss2_grupo13.gold.avance_meta_sac WHERE NOT sin_meta ORDER BY mes, capitulo;
```
 
**`gold.cambios_dua`** (grano: día del evento, hora de Guatemala)
 
| Columna | Tipo | Descripción |
|---|---|---|
| fecha_evento | DATE | Día en que ocurrió el cambio en la fuente |
| dua_anuladas | BIGINT | Declaraciones distintas con evento `d` (sin contar las líneas en cascada) |
| fob_rectificado_neto_usd | DECIMAL | Suma de (FOB después − FOB antes) en updates de línea |
| fob_rectificado_abs_usd | DECIMAL | Suma de la magnitud absoluta de esas diferencias |
| rectificaciones | BIGINT | Número de updates de FOB válidos |
 
Política: solo cuentan los eventos válidos con FOB antes y después mayores a 0 y distintos. Cada evento se cuenta una vez.
 
**`gold.exportaciones_tamano`** (grano: mes × tamaño de empresa vigente en la fecha de la declaración)
 
| Columna | Tipo | Descripción |
|---|---|---|
| mes | DATE | Primer día del mes |
| tamano_empresa | STRING | Tamaño vigente según la historia SCD2, o `Desconocido` |
| origen_tamano | STRING | `cdc`, `baseline_aproximado` o `desconocido` |
| exportaciones_usd | DECIMAL | FOB de exportaciones activas |
| declaraciones | BIGINT | Declaraciones distintas |
| lineas | BIGINT | Líneas |
 
No usa el tamaño actual de la empresa, sino el que tenía al momento de la declaración.
 
**`gold.comercio_contexto_anual`** (grano: año)
 
| Columna | Tipo | Descripción |
|---|---|---|
| anio | INT | Año |
| exportaciones_fob_usd, importaciones_fob_usd | DECIMAL | Comercio sintético en USD |
| bm_exportaciones_pct_pib | DOUBLE | Indicador del Banco Mundial `NE.EXP.GNFS.ZS`, en porcentaje del PIB |
| bm_pib_crecimiento_pct | DOUBLE | `NY.GDP.MKTP.KD.ZG`, en porcentaje |
| bm_inflacion_pct | DOUBLE | `FP.CPI.TOTL.ZG`, en porcentaje |
 
El FOB sintético (USD) y el indicador externo (porcentaje del PIB) no son equivalentes y no deben compararse como tales. Los años sin dato del Banco Mundial (2026 y 2027) quedan en nulo.
 
**`gold.frescura`** (grano: lote)
 
| Columna | Tipo | Descripción |
|---|---|---|
| lote | STRING | Identificador del lote de Kafka |
| eventos_cdc | BIGINT | Eventos de CDC real del lote (sin snapshot) |
| max_ts_origen | TIMESTAMP | Máximo `source.ts_ms` del lote |
| ts_ultimo_evento | TIMESTAMP | Timestamp del evento con mayor LSN |
| llegada_gold | TIMESTAMP | Momento en que gold procesó el lote por primera vez |
| latencia_seg | DOUBLE | `llegada_gold − max_ts_origen`, en segundos |
 
La latencia incluye la espera del DAG. No se usa la edad del histórico del snapshot.
 
```sql
SELECT lote, eventos_cdc, latencia_seg FROM ss2_grupo13.gold.frescura ORDER BY llegada_gold DESC LIMIT 5;
```
 
**`gold.v_lineas`** (vista base). Una fila por línea activa y válida, con tipo de operación normalizado, capítulo, tasa de cambio y FOB en GTQ. Es la fuente de todas las tablas gold de comercio.

## Evidencias

Las capturas y pruebas realizadas se encuentran en `docs/evidencias/`.

La evidencia de CDC se documenta en `docs/evidencia_cdc.md`.

## Analítica

| Entregable | Ubicación |
|---|---|
| Diccionario de KPI | `docs/kpis.md` |
| Consultas con funciones de ventana sobre gold | `analisis/01` a `06` |
| Reconciliación fuente, DW de la Fase 1 y gold | `docs/reconciliacion.md` |
| Tablero AI/BI, publicación, actualización automática y hallazgos | `tablero/` |

Las consultas de `analisis/` se ejecutan en el SQL Editor de Databricks, con el SQL warehouse del workspace. Usan nombres completos (`ss2_grupo13.gold.<tabla>`), así que no dependen del catálogo seleccionado.

## Estado de integración

La infraestructura, la captura CDC, la ingesta por lotes, la integración con Databricks, la bitácora y la ingesta incremental de la API están implementadas. El lakehouse (bronze, silver con historia SCD2, calidad y cuarentena, gold y la variante dlt) se ejecuta de forma automática desde el Job que dispara Airflow. El tablero analítico y la reconciliación se incorporan en la siguiente etapa.