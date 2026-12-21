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

La infraestructura, la captura CDC, la ingesta por lotes, la integración con Databricks, la bitácora y la ingesta incremental de la API se encuentran implementadas.

Las transformaciones de negocio en Bronze, Silver y Gold, las reglas de calidad, la reconciliación y el tablero analítico se incorporarán durante las siguientes etapas del proyecto.