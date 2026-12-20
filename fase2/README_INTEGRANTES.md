# SS2 – Grupo 13 | Guía de continuidad y despliegue de la fase 2

**Dominio:** Comercio exterior  
**Destinatarios:** Integrante 2 e integrante 3  
**Fecha:** 20 de diciembre de 2026

Esta guía explica cómo utilizar la infraestructura entregada por el integrante 1, acceder a los datos, continuar el desarrollo y preparar la integración final. Complementa el `fase2/README.md` del repositorio; no reemplaza el enunciado.

## 1. Qué entrega el integrante 1

- PostgreSQL de la fase 1, conservando su esquema OLTP y publicación `ss2_publicacion`.
- Kafka (KRaft) y Kafka Connect con Debezium; captura de las nueve tablas de comercio exterior.
- Un consumidor Python orquestado por Airflow que escribe un archivo JSONL por tópico y lote en Unity Catalog. Confirma offsets solo después de las subidas.
- DAG `fase2_cdc_pipeline` cada cinco minutos, con máximo una ejecución activa.
- DAG `fase2_api_pipeline` diario, con dlt, estado persistente y ventana de revisión de dos años para los indicadores del Banco Mundial.
- Jobs de Databricks, notebooks de validación y bitácora operativa.
- README, ADR-0002 y evidencias de pruebas.

**Estado al entregar:** la captura, la subida de archivos, la ejecución del Job de validación y la bitácora han funcionado en las pruebas reportadas. Los volúmenes de landing contienen eventos; no deben confundirse con tablas Delta Bronze ya terminadas. La lógica completa de Bronze, Silver, Gold de negocio y el tablero aún corresponde a los integrantes siguientes. La evidencia de idempotencia en Silver y de tres días distintos debe completarse en la integración final.

### Flujo

```mermaid
flowchart LR
    P[PostgreSQL OLTP] --> D[Debezium]
    D --> K[Kafka]
    K --> A[Airflow - CDC]
    API[Banco Mundial] --> DL[Airflow - dlt]
    A --> V[Volumen cdc_raw]
    DL --> VA[Volumen api_raw]
    V --> B[Bronze Delta]
    VA --> B
    B --> S[Silver]
    S --> G[Gold de negocio]
    G --> T[Tablero y analitica]
    A --> L[Volumen bitacora_raw]
    L --> BG[Gold bitacora_ingesta]
```

## 2. Antes de empezar: acordar un solo workspace y una sola fuente oficial

Databricks es un servicio en la nube. El workspace, los volúmenes, las tablas, los notebooks y los Jobs del integrante 1 no se copian automáticamente a la computadora de otro integrante al descargar Git. El token personal de Airflow autentica llamadas a ese workspace; no concede acceso a los compañeros por el hecho de conocer el enlace.

**Workspace oficial del proyecto:**  
`https://dbc-0dc71954-eaef.cloud.databricks.com`

**Catálogo oficial:** `ss2_grupo13`.

### Opción A — Recomendada: trabajar en el mismo workspace

1. El integrante 1 verifica si su Databricks Free Edition permite agregar usuarios: perfil → Settings → Identity and access → Users → Manage → Add user (si la opción está disponible y tiene permiso de administrador).
2. Agrega los correos de los integrantes 2 y 3. Cada uno accede con su propia identidad y acepta la invitación, si corresponde.
3. Otorga los permisos necesarios en los objetos del workspace y Unity Catalog: ambos necesitan poder usar el catálogo/esquemas y leer los datos; el integrante 2 necesita crear/modificar sus tablas y notebooks; el integrante 3 necesita consultar Gold y crear el tablero. No es necesario otorgar privilegios de administración general.
4. Verificar que cada integrante puede abrir el catálogo, ejecutar una consulta SQL y acceder a los notebooks que le correspondan. Dar permiso al Job/compute si es necesario.
5. Mantener **una única fuente de ingesta oficial**, preferiblemente en la computadora del integrante 1. Mientras esté levantada, los demás pueden trabajar remotamente sobre los datos del workspace sin tener Kafka, PostgreSQL y Airflow abiertos en su equipo.

