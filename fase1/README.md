# Proyecto Fase 1 — Data Warehouse y Orquestación (Grupo 13)

Seminario de Sistemas 2 · Sección P · Grupo 13

| | |
|---|---|
| **Dominio** | `comercio_exterior`: declaraciones aduaneras (exportaciones, importaciones, tipo de cambio) |
| **Variante técnica** | 2: ingesta incremental desde API con **dlt**, orquestada por Airflow (indicadores del Banco Mundial para Guatemala) |
| **Ruta** | A: **Airflow 3 + PostgreSQL 16** (staging y marts en PostgreSQL) |
| **Arquitectura** | [`docs/adr/0001-arquitectura.md`](docs/adr/0001-arquitectura.md) · [`docs/arquitectura.png`](docs/arquitectura.png) ([`.drawio`](docs/arquitectura.drawio)) |
| **Modelo y diccionario** | [`docs/modelo.pdf`](docs/modelo.pdf) · [`docs/modelo_dimensional.md`](docs/modelo_dimensional.md) · [`docs/diccionario.md`](docs/diccionario.md) |

![Arquitectura](docs/arquitectura.png)

---

## 1. Requisitos

- **Docker** con **Docker Compose v2** (`docker compose version`).
- 8 GB de RAM libres, como recomendación: Airflow con LocalExecutor y 3 PostgreSQL.
- Puertos libres en el equipo:
  - **5433**: fuente del kit.
  - **5434**: data warehouse.
  - **8080**: interfaz de Airflow.
- **Internet** en los contenedores de Airflow, para dos cosas:
  - Instalar `dlt[postgres]` al arrancar.
  - Consultar la API del Banco Mundial.
- **Python 3**, solo para generar las claves del `.env`.
- Opcional: DBeaver o `psql` para revisar el DW.

**Cuentas y credenciales:** la ruta A **no necesita cuentas en la nube** (ni Databricks ni AWS), y la API del Banco Mundial es pública, sin llave. Las únicas credenciales son las contraseñas locales de las bases y de Airflow, que van en `.env` (no versionado). Solo se versiona [`.env.example`](.env.example).

## 2. Estructura

```
fase1/
├── README.md
├── .env.example                 # plantilla de variables (sin secretos)
├── docker-compose.yml           # Airflow 3 (LocalExecutor) + airflow-db + dw-db
├── dags/
│   ├── fase1_pipeline.py        # DAG fase1_pipeline_comercio_exterior
│   ├── ingesta.py               # extracción incremental, validación y cuarentena
│   └── dlt_banco_mundial.py     # variante 2: pipeline dlt (API Banco Mundial)
├── sql/                         # DDL de control y raw
│   ├── 01_control.sql           # control.marca_agua, bitacora_cargas, cuarentena
│   └── 02_raw.sql               # esquema raw particionado por lote
├── transformacion/              # ELT en PostgreSQL (ejecutado por el DAG)
│   ├── 01_staging.sql ... 06_metas.sql
├── calidad/                     # pruebas que detienen el DAG si fallan
│   ├── 01_dimensiones.sql ... 05_scd2.sql
├── analisis/                    # consultas analíticas de negocio
│   ├── 01_comercio_mes_pais_region.sql ... 07_cruce_banco_mundial_dlt.sql
├── datos/metas.csv              # metas de exportación dic-2026 a dic-2027
├── docs/
│   ├── adr/0001-arquitectura.md
│   ├── arquitectura.png / arquitectura.drawio
│   ├── modelo.pdf / modelo_dimensional.md
│   └── diccionario.md
└── ss2-fase1-kit/               # kit de la fuente (base transaccional + simulador)
```

## 3. Levantar todo desde cero

> Todos los comandos se ejecutan desde la carpeta `fase1/` del repositorio, salvo que se indique otra.

### 3.1 Base de origen (kit)

```bash
cd ss2-fase1-kit
cp .env.example .env
# En .env:  DOMINIO=comercio_exterior
#           (si el 5433 está ocupado, cambie FUENTE_PUERTO, p. ej. 5435)
docker compose up -d
docker compose logs -f fuente     # esperar "database system is ready to accept connections" y Ctrl+C
docker compose exec fuente psql -U fuente -d fuente -c "SELECT count(*) FROM oltp.declaracion;"   # 8500
cd ..
```

El kit crea la red Docker **`ss2_red`**. El proyecto la usa como red externa, así que el kit **debe levantarse primero**.

### 3.2 Proyecto (Airflow + data warehouse)

