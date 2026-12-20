# ADR-0002: Implementación de CDC y arquitectura Lakehouse

**Estado:** Aceptado

**Fecha:** 20/12/2026

**Proyecto:** Seminario de Sistemas 2 – Grupo 13

**Dominio:** Comercio exterior

## Contexto

Durante la fase 1 se implementó un Data Warehouse alimentado mediante extracción incremental por marca de agua.

Sin embargo, este mecanismo presenta limitaciones para identificar eliminaciones de registros y recuperar todos los cambios intermedios realizados sobre la base transaccional.

Para la fase 2 se requiere incorporar una solución CDC que capture inserciones, actualizaciones y eliminaciones, manteniendo la infraestructura existente.

## Decisión

Se decidió implementar una arquitectura basada en las siguientes tecnologías:

- PostgreSQL con replicación lógica.
- Debezium como conector CDC.
- Apache Kafka como plataforma de eventos.
- Apache Airflow como orquestador.
- Databricks como plataforma Lakehouse.
- Delta Lake para las capas Bronze, Silver y Gold.
- dlt para la ingesta incremental de indicadores del Banco Mundial.

## Alternativas consideradas

| Alternativa | Motivo de descarte |
|---|---|
| Extracción incremental por marca de agua | No permite identificar directamente los registros eliminados ni todos los cambios intermedios. |
| Captura mediante triggers en PostgreSQL | Requiere modificar la lógica de la base transaccional y mantener mecanismos adicionales de auditoría. |
| Conexión directa de Databricks a Kafka | Databricks Free Edition no tiene acceso directo a los servicios locales del proyecto. |
| CDC mediante Debezium y Kafka | Alternativa seleccionada porque aprovecha la replicación lógica de PostgreSQL y desacopla la captura del procesamiento. |

## Configuración de captura CDC

Se utiliza la publicación `ss2_publicacion`, el plugin `pgoutput` y la ranura de replicación `ss2_fase2_slot`.

Las nueve tablas del esquema `oltp` utilizan `REPLICA IDENTITY FULL` para incluir los valores anteriores en los eventos de actualización y eliminación.

El conector realiza un snapshot inicial, seguido de la captura continua de cambios.

## Formato de almacenamiento

Se seleccionó JSON Lines (JSONL) para almacenar los eventos en los volúmenes de Unity Catalog.

Este formato permite conservar:

- Tipo de operación.
- Estado anterior del registro.
- Estado posterior del registro.
- Metadatos de origen.
- Posición LSN.
- Marca de tiempo.
- Tópico, partición y offset.
- Identificador del lote.

Se consideró Parquet como alternativa. Sin embargo, JSONL facilita conservar la estructura original de los mensajes Debezium durante la ingesta inicial.

Posteriormente, los datos se procesarán mediante tablas Delta.

## Configuración de los lotes

El DAG CDC se ejecuta cada cinco minutos y procesa hasta 20,000 mensajes por lote, con una ventana de consumo de 60 segundos.

Se permite una sola ejecución activa del DAG para evitar consumidores simultáneos y reducir conflictos durante el procesamiento.

Se genera un archivo por tópico y lote.

## Integridad e idempotencia

La confirmación automática de offsets está deshabilitada.

Los offsets se confirman únicamente después de que los archivos correspondientes se hayan almacenado correctamente en Unity Catalog.

El identificador del lote se genera mediante SHA-256 a partir de los rangos de offsets consumidos.

Si una subida falla antes de confirmar los offsets, Kafka permite volver a consumir los mensajes pendientes.

La estrategia de entrega es al menos una vez. Por ello, pueden producirse repeticiones durante una recuperación parcial.

Para evitar duplicados lógicos, la capa Lakehouse deberá identificar los eventos mediante tópico, partición y offset. Silver deberá aplicar los cambios de manera idempotente, considerando el orden de los eventos y los borrados.

La ausencia de duplicados en Silver se verificará cuando finalice su implementación.

## Tratamiento de tombstones

Debezium genera un evento DELETE y posteriormente un mensaje tombstone con valor nulo.

El consumidor conserva el evento DELETE, contabiliza el tombstone y descarta este último del archivo JSONL.

Los borrados se aplicarán en Silver a partir de los eventos DELETE.

## Ingesta complementaria con dlt

Los indicadores económicos del Banco Mundial se incorporan mediante un pipeline incremental orquestado por Airflow.

Se utiliza una marca persistente por indicador y una ventana de revisión de dos años para recuperar posibles correcciones históricas.

Los archivos se almacenan inicialmente en un directorio persistente y posteriormente se transfieren a Unity Catalog.

Las revisiones deberán consolidarse por indicador y año en Silver.

## Observabilidad y recuperación

El pipeline dispone de una bitácora que registra los eventos consumidos, tipos de operación, archivos, duración, estado del Job y latencia.

Se configuran reintentos y tiempos máximos de ejecución en Airflow.

La latencia se calcula desde la marca temporal del cambio en PostgreSQL hasta la finalización exitosa del Job CDC. Este valor representará la llegada a Gold cuando el Job incorpore todas las transformaciones del Lakehouse.

La ranura de replicación debe monitorearse para evitar acumulación excesiva de WAL durante interrupciones prolongadas.

## Consecuencias positivas

- Captura de inserciones, actualizaciones y eliminaciones.
- Conservación de los eventos originales.
- Integración con la infraestructura existente.
- Separación entre captura y procesamiento.
- Recuperación de mensajes pendientes.
- Disponibilidad de métricas operativas.
- Base para la construcción de indicadores de negocio actualizados.

## Limitaciones y consecuencias negativas

- Mayor consumo de recursos locales.
- Dependencia de conectividad hacia Databricks.
- Posible acumulación de WAL durante interrupciones.
- Necesidad de gestionar offsets e idempotencia.
- Generación de múltiples archivos JSONL.
- Necesidad de mantener el estado persistente del pipeline dlt.

## Resultado esperado

Contar con una plataforma que permita capturar los cambios de la fuente transaccional, almacenarlos y procesarlos mediante una arquitectura medallion, preservando su trazabilidad y facilitando el análisis operativo del comercio exterior.