No compartir el token personal, las contraseñas ni las credenciales de sesión. Los demás no necesitan un token para consultar el workspace desde la interfaz web; si conectan un Airflow propio, deben autenticarse con sus propias credenciales autorizadas.

**Importante:** Free Edition tiene restricciones administrativas y de recursos; la disponibilidad de agregar usuarios debe verificarse en el workspace real. No se debe asumir que todos tendrán acceso automáticamente.

### Opción B — Si no pueden acceder al workspace oficial

Cada integrante puede crear su propio ambiente de Databricks para desarrollar y probar:

1. Crear el catálogo, esquemas y volúmenes descritos en la sección 4 en su workspace.
2. Importar los notebooks exportados desde `fase2/lakehouse/`.
3. Solicitar al integrante 1 una copia de los archivos JSONL del conjunto de datos académico que se utilizará como entrada (CDC/API), o levantar todo el flujo local en el workspace de prueba.
4. Si usa un workspace independiente, configurar su URL, su propia credencial y los IDs de sus Jobs. Si modifica el nombre del catálogo, adaptar todas las rutas en Python, SQL y notebooks.
5. Desarrollar código/notebooks sobre ese ambiente y entregarlos por Git; el integrante 1 o quien tenga acceso integra y ejecuta la versión final en el workspace oficial.

Las pruebas separadas son útiles, pero la versión final debe operar en **un único Lakehouse oficial**. No copiar un token de otro usuario para resolver permisos. No conectar un Kafka recién creado a los volúmenes oficiales: sus offsets pueden coincidir con los de otro broker y mezclar snapshots o sobrescribir archivos.

## 3. Requisitos y preparación del repositorio

Para trabajar únicamente en Databricks basta la cuenta autorizada, un navegador y Git para versionar notebooks/SQL. Para levantar el flujo completo se necesita además:

- Docker Desktop en ejecución, con motor Linux y Docker Compose.
- Git/Git Bash y Python en el equipo (registro del conector).
- Acceso a internet; se recomienda un equipo con 16 GB de RAM.
- Puertos disponibles: 5433 (fuente), 5434 (DW), 8080 (Airflow), 8083 (Kafka Connect), 9092 (Kafka).

Verificar primero que la rama del integrante 1 esté integrada. Desde el repositorio:

```powershell
git fetch origin
git status
git switch develop
git pull --ff-only origin develop
```

Si el Pull Request aún no se ha integrado, coordinar con el integrante 1 para partir de su rama `feature/fase2-cdc`. No se debe crear una rama desde una versión que no tenga los archivos de la fase 2.

Cada integrante crea su rama desde el punto acordado (ejemplos):

```powershell
# Integrante 2
git switch -c feature/fase2-lakehouse
# Integrante 3, después de integrar el trabajo del integrante 2:
# git switch -c feature/fase2-analitica
```

Estructura esperada:

```text
SS2_Grupo_13/
├── fase1/
│   ├── ss2-fase1-kit/
│   ├── datos/metas.csv
│   ├── .env.example
│   └── docker-compose.yml
└── fase2/
    ├── airflow/
    │   ├── Dockerfile
    │   ├── requirements.txt
    │   ├── dags/
    │   ├── scripts/
    │   └── data/                  # estado local, no versionar
    ├── cdc/
    ├── lakehouse/
    │   ├── validaciones/
    │   └── gold/
    ├── docs/
    ├── docker-compose.yml
    └── docker-compose.airflow.json
```

## 4. Acceso a Databricks: lo primero que deben probar

En el SQL Editor, seleccionar el compute/SQL warehouse disponible y ejecutar:

```sql
SHOW SCHEMAS IN ss2_grupo13;

LIST '/Volumes/ss2_grupo13/bronze/cdc_raw/';
LIST '/Volumes/ss2_grupo13/bronze/api_raw/';
LIST '/Volumes/ss2_grupo13/bronze/bitacora_raw/';
```

Volúmenes existentes:

| Volumen | Contenido |
|---|---|
| `/Volumes/ss2_grupo13/bronze/cdc_raw/` | Eventos Debezium por tópico y lote. |
| `/Volumes/ss2_grupo13/bronze/api_raw/` | Archivos del Banco Mundial. |
| `/Volumes/ss2_grupo13/bronze/bitacora_raw/` | Registros operativos del pipeline. |