1. Crear el `.env` a partir de la plantilla:
   ```bash
   cp .env.example .env
   ```
2. Generar las claves y pegarlas en `.env`:
   ```bash
   python3 -c "import base64,os; print(base64.urlsafe_b64encode(os.urandom(32)).decode())"  # AIRFLOW_FERNET_KEY
   python3 -c "import secrets; print(secrets.token_urlsafe(48))"                           # AIRFLOW_JWT_SECRET
   python3 -c "import secrets; print(secrets.token_urlsafe(48))"                           # AIRFLOW_API_SECRET
   ```
3. Completar en `.env`:

   | Variable | Valor |
   |---|---|
   | `AIRFLOW_DB_PASSWORD`, `DW_PASSWORD`, `AIRFLOW_ADMIN_PASSWORD` | contraseñas que usted elija (no vacías) |
   | `FUENTE_PASSWORD` | `fuente_ss2` (la del kit) |
   | `FUENTE_HOST` / `FUENTE_PORT` | `fuente` / `5432`: nombre y puerto **dentro** de `ss2_red`, no `localhost:5433` |

4. **Solo en Linux:** poner su UID en `AIRFLOW_UID` y crear `logs/` con su usuario. Si no, el `dag-processor` se reinicia en bucle con `PermissionError: '/opt/airflow/logs/dag_processor'`.
   ```bash
   sed -i "s/^AIRFLOW_UID=.*/AIRFLOW_UID=$(id -u)/" .env
   mkdir -p logs
   ```
5. Levantar:
   ```bash
   docker compose up -d
   docker compose ps          # api-server y scheduler en "healthy"; airflow-init en "exited (0)"
   ```
   La primera vez tarda unos minutos: descarga `apache/airflow:3.1.3` y cada servicio instala `dlt[postgres]`.

### 3.3 Conexiones

No se crean a mano. El `docker-compose.yml` las define como variables de entorno a partir del `.env`, así que no hay credenciales en el código:

| Connection ID | Variable | Destino |
|---|---|---|
| `fuente_postgres` | `AIRFLOW_CONN_FUENTE_POSTGRES` | `fuente:5432/fuente` (kit, red `ss2_red`) |
| `dw_postgres` | `AIRFLOW_CONN_DW_POSTGRES` | `dw-db:5432/datawarehouse` (red interna) |

El pipeline dlt toma `DW_USER`, `DW_PASSWORD` y `DW_DATABASE` del entorno.

Para revisar el DW desde su equipo: `localhost:5434`, base `datawarehouse`, usuario `dw` y la clave de `DW_PASSWORD`.

### 3.4 Primera carga

1. Abrir Airflow en <http://localhost:8080> (usuario `admin` y la clave de `AIRFLOW_ADMIN_PASSWORD`).
2. Activar el DAG **`fase1_pipeline_comercio_exterior`** (viene pausado) y pulsar **Trigger**.

Desde la terminal, lo mismo:
```bash
docker compose exec airflow-scheduler airflow dags unpause fase1_pipeline_comercio_exterior
docker compose exec airflow-scheduler airflow dags trigger fase1_pipeline_comercio_exterior
docker compose exec airflow-scheduler airflow dags list-runs fase1_pipeline_comercio_exterior
```

La primera corrida carga **todo el histórico**: 28 872 filas de las 9 tablas `oltp`, de las cuales 61 líneas van a cuarentena por FOB nulo o ≤ 0. Después transforma y ejecuta las pruebas.

## 4. Cómo funciona el DAG

`fase1_pipeline_comercio_exterior` usa la TaskFlow API:
- `schedule="*/15 * * * *"`, `catchup=False` (justificado en el ADR) y `max_active_runs=1`.
- `retries=2`, `retry_delay=1 min` y `execution_timeout=20 min` en todas las tareas.

```
inicializar_esquemas → extraccion_incremental → verificar_ingesta → cargar_metas
    → cargar_api_banco_mundial → ejecutar_transformacion → ejecutar_calidad
```

| Tarea | Qué hace |
|---|---|
| `inicializar_esquemas` | Ejecuta `sql/01_control.sql` y `sql/02_raw.sql` (idempotentes) |
| `extraccion_incremental` | Por tabla: extrae `actualizado_en` en el rango (marca guardada, marca superior]; valida; manda los rechazos a `control.cuarentena` y los válidos a `raw`, particionado por lote; avanza la marca solo si la carga terminó bien |
| `verificar_ingesta` | Falla si alguna tabla no quedó `EXITOSO` o si `extraídas ≠ cargadas + rechazadas` |
| `cargar_metas` | Carga `datos/metas.csv` en `raw.metas` |
| `cargar_api_banco_mundial` | Variante 2: dlt → `raw_api.indicadores_gt` (merge por indicador y año) |
| `ejecutar_transformacion` | `transformacion/01..06.sql`: staging, DDL de marts, dimensiones, SCD2, hechos y metas |
| `ejecutar_calidad` | `calidad/01..05.sql`: **falla el DAG** si alguna prueba reporta violaciones |

