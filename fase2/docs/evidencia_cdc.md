# Evidencia de captura de cambios CDC

## Pruebas de funcionamiento

Se realizaron pruebas sobre la tabla `oltp.pais`, utilizando un registro temporal con identificador 21 y código ISO ZZZ.

- INSERT: creación del registro, evento `c`.
- UPDATE: modificación del nombre y acuerdo comercial, evento `u`.
- DELETE: eliminación del registro, evento `d`.
- Tombstone: mensaje con la llave del registro y valor nulo.

Los eventos fueron recibidos correctamente en el tópico `ss2.oltp.pais`, conservando los valores anteriores y posteriores de cada cambio.

![Pruebas CDC](evidencias/01-pruebas-cdc.png)

## Resultado

Se validó correctamente la comunicación entre PostgreSQL, Debezium y Apache Kafka.

Queda pendiente comprobar la propagación del borrado hacia bronze y silver durante la integración con Databricks.