Consulta de ejemplo:

```sql
SELECT
    op,
    before,
    after,
    source.lsn AS lsn,
    _kafka.partition AS particion,
    _kafka.offset AS kafka_offset
FROM read_files(
    '/Volumes/ss2_grupo13/bronze/cdc_raw/ss2.oltp.pais_*.jsonl',
    format => 'json'
)
LIMIT 10;
```

Verificar también la bitácora existente:

```sql
SELECT fecha_procesamiento, topic, eventos_total,
       inserts, updates, deletes, estado_job, latencia_segundos
FROM ss2_grupo13.gold.bitacora_ingesta
ORDER BY fecha_procesamiento DESC
LIMIT 20;
```

Si estos comandos funcionan, **el integrante 2 puede iniciar su trabajo directamente**. No necesita repetir toda la ingesta inicial.

### Solo para una instalación nueva en un workspace de prueba

Crear los objetos con un usuario que tenga permisos suficientes (si el catálogo con ese nombre ya existe, reutilizarlo):

```sql
CREATE CATALOG IF NOT EXISTS ss2_grupo13;
CREATE SCHEMA IF NOT EXISTS ss2_grupo13.bronze;
CREATE SCHEMA IF NOT EXISTS ss2_grupo13.silver;
CREATE SCHEMA IF NOT EXISTS ss2_grupo13.gold;

CREATE VOLUME IF NOT EXISTS ss2_grupo13.bronze.cdc_raw;
CREATE VOLUME IF NOT EXISTS ss2_grupo13.bronze.api_raw;
CREATE VOLUME IF NOT EXISTS ss2_grupo13.bronze.bitacora_raw;
```

Importar los notebooks de `fase2/lakehouse/`, conservando su lenguaje original, y configurar los Jobs antes de ejecutar el DAG.

## 5. Despliegue local completo (solo si es necesario)

**Leer antes:** en el ambiente oficial ya existente, no ejecutar comandos que borren volúmenes ni recrear la fuente. Si solo se necesita recuperar un contenedor detenido, usar `docker start`. Esta sección permite reconstruir la plataforma en un equipo nuevo o en el equipo oficial cuando corresponda.

### 5.1. Levantar PostgreSQL de la fase 1

Desde la raíz del repositorio:

```powershell
Set-Location fase1/ss2-fase1-kit
```

En una instalación nueva, copiar `.env.example` a `.env` y editar:

- `DOMINIO=comercio_exterior`.
- Usuario: `fuente` (mantener el mismo que usa el proyecto).
- Elegir una contraseña local y anotarla de forma segura.
- Puerto de host: `5433` (el puerto dentro de Docker es 5432).

```powershell
docker compose up -d
docker compose ps
```

Si el contenedor `ss2_fuente` ya existe, aunque pertenezca a otro nombre de proyecto Compose, conservarlo:

```powershell
docker ps -a --filter "name=ss2_fuente"
docker start ss2_fuente
```

Verificar el servicio y la publicación:

```powershell
docker exec ss2_fuente psql -U fuente -d fuente -c "SELECT COUNT(*) FROM oltp.declaracion;"
docker exec ss2_fuente psql -U fuente -d fuente -c "SHOW wal_level;"
docker exec ss2_fuente psql -U fuente -d fuente -c "SELECT tablename FROM pg_publication_tables WHERE pubname='ss2_publicacion';"
```

Resultado esperado: `wal_level = logical` y nueve tablas. Si no se está trabajando con el dominio comercio exterior, detenerse y revisar la configuración antes de continuar.

Aplicar identidad de réplica completa si aún no está configurada:

```powershell
@'
SELECT format('ALTER TABLE oltp.%I REPLICA IDENTITY FULL;', tablename)
FROM pg_tables WHERE schemaname = 'oltp'
\gexec
'@ | docker exec -i ss2_fuente psql -U fuente -d fuente
```

Verificar que las nueve tablas aparezcan con `relreplident = f`:

```powershell
docker exec ss2_fuente psql -U fuente -d fuente -c "SELECT relname, relreplident FROM pg_class JOIN pg_namespace ON pg_namespace.oid=pg_class.relnamespace WHERE nspname='oltp' AND relkind='r' ORDER BY relname;"
docker network inspect ss2_red
```