La transformación **solo corre si la extracción terminó bien**: depende de `verificar_ingesta`.

## 5. Simulador y corridas sucesivas

Comandos desde `ss2-fase1-kit/`:
```bash
docker compose exec fuente psql -U fuente -d fuente -c "CALL sim.simular(100);"   # una ráfaga
docker compose --profile simulador up -d                                          # simulación continua
docker compose --profile simulador stop simulador                                 # detenerla
```

El DAG corre solo cada 15 minutos. Con el simulador activo, cada corrida captura los cambios, y los cambios de `empresa.tamano` y `pais.acuerdo_comercial` generan versiones SCD2. Para la calificación se piden **al menos 5 entidades con 2 o más versiones**.

## 6. Verificaciones

`DW` es un atajo para abrir `psql` contra el data warehouse:
```bash
DW="docker compose exec -T dw-db psql -U dw -d datawarehouse"
```

| Qué se verifica | Comando |
|---|---|
| Bitácora por lote y tabla | `$DW -c "SELECT lote, tabla, filas_extraidas, filas_cargadas, filas_rechazadas, estado FROM control.bitacora_cargas ORDER BY inicio DESC LIMIT 20;"` |
| La marca de agua avanza | `$DW -c "SELECT * FROM control.marca_agua ORDER BY tabla;"` |
| Segunda corrida sin cambios trae 0 filas | Disparar el DAG otra vez **sin** simulador; el nuevo lote debe sumar 0 extraídas |
| Cuarentena con su motivo | `$DW -c "SELECT tabla, motivo, count(*) FROM control.cuarentena GROUP BY 1,2;"` |
| Pruebas de calidad (todas en 0) | `for f in calidad/*.sql; do $DW -f /dev/stdin < $f; done` |
| Entidades SCD2 con 2 o más versiones | `$DW -c "SELECT 'empresa', count(*) FROM (SELECT empresa_id FROM marts.dim_empresa GROUP BY 1 HAVING count(*)>1) x UNION ALL SELECT 'pais', count(*) FROM (SELECT pais_id FROM marts.dim_pais GROUP BY 1 HAVING count(*)>1) y;"` |

## 7. Consultas analíticas (`analisis/`)

Cada archivo trae, en el encabezado, la pregunta de negocio, la definición de los indicadores y las tablas que usa.

| Archivo | Pregunta | Técnica |
|---|---|---|
| `01_comercio_mes_pais_region.sql` | Exportaciones e importaciones FOB (USD y GTQ) por mes, país y región | `FILTER` |
| `02_balanza_comercial_mensual.sql` | Balanza comercial mensual, variación y acumulado anual | **Ventana** (`LAG`, `SUM OVER`) |
| `03_capitulos_sac_valor_peso.sql` | Capítulos SAC con mayor valor y peso exportado | **Ventana** (`RANK`, participación) |
| `04_aduana_medio_transporte.sql` | Valor por aduana y medio de transporte | Ventana (participación) |
| `05_exportaciones_tamano_empresa_scd2.sql` | Exportaciones por tamaño de empresa **vigente en la fecha de la declaración**, comparado con el tamaño actual | **SCD tipo 2** |
| `06_cumplimiento_metas.sql` | Cumplimiento de la meta mensual por capítulo SAC | Metas + ventana (acumulado) |
| `07_cruce_banco_mundial_dlt.sql` | Comercio anual frente a PIB, inflación y exportaciones % del PIB | Cruce con la fuente dlt (variante 2) |

Para ejecutarlas:
```bash
docker compose exec -T dw-db psql -U dw -d datawarehouse -f /dev/stdin < analisis/05_exportaciones_tamano_empresa_scd2.sql
```

## 8. Metas (`datos/metas.csv`)

**Formato:** `mes,capitulo,meta_fob_usd`.
- `mes` es el primer día del mes.
- `capitulo` se escribe como en `oltp.producto_sac.capitulo`.
- `meta_fob_usd` está en dólares FOB.

