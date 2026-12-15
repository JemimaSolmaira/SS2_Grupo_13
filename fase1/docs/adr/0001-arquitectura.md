# ADR-0001: Arquitectura de la plataforma de datos (Fase 1)

- **Estado:** Aceptado
- **Fecha:** 2026-12-15
- **Grupo:** SS2_P_G13
- **Dominio:** `comercio_exterior` (declaraciones aduaneras) · **Variante técnica:** 2 (ingesta desde API con dlt) · **Ruta:** A (Airflow y PostgreSQL)
- **Autores:** Jemima Solmaira Chavajay (201801521), Jose Andres de Paz Benito (202202525), Kevin José de la Cruz Girón (202010844)

## Contexto

La gerencia necesita responder preguntas de comercio exterior sin pedir reportes manuales a TI:

- Exportaciones e importaciones FOB por mes, país y región.
- Balanza comercial mensual (exportaciones menos importaciones).
- Capítulos SAC con mayor valor y peso exportado.
- Valor por aduana y medio de transporte.
- Exportaciones por tamaño de empresa vigente en la fecha de la declaración.
- Valores en quetzales con el tipo de cambio de la fecha de la declaración.
- **Meta:** exportaciones FOB mensuales por capítulo SAC (dic-2026 a dic-2027).

**Fuente.** PostgreSQL 16 del kit (`ss2_fuente`, esquema `oltp`), con datos sintéticos de ene-2024 a nov-2026:

| Tabla | Filas iniciales | Cambia con el simulador |
|---|---|---|
| `declaracion` (DUA) | 8 500 | inserciones, estado `Rectificada`, **borrados** (DUA anulada) |
| `declaracion_linea` | 19 023 | inserciones, rectificación de FOB, borrado en cascada |
| `empresa` | 160 | `tamano` (atributo SCD2) |
| `pais` | 20 | `acuerdo_comercial` (atributo SCD2) |
| `tipo_cambio` | 1 065 | una fila por día |
| `aduana`, `producto_sac`, `departamento`, `municipio` | 8, 22, 22, 52 | catálogo |

El simulador produce cerca de 65 % inserciones, 23 % actualizaciones de hechos, 7 % cambios en entidades descriptivas y 5 % borrados físicos.

**Problemas de calidad detectados en la fuente:**
- Líneas con FOB nulo o ≤ 0.
- `peso_neto_kg = 0` usado como "sin dato".
- `medio_transporte` y `unidad` con mayúsculas, acentos y sinónimos inconsistentes.
- `tipo_cambio` con ~50 % de filas en las que `actualizado_en < creado_en`.

**Restricciones:**
- Herramientas gratuitas y equipos de 16 GB de RAM.
- Una semana para la fase.
- La fuente solo guarda el valor actual de cada atributo, así que la historia SCD2 empieza con nuestra primera carga.
- La variante 2 exige una fuente pública complementaria por API, leída con dlt desde Airflow y cruzada con el dominio.

## Decisión

### Flujo de datos

![Arquitectura](../arquitectura.png)

```
oltp (kit, ss2_fuente)
  └─[Airflow: extraccion_incremental]→ raw (particionado por lote) ─┐
                                    └→ control.cuarentena          │
API Banco Mundial ─[Airflow: dlt]→ raw_api.indicadores_gt           │
datos/metas.csv ─[Airflow: cargar_metas]→ raw.metas                 │
                                                                    ▼
                    [Airflow: ejecutar_transformacion] staging (vistas) → marts (estrella)
                                                                    ▼
                    [Airflow: ejecutar_calidad] pruebas → falla el DAG si hay violaciones
                                                                    ▼
                                              analisis/*.sql (consultas de negocio)
```

**Contenedores del proyecto** (`fase1/docker-compose.yml`):
- `airflow-db`: metadatos de Airflow.
- `dw-db`: PostgreSQL del grupo con los esquemas `control`, `raw`, `raw_api`, `staging` y `marts`.
- Airflow 3 con LocalExecutor: `airflow-init`, `airflow-api-server`, `airflow-scheduler` y `airflow-dag-processor`.