### 5.2. Configurar el entorno de Airflow de la fase 1

Desde `fase1/`, en una instalación nueva, copiar `.env.example` a `.env`.

Completar todas las variables, usando contraseñas propias no vacías:

- `AIRFLOW_DB_PASSWORD`, `DW_PASSWORD` y `AIRFLOW_ADMIN_PASSWORD`.
- `AIRFLOW_JWT_SECRET`, `AIRFLOW_API_SECRET`, `AIRFLOW_FERNET_KEY`.
- `FUENTE_PASSWORD` = contraseña real del contenedor de origen.
- `FUENTE_HOST=fuente`, `FUENTE_PORT=5432`, `FUENTE_DATABASE=fuente`, `FUENTE_USER=fuente`.
- `AIRFLOW_IMAGE_NAME=apache/airflow:3.1.3`.

Generar las claves en un equipo con Python:

```powershell
python -c "import base64,os; print(base64.urlsafe_b64encode(os.urandom(32)).decode())"
python -c "import secrets; print(secrets.token_urlsafe(48))"
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

La primera salida corresponde a la Fernet key; las siguientes dos a JWT y API respectivamente. Pegarlas en el archivo local, sin compartirlas. Si la infraestructura ya existe, conservar su `.env` original y sus claves.

### 5.3. Levantar Kafka y registrar Debezium

Desde `fase2/`:

```powershell
docker compose up -d
docker compose ps
```

Crear `fase2/.env` (solo local) con la variable `FUENTE_PASSWORD` y la contraseña **real** de PostgreSQL. Usar una plantilla .env.example sin secretos si está disponible.

Abrir Git Bash en `fase2/`:

```bash
bash cdc/registrar_conector.sh
```

Validar en PowerShell:

```powershell
Invoke-RestMethod -Uri "http://localhost:8083/connectors/ss2-comercio-exterior/status" | ConvertTo-Json -Depth 10
docker exec ss2_kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server kafka:29092 --list
docker exec ss2_fuente psql -U fuente -d fuente -c "SELECT slot_name, plugin, active FROM pg_replication_slots;"
```

El conector y la tarea deben estar RUNNING; deben aparecer los nueve tópicos `ss2.oltp.*`; la ranura `ss2_fase2_slot` debe estar activa cuando Debezium esté conectado.

### 5.4. Levantar Airflow reutilizando Compose de la fase 1

Continuar desde `fase2/`:

```powershell
New-Item -ItemType Directory -Force airflow/data | Out-Null
docker build -t ss2-airflow-fase2:1.0 ./airflow
```

Si es un despliegue nuevo, utilizar `ss2-comercio` como identificador Compose. Si ya existe una instalación, ejecutar `docker compose ls` y utilizar su nombre actual para conservar volúmenes, base de metadatos, conexiones y usuarios; no crear un proyecto duplicado.

```powershell
docker compose -p ss2-comercio `
    --env-file ../fase1/.env `
    -f ../fase1/docker-compose.yml `
    -f ./docker-compose.airflow.json `
    config --quiet

docker compose -p ss2-comercio `
    --env-file ../fase1/.env `
    -f ../fase1/docker-compose.yml `
    -f ./docker-compose.airflow.json `
    up -d
```

Abrir `http://localhost:8080` e ingresar con el usuario y contraseña del archivo de entorno de fase 1.

Verificar (si se usó el nombre de proyecto indicado):

```powershell
docker exec ss2-comercio-airflow-scheduler-1 python -c "import confluent_kafka; import airflow.providers.databricks; import dlt; print('Dependencias OK')"
docker exec ss2-comercio-airflow-scheduler-1 airflow dags list-import-errors
docker exec ss2-comercio-airflow-scheduler-1 airflow dags list
```

Esperar a que Airflow reconozca los DAG de ambas fases. Para una instalación nueva, ejecutar también el DAG de fase 1 si se requiere el DW local de comparación.

### 5.5. Configurar la conexión de Databricks en Airflow

En la interfaz de Airflow, crear o revisar la Connection:

| Campo | Valor |
|---|---|
| Connection ID | `databricks_default` (exacto, minúsculas). |
| Connection Type | Databricks. |
| Host | URL de su workspace, con HTTPS. |
| Password | Token válido de su propia identidad autorizada. |