**Granularidad:** mes × capítulo SAC, de **diciembre de 2026 a diciembre de 2027**. Son 13 meses × 8 capítulos = **104 filas**.

**Supuestos con que se calcularon:**
1. **Capítulos incluidos.** Solo los 8 capítulos con exportaciones en el histórico:
   - 07 Hortalizas, 08 Frutas, 09 Café/té/especias y 15 Grasas y aceites.
   - 17 Azúcares, 21 Preparaciones diversas, 30 Productos farmacéuticos y 61 Prendas de punto.

   Los otros 8 capítulos solo registran importaciones, así que una meta de exportación no aplica.
2. **Base.** Promedio mensual de exportaciones FOB del capítulo en los **24 meses completos más recientes** (dic-2024 a nov-2026). Se calcula con `marts.fact_operacion_comercio` tras la carga del 15-dic-2026.
3. **Crecimiento.** **5 % anual**, compuesto mes a mes: `meta(mes k) = base × 1.05^(k/12)`, con k = 0 en dic-2026 y k = 12 en dic-2027. Es conservador frente al crecimiento compuesto histórico (~6.6 % anual: +17.7 % en 2025 y −3.4 % en ene-nov 2026).
4. **Sin estacionalidad.** La correlación del patrón mensual entre años es negativa (−0.13 entre 2024 y 2025, −0.36 entre 2025 y 2026), así que un índice estacional solo repetiría ruido.
5. **Redondeo** a centenas de dólares.
6. **Limitación.** Los datos de la fuente son **sintéticos**: las metas sirven para demostrar el Balanced Scorecard, no representan cifras reales del país. En diciembre de 2026, el simulador concentra transacciones nuevas, así que el cumplimiento de ese mes puede salir inflado.

**Carga:** la tarea `cargar_metas` del DAG lee el CSV en cada corrida → `raw.metas` → `staging.stg_metas` → `MERGE` en `marts.fact_meta_exportacion`.

## 9. Problemas comunes

| Síntoma | Causa y solución |
|---|---|
| `network ss2_red declared as external, but could not be found` | El kit no está levantado. Ejecute `docker compose up -d` en `ss2-fase1-kit/` primero |
| `airflow-dag-processor` se reinicia; `PermissionError … /opt/airflow/logs` | En Linux, `AIRFLOW_UID` no coincide con su usuario. Ver el paso 3.2.4 y, si `logs/` ya existe como root: `sudo chown -R $(id -u):0 logs` |
| `port is already allocated` en el 5433 | Otro PostgreSQL usa el puerto. Cambie `FUENTE_PUERTO` en `ss2-fase1-kit/.env`; el proyecto no cambia, porque usa `fuente:5432` dentro de `ss2_red` |
| La tarea `cargar_api_banco_mundial` registra `OMITIDO` | Sin internet o sin `dlt` instalado. El DAG sigue, pero `raw_api` no se actualiza; revise el log de la tarea |
| `ejecutar_calidad` falla | Una prueba reportó violaciones. El log dice cuál (`archivo | prueba = n`). Corra ese archivo con `$DW -f` para ver el detalle |
| El DW tiene datos de otro dominio o de pruebas | `docker compose down -v && docker compose up -d` (borra los volúmenes del proyecto) |

## 10. Roles y aportes

| Integrante | Carné | Rol en la Fase 1 | Aportes principales (ver historial de commits) |
|---|---|---|---|
| Jemima Solmaira Chavajay | 201801521 | Ingeniería de datos | `docker-compose.yml` (Airflow 3 + LocalExecutor, redes), `.env.example`, `sql/01_control.sql`, `sql/02_raw.sql` (particiones por lote), extracción incremental con marca de agua, validación y cuarentena (`dags/ingesta.py`), DAG base |
| Jose Andres de Paz Benito | 202202525 | Analytics engineering | Adaptación de la ingesta a `comercio_exterior`, staging, DDL de marts, dimensiones, SCD2 (`dim_empresa`, `dim_pais`) con MERGE, hechos incrementales, carga de metas, pruebas de calidad 01–05, cableado de transformación y calidad en el DAG, pipeline dlt del Banco Mundial (variante 2), modelo dimensional |
| Kevin José de la Cruz Girón | 202010844 | Analítica y documentación | ADR-0001 (alternativas, catchup, borrados), diagrama de arquitectura (`.drawio`/`.png`), `datos/metas.csv` y sus supuestos, consultas analíticas 01–06, ampliación del diccionario (valores aceptados, unidades, linaje), README, prueba de punta a punta y corrección de los valores aceptados en `calidad/03_categorias.sql` |
