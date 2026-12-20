# Evidencias de funcionamiento CDC – Fase 2

## Captura de cambios transaccionales

Se realizaron pruebas sobre la tabla `oltp.pais`, utilizando un registro temporal con código ISO ZZZ.

Se verificaron las siguientes operaciones:

- INSERT: evento `c`.
- UPDATE: evento `u`.
- DELETE: evento `d`.
- Tombstone: mensaje con llave y valor nulo.

Los eventos fueron recibidos correctamente en el tópico `ss2.oltp.pais`.

![Pruebas CDC](evidencias/01-pruebas-cdc.png)

## Integración con Databricks

Se comprobó la autenticación y la transferencia de archivos al volumen de Unity Catalog desde Airflow.

![Conexion Databricks](evidencias/02-conexion-databricks.png)

![Validacion de transferencia](evidencias/03-validacion-final.png)

## Captura de eventos históricos

Se procesó el snapshot inicial de las nueve tablas del esquema OLTP, junto con los eventos de prueba.

| Indicador | Resultado |
|---|---:|
| Tópicos procesados | 9 |
| Mensajes consumidos | 29,092 |
| Eventos almacenados | 29,091 |
| Tombstones | 1 |
| Archivos generados | 10 |

![Eventos CDC almacenados](evidencias/2.png)

## Verificación de inserciones, actualizaciones y eliminaciones

Se consultaron directamente los archivos almacenados en Databricks para verificar los cambios capturados sobre la tabla país.

![Validacion de operaciones CDC](evidencias/1.png)

##  Orquestación con Airflow

Se verificó la ejecución exitosa del DAG CDC, incluyendo el consumo de mensajes de Kafka y la ejecución del Job de Databricks.

![Ejecucion exitosa](evidencias/04-airflow-databricks-exitoso.png)

## Recuperación del servicio Kafka

Se comprobó que el pipeline detecta errores cuando Kafka no se encuentra disponible.

Después de reiniciar Kafka, el procesamiento pudo continuar y se registraron nuevos eventos.

| Operación | Cantidad |
|---|---:|
| Inserciones | 53 |
| Actualizaciones | 5 |