No guardar el token en archivos versionados ni imprimirlo en logs. Con una instalación nueva, validar mediante el DAG `fase2_prueba_databricks`; ejecutarlo solo en un volumen de prueba o excluir sus archivos de la lectura CDC.

### 5.6. Configurar los Jobs de Databricks

En el workspace actual, los IDs reportados son:

| Job | ID actual | Uso |
|---|---:|---|
| `ss2_fase2_procesamiento_cdc` | 747651829197122 | Validación inicial; integrar aquí la secuencia Bronze → Silver → Gold. |
| `ss2_fase2_bitacora_gold` | 979614504732599 | Consolidación de bitácora operativa. |

En un workspace distinto, crear los Jobs con compute serverless y tareas de notebook correspondientes; los IDs serán distintos. Actualizar las constantes `DATABRICKS_JOB_ID` y `DATABRICKS_BITACORA_JOB_ID` en `fase2/airflow/dags/fase2_cdc_pipeline.py`. No cambiar los IDs oficiales sin coordinación.

Verificar que el DAG principal espera el resultado del Job, que ambos Jobs están operativos y que los notebooks de validación y bitácora se encuentran importados. La latencia medida solo representa llegada a Gold de negocio cuando el Job principal realmente termina esas transformaciones.

### 5.7. Ejecutar y comprobar

En un workspace de prueba aislado, o coordinando con el responsable de la ingesta oficial, ejecutar:

```powershell
docker exec ss2-comercio-airflow-scheduler-1 airflow dags unpause fase2_cdc_pipeline
docker exec ss2-comercio-airflow-scheduler-1 airflow dags trigger fase2_cdc_pipeline
docker exec ss2-comercio-airflow-scheduler-1 airflow dags unpause fase2_api_pipeline
docker exec ss2-comercio-airflow-scheduler-1 airflow dags trigger fase2_api_pipeline
```

No lanzar múltiples ejecuciones manuales si ya corre una programada. Validar en Airflow el DAG CDC con sus cinco tareas:

1. ingesta_kafka
2. ejecutar_databricks
3. registrar_bitacora
4. actualizar_bitacora_gold
5. verificar_estado_final

Comprobar los tres volúmenes con las consultas de la sección 4. En la API, la primera carga histórica consulta desde 2015; las siguientes usan la marca incremental con ventana de revisión de dos años. No borrar `fase2/airflow/data/dlt_state/` entre corridas. Este directorio es local, contiene estado y archivos pendientes y no debe versionarse.

## 6. Integrante 2: construcción del Lakehouse

**Empezar primero.** Su dependencia es la existencia de archivos CDC y API en los volúmenes, no que se levante una segunda plataforma.

### 6.1. Revisar las entradas

Los nueve tópicos corresponden a:
`aduana`, `declaracion`, `declaracion_linea`, `departamento`, `empresa`, `municipio`, `pais`, `producto_sac`, `tipo_cambio`.

Campos de cada evento:

| Campo | Uso |
|---|---|
| `op` | r = snapshot; c = inserción; u = actualización; d = eliminación. |
| `before` y `after` | Datos anteriores/posteriores. DELETE conserva la fila anterior. |
| `source.lsn`, `source.ts_ms` | Orden de cambios y timestamp de la fuente. |
| `_kafka.topic`, `_kafka.partition`, `_kafka.offset`, `_kafka.key` | Identificación de mensajes dentro del Kafka oficial. |
| `_batch_id`, `_file_name` | Trazabilidad del lote y archivo. |

El consumidor descarta el mensaje tombstone nulo, pero conserva y contabiliza el DELETE normal. Excluir de las lecturas CDC los archivos de prueba llamados `prueba_airflow.jsonl` y `prueba_conexion.json`. Leer por patrones reales `ss2.oltp.<tabla>_*.jsonl`.

### 6.2. Crear Bronze, Silver y Gold

Trabajar en este orden:

1. **Bronze Delta:** guardar los eventos íntegros y sus metadatos. Mantener una estrategia de solo inserción, evitando volver a insertar eventos con la misma identidad (tópico, partición, offset del Kafka oficial). No eliminar eventos.
2. **Silver actual:** una tabla por origen. Aplicar el último evento de cada llave según el orden de WAL y desempate cuando corresponda. Usar MERGE INTO, aplicar DELETE o conservar baja lógica y protegerse de reprocesamientos de eventos antiguos.
3. **Silver histórico:** reconstruir versiones con vigencia desde/hasta, especialmente el tamaño de empresa (`empresa.tamano`) para consultar el atributo vigente en la fecha de declaración. Conservar cierres por actualización y eliminación cuando corresponda.
4. **Calidad:** implementar al menos cuatro reglas; registrar cada rechazo con motivo en cuarentena y sus métricas por lote. Revisar las reglas y tipos de datos que usaba la fase 1; evitar inventar restricciones sin validar el dominio.
5. **API Banco Mundial:** persistir datos crudos en Bronze y consolidar revisiones en Silver por `indicador, anio` considerando la ingesta más reciente válida. Agregar su uso a una tabla Gold para el tablero.
6. **Metas:** utilizar `fase1/datos/metas.csv` como referencia oficial (si se sube a Databricks, usar un volumen separado, por ejemplo `bronze/metas_raw`). No inventar metas nuevas.
7. **Gold de negocio:** construir tablas adecuadas para los KPI del enunciado:

   - Exportaciones, importaciones y balanza diaria y mensual en USD y GTQ.
   - Avance de exportaciones FOB frente a meta mensual por capítulo SAC.
   - DUA anuladas y monto FOB rectificado a partir de CDC.
   - Exportaciones por tamaño histórico de empresa a la fecha de la declaración.
   - Frescura: hora del último cambio y latencia del último lote.
   - Al menos un indicador que utilice la API del Banco Mundial.

8. **Automatización:** coordinar la actualización del Job principal para ejecutar Bronze, Silver y Gold en orden sin pasos manuales. Usar el Job existente de bitácora al final del DAG. No limitar el Job principal al notebook de validación.
9. **Pruebas:** comprobar conteos, INSERT/UPDATE/DELETE, reproducir un mismo lote dos veces y comprobar que Silver no duplica ni resucita registros borrados. Incluir evidencia de cuarentena, historial y métricas. No reiniciar offsets ni borrar datos del workspace oficial para probarlo.
10. Exportar notebooks/SQL a `fase2/lakehouse/` y actualizar el README con el esquema y las dependencias entre las tablas.

Estructura recomendada (nombres de ejemplo, ajustarlos a la implementación):

```text
lakehouse/
├── bronze/
├── silver/
├── gold/
└── validaciones/
```

### 6.3. Entrega al integrante 3

Proporcionar:

- Nombres completos de las tablas Gold y esquema de columnas (tipo y significado).
- Granularidad, claves y filtros de cada tabla.
- Relación con metas, API y fuentes de fase 1.
- Consultas de validación y ejemplos reproducibles.
- Notebook/SQL para cada capa en Git.
- Job ejecutado exitosamente y captura de la actualización automática.
- Evidencia de DELETE en Bronze y Silver, mostrando la misma llave.
- Fecha de corte o momento de la última corrida.

Integrar los commits del integrante 2 en la rama de integración antes de que el integrante 3 cree su rama definitiva.

## 7. Integrante 3: análisis, reconciliación y tablero

**Después del integrante 2.** Puede revisar el enunciado desde antes, pero no debe construir KPIs sobre tablas Gold inexistentes ni calcularlos a mano.

1. Consultar las tablas Gold y confirmar la granularidad y columnas acordadas.
2. Crear `fase2/docs/kpis.md`: por cada KPI, pregunta de negocio, fórmula, granularidad, tabla Gold, filtros, meta y sentido de interpretación.
3. Crear `fase2/analisis/` con al menos cuatro consultas usando ventanas: acumulado mensual, promedio móvil de siete días, variación contra periodo anterior y ranking.
4. Reconciliar un mismo KPI entre PostgreSQL OLTP, Data Warehouse fase 1 y Gold. Usar la **misma fuente y el mismo periodo/corte**. Si el OLTP original está en otro equipo, pedir ejecutar las consultas allí o trabajar juntos; una instalación reinicializada no es equivalente.
5. Documentar el resultado numérico y las diferencias reales en `fase2/docs/reconciliacion.md`, explicando cuál es el valor correcto y por qué.
6. Construir tablero preliminar sobre Gold (Databricks AI/BI o herramienta permitida). Incluir como mínimo cinco visualizaciones: meta, tendencia, ranking, indicador exclusivamente CDC y frescura. Incluir la API en al menos un indicador.
7. Comprobar que el tablero lee las tablas actualizadas sin exportaciones/manualidades. Preparar tres hallazgos de negocio y una recomendación.
8. Guardar exportación/capturas en `fase2/tablero/` y completar documentación y evidencias.