Los servicios de Airflow se conectan a la red externa `ss2_red` del kit, donde ven la fuente como `fuente:5432`. Las tres bases son distintas: origen, metadatos de Airflow y DW con las tablas de control.

### Estrategia de extracción: incremental por marca de agua

**Marca de agua.** Se usa `actualizado_en` de cada tabla, que la fuente mantiene con un trigger. La llave es `id`, excepto en `tipo_cambio`, donde es `fecha`.

**Corte del lote:**
1. Al inicio, la tarea toma `pg_advisory_lock` en el DW, para que no corran dos cargas a la vez.
2. Bloquea brevemente las tablas de origen en modo `SHARE` (`lock_timeout` de 30 s). Así, una escritura que aún no confirmó no queda debajo del corte.
3. Fija la **marca superior** con `clock_timestamp()`.
4. Guarda la marca inferior y la superior en `control.bitacora_cargas` antes de cargar.
5. Extrae `actualizado_en > marca_inferior` (exclusiva) `AND actualizado_en <= marca_superior` (inclusiva). En la primera corrida la marca inferior es `-infinity`, así que carga todo el histórico.

**Lote.** El identificador del lote es el `run_id` de Airflow. Si se reintenta, reutiliza los límites guardados en la bitácora.

**Idempotencia:**
- `raw.<tabla>` está particionada `LIST (_lote_id)` y tiene PK `(_lote_id, llave)`.
- Los inserts usan `ON CONFLICT DO NOTHING`, así que reejecutar el mismo lote no duplica.
- Si el lote ya está `EXITOSO` en todas las tablas, se omite.

**Avance de la marca.** `control.marca_agua` solo avanza dentro de la misma transacción que confirma la carga y la cuarentena de esa tabla. Si algo falla, se hace *rollback* y la marca no se mueve.

**Programación del DAG (`fase1_pipeline_comercio_exterior`):**
- `schedule="*/15 * * * *"`.
- `max_active_runs=1`.
- `retries=2`, `retry_delay=1 min` y `execution_timeout=20 min` en todas las tareas.

**`catchup=False`.** La extracción no depende del intervalo lógico de la corrida. Cada corrida trae todo lo que cambió desde la última marca guardada. Si se ejecutaran las corridas atrasadas (*backfill*), la primera traería todos los cambios y las demás no harían nada, solo gastarían recursos. Para reconstruir el DW basta con reiniciar las marcas, no hace falta un backfill por intervalos.

### Ruta de transformación: A (Airflow y PostgreSQL)

**Elegimos la ruta A** porque:
- La fuente corre en el equipo del grupo. Con PostgreSQL todo queda en la misma red de Docker, sin subir Parquet a la nube.
- No tiene costos ni cuotas diarias que puedan apagar el cómputo el día de la calificación.
- Es SQL estándar, que se migra con pocos cambios a Snowflake en el proyecto final.
- Todo el equipo puede ejecutarla y depurarla localmente.

Airflow orquesta el flujo y PostgreSQL transforma (**ELT**): los datos se cargan crudos en `raw` y se transforman dentro del DW con SQL versionado (`transformacion/01..06`). Las tareas `ejecutar_transformacion` y `ejecutar_calidad` ejecutan esos scripts en orden y **solo corren si `verificar_ingesta` termina bien**. Esa tarea comprueba que las 9 tablas estén `EXITOSO` y que `extraídas = cargadas + rechazadas`.

### Capas del data warehouse

| Capa | Esquema | Qué contiene |
|---|---|---|
| Control | `control` | `marca_agua`, `bitacora_cargas`, `cuarentena` |
| Raw | `raw`, `raw_api` | Copia fiel de la fuente por lote, con `_lote_id` y `_fecha_extraccion`; `raw.metas` (CSV); indicadores del Banco Mundial (dlt) |
| Staging | `staging` | Una vista por tabla de origen: renombra, tipa, limpia y deja la última versión por llave (`ROW_NUMBER` por `actualizado_en`) |
| Marts | `marts` | Estrella: 8 dimensiones y 3 hechos (`fact_operacion_comercio`, `fact_meta_exportacion`, `fact_tipo_cambio`), con DDL declarado |

### Validación y calidad

