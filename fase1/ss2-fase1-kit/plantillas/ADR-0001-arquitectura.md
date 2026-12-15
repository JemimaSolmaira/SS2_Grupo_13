# ADR-0001: Arquitectura de la plataforma de datos (Fase 1)

- **Estado:** Propuesto | Aceptado | Reemplazado por ADR-000X
- **Fecha:** AAAA-MM-DD
- **Grupo:** SS2_P_G#
- **Autores:** nombre (carné), nombre (carné), nombre (carné)

## Contexto

¿Qué problema de negocio resuelve la plataforma? ¿Qué fuente hay, con qué volumen y frecuencia de cambio? ¿Qué restricciones tienen (herramientas gratuitas o costos, cuotas de la plataforma, equipo de 16 GB, tiempo de la fase)? ¿Qué preguntas de negocio debe responder el data warehouse?

## Decisión

Describa la arquitectura elegida y por qué:

- Flujo de datos (incluya el diagrama de `docs/arquitectura.png`).
- Estrategia de extracción: completa o incremental, marca de agua, frecuencia.
- Ruta de transformación elegida (A: Airflow y PostgreSQL; B: Databricks Free Edition; C: AWS Glue) y por qué.
- Capas del data warehouse (`raw`, staging, marts) y qué hace Airflow frente a la plataforma de transformación.
- Validación de datos: qué se valida en la ingesta, qué se prueba en la transformación y qué pasa con una fila que no pasa.
- Manejo de dimensiones lentamente cambiantes (SCD tipo 2).

## Alternativas consideradas

Mínimo dos, cada una con su razón de descarte. Por ejemplo: carga completa frente a incremental; ETL frente a ELT; PostgreSQL frente a Databricks frente a Glue; un solo DAG frente a varios.

| Alternativa | Ventajas | Desventajas | Por qué se descartó |
|---|---|---|---|
| | | | |

## Consecuencias

- Lo que se gana.
- Lo que se pierde o queda pendiente. En particular: ¿qué pasa con las filas que se **borran** en la fuente?
- Riesgos y cómo se mitigan.