## 8. Prueba conjunta y preparación de entrega

Los tres deben comprobar lo siguiente en la ingestión oficial:

- Contenedores levantados, conector RUNNING y ranura activa.
- DAG de fase 1 conservado, DW existente y consultas utilizables.
- DAG CDC y API con últimas corridas exitosas.
- Cambios nuevos provenientes de PostgreSQL que llegan a Kafka → volumen → Bronze → Silver → Gold → tablero.
- Para generar cambios académicos, usar el simulador en la fuente oficial (coordinar antes). En PowerShell, por ejemplo: `docker exec ss2_fuente psql -U fuente -d fuente -c "CALL sim.simular(20);"`. Confirmar qué operaciones generó y esperar la ejecución del DAG. Para evidenciar un borrado puntual, elegir un registro de prueba sin relaciones que impidan eliminarlo y seguir su llave.
- Interrupción y recuperación controlada del proceso, incluyendo prueba a mitad de lote y verificación de no pérdida/duplicación en Silver.
- Evidencia real de INSERT, UPDATE y DELETE en Bronze de al menos tres días distintos, según el enunciado. Si aún no se cumple, comunicarlo; no fabricar fechas ni capturas.
- Cuarentena, métricas, historial, reconciliación y tablero verificables.
- Diagrama de arquitectura actualizado (`fase2/docs/arquitectura.png`) y enlace al repositorio.

### Git y seguridad

- Cada integrante realiza commits propios verificables.
- Usar `.env.example` con valores de ejemplo/no secretos; nunca versionar `.env`, tokens, logs, caches, volúmenes o archivos de estado dlt.
- Antes de cada commit revisar `git status --short` y `git diff --staged`. El archivo .gitignore deberá excluir, como mínimo, `.env`, `__pycache__/`, `*.pyc`, `logs/` y `airflow/data/`.
- No usar `docker compose down -v`, `docker volume prune`, eliminar ranuras o reiniciar offsets sin coordinar y respaldar; se puede perder historia o generar una nueva captura.
- Si Debezium permanece apagado por varios días, revisar retención de WAL y documentar el procedimiento de recuperación de la ranura. No eliminarla indiscriminadamente.
- Evitar capturas con secretos. Revocar cualquier token que haya sido expuesto antes de entregar.
- Crear el tag `fase2` únicamente cuando el equipo haya integrado y validado el commit completo. Subir la entrega y ZIP sin datos/logs/credenciales según el enunciado.

## 9. Referencias y archivos de apoyo

- Enunciado: «798 Seminario de Sistemas 2 – Proyecto Fase 2 – CDC, Lakehouse y Analítica Operativa».
- Configuración técnica en `fase2/README.md` y `fase2/docs/adr/0002-cdc-lakehouse.md`.
- Evidencias: `fase2/docs/evidencia_cdc.md` y `fase2/docs/evidencias/`.
- Fase 1: `fase1/README.md`, `fase1/datos/metas.csv` y los SQL de transformación/analítica.
- Databricks: [limitaciones de Free Edition](https://docs.databricks.com/aws/en/getting-started/free-edition-limitations) y [administración de usuarios del workspace](https://docs.databricks.com/aws/en/admin/users-groups/users).

**Nota de verificación:** los comandos y rutas se basan en el repositorio de la fase 1, el ZIP de fase 2 revisado y las ejecuciones reportadas. No se ha comprobado un despliegue real en otra computadora ni que el workspace Free Edition permita invitar a los otros integrantes. Validar el acceso y los permisos de colaboración antes de iniciar el trabajo remoto.
