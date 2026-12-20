# Evidencias de funcionamiento CDC – Fase 2

**Proyecto:** Seminario de Sistemas 2 – Grupo 13  
**Dominio:** Comercio exterior  
**Fecha de las pruebas:** 20/12/2026  
**Alcance:** Infraestructura e ingesta del integrante 1.

Este documento registra las pruebas realizadas sobre PostgreSQL, Debezium, Kafka, Airflow y Databricks. Las capturas se encuentran en el directorio `evidencias/`.

## 1. Captura de cambios transaccionales con Debezium y Kafka

Se realizaron pruebas sobre la tabla `oltp.pais` utilizando un registro temporal con código ISO ZZZ. Se comprobaron los siguientes eventos en el tópico `ss2.oltp.pais`:

| Operación | Código | Resultado esperado |
|---|---|---|
| Inserción | `c` | Nueva fila en `after`. |
| Actualización | `u` | Valores anteriores en `before` y posteriores en `after`. |
| Eliminación | `d` | Fila eliminada en `before` y `after` nulo. |
| Tombstone | Valor nulo | Mensaje posterior al DELETE con su misma llave. |

El consumidor conserva los eventos DELETE y contabiliza los tombstones, pero no almacena estos últimos como eventos JSONL.

![01. Eventos CDC recibidos en Kafka](evidencias/01-pruebas-cdc.png)

La siguiente consulta permite verificar la disponibilidad del conector:

```powershell
Invoke-RestMethod -Uri "http://localhost:8083/connectors/ss2-comercio-exterior/status" | ConvertTo-Json -Depth 10
```

## 2. Conexión con Databricks

Se comprobó el acceso al workspace de Databricks y al volumen de Unity Catalog utilizado para recibir eventos CDC.

La conexión de Airflow utiliza el identificador `databricks_default`. Las credenciales permanecen en Airflow y no se incluyen en el repositorio.

![02. Validación de conexión y disponibilidad del volumen](evidencias/02-conexion-databricks.png)

## 3. Transferencia de archivos de Airflow a Databricks

Se ejecutó una prueba de integración desde Airflow que generó un archivo JSONL y lo transfirió al volumen:

```text
/Volumes/ss2_grupo13/bronze/cdc_raw/
```

Esta prueba confirmó que el DAG puede autenticar y depositar archivos de forma remota. Los archivos de diagnóstico no deben incorporarse a las tablas CDC.

![03. Archivo de prueba transferido desde Airflow](evidencias/03-validacion-final.png)

## 4. Orquestación con Airflow y ejecución del Job

Se verificó una ejecución exitosa de `fase2_cdc_pipeline` con el consumo de Kafka y el disparo del Job de Databricks.

El consumidor utiliza lotes de hasta 20,000 mensajes, con una ventana de consumo de hasta 60 segundos, y confirma los offsets únicamente después de que los archivos se han subido al volumen.

![04. Ejecución exitosa de las tareas de ingesta y Databricks](evidencias/04-airflow-databricks-exitoso.png)

## 5. Validación de la carga inicial CDC

La carga inicial procesó el snapshot de las nueve tablas de comercio exterior y los cambios transaccionales generados durante las pruebas.

| Indicador | Resultado |
|---|---:|
| Tópicos procesados | 9 |
| Mensajes consumidos | 29,092 |
| Eventos CDC almacenados | 29,091 |
| Tombstones contabilizados | 1 |
| Archivos CDC generados en los dos lotes iniciales | 10 |

La diferencia entre mensajes consumidos y eventos almacenados corresponde al tombstone, que no contiene un evento de cambio completo.

![05. Conteo de eventos CDC almacenados en Databricks](evidencias/05-validacion-eventos-cdc.png)

## 6. Verificación de INSERT, UPDATE y DELETE en Databricks

Se consultaron directamente los archivos JSONL de la tabla país para verificar que los cambios capturados en Kafka también llegaron al volumen de Unity Catalog.

Consulta de validación:

```sql
SELECT
    op,
    before,
    after,
    source.lsn AS lsn,
    _kafka.offset AS kafka_offset,
    _batch_id
FROM read_files(
    '/Volumes/ss2_grupo13/bronze/cdc_raw/ss2.oltp.pais_*.jsonl',
    format => 'json'
)
WHERE op IN ('c', 'u', 'd')
ORDER BY kafka_offset;
```

![06. Inserciones, actualizaciones y eliminaciones conservadas en el volumen](evidencias/06-validacion-operaciones-cdc.png)

Esta evidencia demuestra la trazabilidad del cambio hasta el volumen de entrada. La comprobación del borrado en las tablas Delta Bronze y Silver deberá completarse cuando el integrante 2 implemente dichas capas.

## 7. Validación de la ingesta incremental del Banco Mundial con dlt