**En la ingesta,** antes de cargar a raw, cada fila que no pasa una regla va a `control.cuarentena` con su motivo y una huella; nunca se descarta en silencio. Las reglas son:
1. Llave nula o no positiva.
2. Fechas de auditoría incoherentes (`actualizado_en < creado_en`). Se excluye `tipo_cambio`, porque en esa tabla el problema es sistemático y la tasa es válida.
3. En `declaracion_linea`: FOB nulo o ≤ 0, peso negativo o número de línea inválido.
4. En `declaracion`: fecha de aceptación nula o futura, o tipo de operación inválido.
5. En `tipo_cambio`: tasa fuera de [5, 10] GTQ/USD.

**En staging** se aplican estas limpiezas:
- `TRIM` y `INITCAP`.
- `medio_transporte` mapeado a `Marítimo`, `Terrestre`, `Aéreo` o `Desconocido`.
- `unidad` normalizada a `KG`.
- `peso_neto_kg = 0` convertido a `NULL`.

**En la transformación,** `calidad/01..05` se ejecuta en cada corrida y la tarea falla si alguna prueba reporta violaciones. Las pruebas cubren:
- Llaves no nulas y únicas en todas las dimensiones.
- Integridad referencial de cada FK.
- Valores aceptados en `tipo_operacion`, `estado`, `regimen`, `tamano`, `medio_transporte` y `tipo` de aduana.
- Conciliación de FOB y de conteo entre staging y el hecho.
- Que no haya vigencias SCD2 traslapadas.

### Dimensiones lentamente cambiantes (SCD tipo 2)

Hay dos dimensiones SCD2, cada una implementada con **dos `MERGE`** (`transformacion/04_scd2.sql`): el primero cierra la versión vigente y el segundo inserta la nueva.
- `dim_empresa`: atributo `tamano`.
- `dim_pais`: atributo `acuerdo_comercial`.

Vigencias:
- Columnas `vigente_desde` (inclusiva), `vigente_hasta` (exclusiva; `9999-12-31` si está vigente) y `es_actual`.
- La primera versión de cada llave rige desde `2024-01-01`. Como la fuente no guarda historia, los hechos anteriores a la primera carga se ligan a la versión observada en esa carga. No se inventan cambios.
- Un cambio abre una versión nueva desde `actualizado_en::date`.

El hecho `fact_operacion_comercio` busca la versión **vigente en la fecha de aceptación de la DUA**, con `fecha >= vigente_desde AND fecha < vigente_hasta`.

### Variante 2: ingesta desde API con dlt

La tarea `cargar_api_banco_mundial` ejecuta un pipeline dlt (`dags/dlt_banco_mundial.py`):
- Lee de la API REST del Banco Mundial tres indicadores de Guatemala (`NY.GDP.MKTP.KD.ZG`, `FP.CPI.TOTL.ZG`, `NE.EXP.GNFS.ZS`).
- Los guarda en `raw_api.indicadores_gt`.
- Usa `write_disposition="merge"` con llave `(indicador, anio)`, así que reejecutar no duplica.
- La carga queda registrada en `control.bitacora_cargas`.

La consulta `analisis/07_cruce_banco_mundial_dlt.sql` la cruza con las exportaciones e importaciones anuales.

### Metas

`datos/metas.csv` tiene la granularidad mes × capítulo SAC: 8 capítulos exportadores × 13 meses, de dic-2026 a dic-2027. Los supuestos están en el README. La tarea `cargar_metas` lo carga en `raw.metas` en cada corrida, y `06_metas.sql` lo pasa a `fact_meta_exportacion` con `MERGE`.

## Alternativas consideradas