La fuente complementaria utiliza los tres indicadores económicos heredados de la fase 1. El pipeline conserva una marca incremental por indicador y consulta una ventana de revisión de dos años.

En la ejecución del 20/12/2026 se registraron los siguientes resultados:

| Indicador | Resultado |
|---|---|
| Periodo consultado | 2024–2026 |
| Último año con información disponible | 2025 |
| Indicadores consultados | 3 |
| Registros almacenados | 6 |
| Duración de la ejecución | 6.36 segundos |
| Estado | Exitoso |

Consulta de comprobación del lote:

```sql
SELECT indicador_nombre, anio, valor, _batch_id, _ingested_at
FROM read_files(
    '/Volumes/ss2_grupo13/bronze/api_raw/banco_mundial_fc0e55645dcc4d897f60.jsonl',
    format => 'json'
)
ORDER BY indicador_nombre, anio;
```

![07. Registros incrementales correspondientes a 2024 y 2025](evidencias/07-ingesta-incremental-dlt.png)

La carga incremental evita consultar nuevamente todo el historial desde 2015 en cada corrida. Las revisiones de los indicadores deberán consolidarse en Silver mediante la llave `indicador, anio`.

## 8. Bitácora operativa y latencia

Se implementó la tabla:

```text
ss2_grupo13.gold.bitacora_ingesta
```

La tabla registra información por ejecución y tópico, incluyendo los conteos de operaciones, duración de ingesta, estado y duración del Job, errores y latencia.

Para visualizar ejecuciones con cambios reales se utiliza:

```sql
SELECT
    fecha_procesamiento,
    topic,
    eventos_total,
    inserts,
    updates,
    deletes,
    estado_job,
    duracion_job_segundos,
    latencia_segundos
FROM ss2_grupo13.gold.bitacora_ingesta
WHERE eventos_total > 0
ORDER BY fecha_procesamiento DESC
LIMIT 20;
```

![08. Bitácora Gold con operaciones reales y latencia registrada](evidencias/08-bitacora-gold.png)

La latencia se calcula desde el timestamp de origen del cambio más antiguo de cada tópico del lote hasta la finalización exitosa del Job CDC. Los snapshots se excluyen del cálculo. Mientras el Job principal sea únicamente de validación, esta métrica no debe interpretarse como una medición confirmada de llegada a las futuras tablas Gold de negocio.

## 9. Ejecución completa del DAG CDC

Se verificó una ejecución programada exitosa el 20/12/2026 a las 16:30 (hora local de Guatemala). Las cinco tareas finalizaron correctamente:

1. `ingesta_kafka`
2. `ejecutar_databricks`
3. `registrar_bitacora`
4. `actualizar_bitacora_gold`
5. `verificar_estado_final`

![09. Ejecución exitosa de las cinco tareas del pipeline CDC](evidencias/09-pipeline-completo.png)

## 10. Recuperación del servicio Kafka

Se comprobó que el pipeline detecta errores cuando Kafka no se encuentra disponible. Después de reiniciar los servicios, el flujo pudo continuar.

En una corrida posterior a la recuperación se reportaron:

| Operación | Cantidad |
|---|---:|
| Inserciones | 53 |
| Actualizaciones | 5 |
| Eliminaciones | 6 |
| **Total** | **64** |

La prueba confirmó que el pipeline puede reanudar la ingesta. Las capturas de la bitácora y del DAG completo (secciones 8 y 9) respaldan el funcionamiento posterior del flujo, aunque no documentan por sí solas el momento exacto de la interrupción.

No se ha demostrado todavía la recuperación sin pérdida ni duplicación en Silver durante una falla a mitad de lote. Esa validación se realizará durante la integración del Lakehouse.

## 11. Estado de las validaciones

| Validación | Estado |
|---|---|
| Captura de INSERT, UPDATE y DELETE | Comprobada |
| Manejo de tombstones | Comprobado |
| Integración Airflow–Databricks y subida de archivos | Comprobada |
| Procesamiento de las nueve tablas de la fuente | Comprobado |
| Ejecución automática del DAG y los Jobs | Comprobada |
| Bitácora operativa en Gold | Comprobada |
| Ingesta incremental con dlt | Comprobada |
| Recuperación del flujo tras reactivar Kafka | Comprobada; falta evidencia directa de la interrupción |
| Aplicación del DELETE en Silver | Pendiente de integración |
| Reprocesamiento idempotente en Silver y recuperación a mitad de lote | Pendiente de integración |
| Propagación hacia los KPI de negocio y tablero | Pendiente de integración |
| Evidencia de INSERT, UPDATE y DELETE en Bronze de tres días distintos | Pendiente de comprobar |

Las validaciones pendientes corresponden al desarrollo e integración de los componentes restantes de la fase 2. Las capturas incluidas representan pruebas realizadas y no resultados simulados.