| Alternativa | Ventajas | Desventajas | Por qué se descartó |
|---|---|---|---|
| **Ruta B: Databricks Free Edition** (Parquet a un volumen de Unity Catalog y Jobs de PySpark) | Delta Lake, escalabilidad y la misma plataforma que la Fase 2 | Databricks no puede conectarse a la fuente local, así que hay que subir archivos; tiene cuotas diarias que apagan el cómputo; un token más que administrar | Riesgo de quedarse sin cómputo el día de la calificación y más piezas móviles para el volumen de datos de esta fase (~30 mil filas). Se adopta en la Fase 2, donde es obligatorio |
| **Ruta C: AWS Glue** (S3, Glue e Iceberg) | Servicios gestionados e Iceberg nativo | Exige un método de pago; los costos dependen de los workers y del tiempo; hay que configurar IAM y Budgets | Riesgo de costo y de configuración para un equipo de 3 en una semana, sin beneficio funcional para este volumen |
| **Carga completa** en cada corrida | Detecta borrados de forma natural y es más simple | Relee toda la fuente cada 15 min; no cumple el requisito de extracción incremental; la historia SCD2 depende igual de corridas frecuentes | El enunciado exige extracción incremental por marca de agua y sería ineficiente con el simulador activo |
| **ETL** (transformar en Python antes de cargar) | Menos datos crudos almacenados | La lógica queda dentro del código de Airflow, es difícil de probar con SQL y se pierde la copia fiel en raw para reprocesar | Preferimos **ELT**: raw auditable y transformaciones SQL versionadas, ejecutables y probadas dentro del DW |
| **Varios DAGs** (extracción y transformación separadas, enlazadas por un Asset) | Desacoplamiento y reintentos independientes | Más configuración y más difícil de seguir en la defensa | Un solo DAG con dependencias explícitas cumple la regla de "transformar solo si la extracción terminó bien" con menos complejidad |
| **Detectar borrados** comparando llaves (snapshot completo de llaves de la fuente contra el DW) | Refleja las DUAs anuladas en la Fase 1 | Lee todas las llaves de la fuente en cada corrida y no es requisito de nuestra variante (es la variante 1) | Se pospone a la Fase 2, donde CDC (Debezium) captura los `DELETE` de forma nativa |

## Consecuencias

**Lo que se gana:**
- **Carga incremental, idempotente y trazable.** Cada lote deja conteos de extraídas, cargadas y rechazadas en la bitácora; una segunda corrida sin cambios trae 0 filas, y reintentar un lote no duplica.
- **Ninguna fila se pierde en silencio.** Las rechazadas quedan en `control.cuarentena` con su motivo; en la primera carga fueron 61 líneas con FOB nulo o ≤ 0.
- **Las pruebas detienen el flujo.** Un error de datos o de modelo no llega silencioso a las consultas de negocio.
- **Historia SCD2 desde la primera carga,** con los hechos ligados a la versión vigente en la fecha del evento.

**Lo que se pierde o queda pendiente:**
- **Borrados (DUAs anuladas).** La extracción por marca de agua **no ve los `DELETE`**: una fila borrada no tiene un `actualizado_en` nuevo, simplemente deja de existir. En la Fase 1:
  - Las DUAs anuladas y sus líneas **permanecen** en `raw`, `staging` y `marts.fact_operacion_comercio`.
  - Los totales del DW pueden quedar **por encima** de la fuente en el valor de las DUAs anuladas desde la primera carga.
  - La conciliación de `calidad/04_negocio.sql` compara staging con marts, que leen lo mismo, así que no detecta esta diferencia.
  - Se acepta como limitación conocida. En la **Fase 2**, el CDC con Debezium recibe los eventos `DELETE` y el hecho podrá marcar la línea como anulada (borrado lógico) en lugar de conservarla como vigente.
- **Cambios intermedios.** Si un atributo SCD2 cambia dos veces entre dos corridas, solo se guarda el último valor. La frecuencia de 15 minutos reduce ese riesgo.
- **Historia previa a la primera carga.** No existe: la primera versión se asume vigente desde 2024-01-01.

**Riesgos y mitigación:**

| Riesgo | Mitigación |
|---|---|
| El bloqueo `SHARE` detiene unos segundos las escrituras de la fuente | `lock_timeout` de 30 s y reintentos de la tarea |
| Que falle la API del Banco Mundial (internet) | La tarea registra `OMITIDO` en la bitácora y no tumba el DAG, porque la fuente principal no depende de ella |
| Que un error de datos llegue a las consultas | Las pruebas de calidad fallan la tarea; la causa se diagnostica en los logs de Airflow y en `control.cuarentena` |
| Secretos en el repositorio | Las credenciales van en `.env` (no versionado) y en Connections de Airflow por variables de entorno; solo se versiona `.env.example` |
