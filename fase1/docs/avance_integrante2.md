# Avance Integrante 02 — comercio_exterior (Grupo 13)

**Rama:** `feature/fase1-modelado`  
**Dominio:** `comercio_exterior` · **Variante 2:** dlt · **Ruta A:** PostgreSQL + Airflow  
**Fecha:** 2026-12-14

Este documento resume lo implementado (commits locales, sin push) y cómo probarlo de forma detallada.

---

## 1. Commits realizados (locales)

| Commit | Mensaje | Archivos | Qué incluye |
|---|---|---|---|
| `d1da26d` | feat(fase1): adaptar ingesta a comercio_exterior | `fase1/dags/ingesta.py` | A1/A3/A4 |
| `bcaba0b` | feat(fase1): renombrar dag pipeline a comercio_exterior | `fase1/dags/fase1_pipeline.py` | A2 |
| `2533be9` | feat(fase1): agregar staging de comercio_exterior | `fase1/transformacion/01_staging.sql` | B2 |
| `5619ef4` | feat(fase1): agregar ddl de marts comercio_exterior | `fase1/transformacion/02_marts_ddl.sql` | B3 |
| `645dbcb` | feat(fase1): agregar carga de dimensiones tipo 1 | `fase1/transformacion/03_dimensiones.sql` | B4 |
| `801c587` | feat(fase1): agregar carga scd2 empresa y pais | `fase1/transformacion/04_scd2.sql` | B5 |
| `acdf370` | feat(fase1): agregar carga de hechos comercio_exterior | `fase1/transformacion/05_hechos.sql` | B6 (hechos) |
| `c769071` | feat(fase1): agregar carga de metas de exportacion | `fase1/transformacion/06_metas.sql`, `fase1/datos/metas.csv` | B6 (metas) |
| `b832d07` | feat(fase1): agregar pruebas de calidad de dimensiones e integridad | `fase1/calidad/01_dimensiones.sql`, `fase1/calidad/02_integridad.sql` | B7 |
| `f474acd` | feat(fase1): agregar pruebas de calidad de categorias y negocio | `fase1/calidad/03_categorias.sql`, `fase1/calidad/04_negocio.sql` | B7 |
| `487ff2a` | feat(fase1): agregar prueba scd2 y diccionario de marts | `fase1/calidad/05_scd2.sql`, `fase1/docs/diccionario.md` | B5/B7 + doc |

> Nota: no se hizo `git push`. La guía personal `GUIA_Integrante02_Fase1_comercio_exterior.md` queda ignorada por `fase1/.gitignore`.

---

## 2. Qué se hizo (detalle)

### 2.1 Parte A — Ingesta adaptada a comercio_exterior

**`fase1/dags/ingesta.py`**
- `TABLAS` reemplazadas por las 9 de comercio exterior: `departamento, municipio, pais, aduana, producto_sac, empresa, tipo_cambio, declaracion, declaracion_linea`.
- Se agregó `LLAVE` por tabla: `tipo_cambio -> fecha`, el resto `-> id`.
- `preparar_raw(cur, tabla, cols, llave)`: la llave es parámetro; el `NOT NULL` y el `PRIMARY KEY (_lote_id, <llave>)` usan `sql.Identifier(llave)`.
- `validar(tabla, r, superior)` con reglas del dominio:
  - Llave nula/no positiva (respeta `fecha` para `tipo_cambio`).
  - Fechas de auditoría incoherentes **excluyendo `tipo_cambio`** (tiene ~50% con `actualizado_en < creado_en`, dato conocido).
  - `declaracion_linea`: `valor_fob_usd` nulo o <= 0; `peso_neto_kg` < 0 (el 0 no se rechaza, se trata en staging); `numero_linea` inválido.
  - `declaracion`: `fecha_aceptacion` nula o futura (comparada contra `superior.date()`), `tipo_operacion` no válido.
  - `tipo_cambio`: `tasa_referencia` fuera de rango `[5, 10]`.
- `ingerir()`: `ORDER BY actualizado_en, <llave>` y `ON CONFLICT (_lote_id, <llave>) DO NOTHING` usan `sql.Identifier`; soporta `tipo_cambio`.
- Docstring actualizado a `comercio_exterior`.

**`fase1/dags/fase1_pipeline.py`**
- `dag_id="fase1_pipeline_comercio_exterior"`, descripción y tags `comercio_exterior`.
- `retries=2`, `retry_delay`, `execution_timeout`, `catchup=False` se mantienen.
- Función/variable final renombrada a `dag_comercio_exterior`.

### 2.2 Parte B — Staging (B2)

**`fase1/transformacion/01_staging.sql`** (9 vistas, `CREATE SCHEMA IF NOT EXISTS staging`):
- Una vista por tabla (`stg_departamento`, `stg_municipio`, `stg_pais`, `stg_aduana`, `stg_producto_sac`, `stg_empresa`, `stg_tipo_cambio`, `stg_declaracion`, `stg_declaracion_linea`).
- Última versión por llave natural con `ROW_NUMBER() OVER (PARTITION BY <llave> ORDER BY actualizado_en DESC, _fecha_extraccion DESC, _lote_id DESC)`.
- Limpieza: `TRIM/INITCAP` en nombres/categorías; `pais.codigo_iso` en `UPPER`; `pais.acuerdo_comercial` solo `TRIM`.
- `medio_transporte` normalizado (quita acentos con `TRANSLATE`, mapea a `Marítimo/Terrestre/Aéreo/Desconocido`).
- `unidad` normalizada a `KG` (acepta `KG/KGS/KILOGRAMOS`).
- `NULLIF(peso_neto_kg, 0)` (0 = dato faltante, no se elimina).
- No se borran filas rechazadas (quedan en `control.cuarentena`).

### 2.3 Parte B — Modelo dimensional DDL (B3)

**`fase1/transformacion/02_marts_ddl.sql`** (`CREATE SCHEMA IF NOT EXISTS marts`):
- **Dimensiones:** `dim_fecha` (PK `fecha_sk` YYYYMMDD), `dim_geografia` (municipio+depto+región, tipo 1), `dim_pais` (**SCD2** por `acuerdo_comercial`), `dim_empresa` (**SCD2** por `tamano`), `dim_producto_sac` (tipo 1), `dim_capitulo_sac` (conformada), `dim_aduana` (tipo 1), `dim_medio_transporte` (tipo 1, incluye `Desconocido`).
- **Hechos:** `fact_operacion_comercio` (granularidad: 1 línea DUA; PK `linea_id`; FKs a todas las dims; degenerados `numero_dua/numero_linea/tipo_operacion/regimen/estado`; medidas `valor_fob_usd,flete_usd,seguro_usd,peso_neto_kg,tasa_cambio(no aditiva),valor_fob_gtq`; `actualizado_origen` para incremental), `fact_meta_exportacion` (mes × capítulo, UNIQUE(fecha_sk,capitulo_sk)), `fact_tipo_cambio` (1 día).
- Índices, `CHECK (vigente_hasta >= vigente_desde)` en SCD2, y `COMMENT ON TABLE/COLUMN` para el diccionario.

### 2.4 Parte B — Carga de dimensiones tipo 1 (B4)

**`fase1/transformacion/03_dimensiones.sql`** (idempotente):
- `dim_medio_transporte`: inserta miembro `Desconocido` con `transporte_sk = -1` (`OVERRIDING SYSTEM VALUE`).
- `dim_fecha`: `generate_series('2024-01-01','2027-12-31', 1 day)` con año/mes/nombre_mes/trimestre/día_semana/nombre_día; `ON CONFLICT DO NOTHING`.
- `dim_geografia`: `MERGE` desde `stg_municipio JOIN stg_departamento`.
- `dim_producto_sac`, `dim_aduana`, `dim_medio_transporte`: `MERGE` por llave natural (actualiza si cambia, inserta si no existe).
- `dim_capitulo_sac`: `MERGE` de capítulos distintos desde `stg_producto_sac`.

### 2.5 Parte B — SCD Tipo 2 (B5)

**`fase1/transformacion/04_scd2.sql`** (idempotente, 2 `MERGE` por dimensión):
- **`dim_empresa`** (atributo monitoreado `tamano`):
  1. Cierra versión actual cuando `tamano` cambia: `vigente_hasta = GREATEST(s.actualizado_en::date, d.vigente_desde)`, `es_actual=false`.
  2. Inserta nueva versión (o primera) con `vigente_desde = COALESCE(max(vigente_hasta) previa, DATE '2024-01-01')`, `vigente_hasta='9999-12-31'`, `es_actual=true`.
- **`dim_pais`** (atributo monitoreado `acuerdo_comercial`): mismo patrón.
- Política: primera versión desde `2024-01-01`; cambios desde `actualizado_en::date`; sin cambio => no crea versión; si cambia dos veces entre corridas solo se ve el último valor (limitación documentada).

### 2.6 Parte B — Hechos y metas (B6)

**`fase1/transformacion/05_hechos.sql`** (idempotente/incremental):
- `fact_tipo_cambio`: `MERGE` por `fecha_sk` (actualiza tasa/actualizado_en si cambió).
- `fact_operacion_comercio`: `MERGE` por `linea_id` con filtro incremental `GREATEST(l.actualizado_en, d.actualizado_en) > COALESCE(max(actualizado_origen), '-infinity')`.
  - Joins: `dim_empresa` y `dim_pais` por **vigencia SCD2** (`fecha_aceptacion >= vigente_desde AND < vigente_hasta`), geografía via `stg_empresa -> dim_geografia`, producto, aduana, medio_transporte.
  - Tasa: `LEFT JOIN LATERAL` a `stg_tipo_cambio` con última `fecha <= fecha_aceptacion`.
  - Calcula `valor_fob_gtq = round(valor_fob_usd * tasa_referencia, 2)`.
  - En `MATCHED` actualiza medidas/estado/dimensiones/origen; en `NOT MATCHED` inserta.

**`fase1/transformacion/06_metas.sql`** + **`fase1/datos/metas.csv`**:
- Crea `raw.metas` (aterrizaje del CSV) y `staging.stg_metas` (normaliza mes al primer día, capítulo con `INITCAP/TRIM`, última versión por mes×capítulo).
- `MERGE` a `marts.fact_meta_exportacion` por (fecha_sk, capitulo_sk) uniendo contra `dim_fecha` y `dim_capitulo_sac`.
- Se incluye `datos/metas.csv` de ejemplo (plantilla) con columnas `mes,capitulo,meta_fob_usd` (dic 2026-mar 2027, 3 capítulos). **El CSV definitivo lo debe entregar el Integrante 03**; este sirve para pruebas.

### 2.7 Parte B — Pruebas de calidad (B7)

Todas devuelven filas `(prueba, violaciones)`; **0 = OK**. El DAG (Integrante 01) debe fallar si alguna violación > 0.

- `fase1/calidad/01_dimensiones.sql`: SK duplicada, llave natural duplicada/nula, y >1 versión actual por llave (empresa/pais).
- `fase1/calidad/02_integridad.sql`: huérfanos fact -> cada dimensión (incluye metas y tipo_cambio).
- `fase1/calidad/03_categorias.sql`: dominios válidos (`tipo_operacion`, `estado`, `regimen`, `tamano`, `medio_transporte`, `tipo` aduana, `acuerdo_comercial` no vacío).
- `fase1/calidad/04_negocio.sql`: conciliación FOB y conteo staging vs fact, FOB no positivo, peso negativo, consistencia `valor_fob_gtq = round(valor_fob_usd*tasa_cambio,2)`.
- `fase1/calidad/05_scd2.sql`: sin traslapes de vigencia, `vigente_hasta >= vigente_desde`, una sola versión actual, versión actual con `vigente_hasta=9999-12-31`.

### 2.8 Documentación

- `fase1/docs/diccionario.md`: diccionario de tablas/columnas de marts (basado en el DDL/COMMENTs).

---

## 3. Cómo probarlo (detallado)

### 3.1 Prerrequisitos
- Docker + Docker Compose instalados.
- Puertos libres: `8080` (Airflow), `5434` (DW, según `.env.example`), y los del kit fuente.
- Estar en la rama `feature/fase1-modelado`.

```bash
cd /home/akmte/u/semi2/SS2_Grupo_13
git status   # limpio
```

### 3.2 Levantar la fuente (kit) — dominio comercio_exterior

```bash
cd fase1/ss2-fase1-kit
cp .env.example .env
# Editar .env: DOMINIO=comercio_exterior
grep DOMINIO .env
docker compose up -d
docker compose ps
```

Verificar que la fuente cargó el dominio:
```bash
docker compose exec fuente psql -U fuente -d fuente -c "\dt oltp.*"
docker compose exec fuente psql -U fuente -d fuente -c "SELECT count(*) FROM oltp.declaracion; SELECT count(*) FROM oltp.declaracion_linea; SELECT count(*) FROM oltp.tipo_cambio;"
```
Esperado (aprox): `declaracion` 8500, `declaracion_linea` ~19023, `tipo_cambio` 1065.

### 3.3 Levantar Airflow + DW (proyecto)

```bash
cd /home/akmte/u/semi2/SS2_Grupo_13/fase1
cp .env.example .env
```

Generar secretos y colocarlos en `fase1/.env`:
```bash
python3 -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"   # AIRFLOW_FERNET_KEY
python3 -c "import secrets; print(secrets.token_urlsafe(48))"   # AIRFLOW_JWT_SECRET
python3 -c "import secrets; print(secrets.token_urlsafe(48))"   # AIRFLOW_API_SECRET
```

Configura en `fase1/.env` (valores de ejemplo, ajusta a tu gusto):
- `AIRFLOW_FERNET_KEY`, `AIRFLOW_JWT_SECRET`, `AIRFLOW_API_SECRET` = valores generados
- `AIRFLOW_DB_PASSWORD`, `DW_PASSWORD`, `AIRFLOW_ADMIN_PASSWORD` = contraseñas no vacías
- `FUENTE_PASSWORD=fuente_ss2` (la del kit por defecto)

Levantar:
```bash
docker compose up -d
docker compose ps
```

> Si el DW ya tenía datos de retail de una corrida anterior, reinícialo limpio (esto borra el volumen del DW):
> ```bash
> docker compose down -v
> docker compose up -d
> ```

### 3.4 (A5) Probar la ingesta en Airflow

1. Abre Airflow: http://localhost:8080 (user/pass = `AIRFLOW_ADMIN_USER` / `AIRFLOW_ADMIN_PASSWORD` de tu `.env`).
2. Activa y dispara el DAG `fase1_pipeline_comercio_exterior`.
3. Espera a que termine en verde (tareas: `inicializar_esquemas` -> `extraccion_incremental` -> `verificar_ingesta`).

Verificar en el DW:
```bash
cd /home/akmte/u/semi2/SS2_Grupo_13/fase1
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT tabla, filas_extraidas, filas_cargadas, filas_rechazadas, estado
FROM control.bitacora_cargas
ORDER BY id_bitacora;"
```

**Esperado (primera carga, sin simulador):**
- `oltp.tipo_cambio`: 1065 extraídas, 1065 cargadas, 0 rechazadas (NO debe ir a cuarentena en bloque).
- `oltp.declaracion`: 8500 cargadas.
- `oltp.declaracion_linea`: ~19023 extraídas, ~18962 cargadas, ~61 rechazadas (FOB nulo/<=0).
- Las demás tablas cargadas completas.
- Todos en estado `EXITOSO`.

Segunda corrida (disparar de nuevo sin cambiar la fuente): debe dar **0 filas extraídas** en todas las tablas.

Ver cuarentena (debe contener solo los rechazos esperados de línea, p. ej. FOB nulo/<=0):
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT tabla, motivo, count(*) FROM control.cuarentena GROUP BY 1,2 ORDER BY 1,2;"
```

### 3.5 (B2-B6) Ejecutar transformación (manual, hasta que el 01 lo cablee al DAG)

Los SQL están montados en el contenedor de Airflow en `/opt/airflow/transformacion`. Puedes ejecutarlos con `psql` contra el DW en orden:

```bash
cd /home/akmte/u/semi2/SS2_Grupo_13/fase1
DW="docker compose exec -T dw-db psql -U dw -d datawarehouse -v ON_ERROR_STOP=1"

$DW -f /dev/stdin < transformacion/01_staging.sql
$DW -f /dev/stdin < transformacion/02_marts_ddl.sql
$DW -f /dev/stdin < transformacion/03_dimensiones.sql
$DW -f /dev/stdin < transformacion/04_scd2.sql
$DW -f /dev/stdin < transformacion/05_hechos.sql
```

> Alternativa (copiando al contenedor / usando la ruta montada si ejecutas dentro de airflow): los archivos están en `./transformacion` (montado). Lo importante es respetar el orden.

Cargar metas (opcional, para probar B6b): primero carga el CSV a `raw.metas` y luego ejecuta `06_metas.sql`.
```bash
# Cargar CSV de ejemplo a raw.metas
docker compose exec -T dw-db psql -U dw -d datawarehouse -c "TRUNCATE raw.metas;"
cat datos/metas.csv | docker compose exec -T dw-db psql -U dw -d datawarehouse -c "\copy raw.metas(mes,capitulo,meta_fob_usd) FROM STDIN WITH (FORMAT csv, HEADER true)"
# Ejecutar metas
$DW -f /dev/stdin < transformacion/06_metas.sql
```

Verificaciones rápidas de staging/dims/hechos:
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT 'stg_declaracion' t, count(*), count(DISTINCT declaracion_id) FROM staging.stg_declaracion
UNION ALL SELECT 'stg_declaracion_linea', count(*), count(DISTINCT linea_id) FROM staging.stg_declaracion_linea;"

docker compose exec dw-db psql -U dw -d datawarehouse -c "SELECT DISTINCT medio_transporte FROM staging.stg_declaracion ORDER BY 1;"

docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT count(*) AS fact_lineas FROM marts.fact_operacion_comercio;
SELECT count(*) AS dim_fecha FROM marts.dim_fecha;
SELECT count(*) AS dim_empresa FROM marts.dim_empresa;
SELECT count(*) AS dim_pais FROM marts.dim_pais;"
```
Esperado: conteos de staging coinciden (id = distinct id); `medio_transporte` solo 4 valores (`Aéreo, Desconocido, Marítimo, Terrestre`); `fact_operacion_comercio` ~18962 filas (líneas válidas).

### 3.6 (B7) Ejecutar pruebas de calidad

```bash
cd /home/akmte/u/semi2/SS2_Grupo_13/fase1
for f in calidad/01_dimensiones.sql calidad/02_integridad.sql calidad/03_categorias.sql calidad/04_negocio.sql calidad/05_scd2.sql; do
  echo "===== $f ====="
  docker compose exec -T dw-db psql -U dw -d datawarehouse -f /dev/stdin < "$f"
done
```

**Criterio:** todas las filas deben reportar `violaciones = 0`.

Prueba de que "la prueba detecta" (B7): insertar un huérfano a propósito y confirmar que falla, luego revertir:
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "BEGIN;
INSERT INTO marts.fact_operacion_comercio(linea_id,fecha_sk,geografia_sk,pais_sk,empresa_sk,producto_sk,aduana_sk,transporte_sk,numero_dua,numero_linea,tipo_operacion,regimen,estado,valor_fob_usd,actualizado_origen)
VALUES (-999,19000101,1,1,-999999,1,1,1,'X',1,'Exportación','Definitivo','Aceptada',1,now());
SELECT * FROM (
  SELECT 'fact -> dim_empresa' prueba, count(*) violaciones FROM marts.fact_operacion_comercio f LEFT JOIN marts.dim_empresa d USING (empresa_sk) WHERE d.empresa_sk IS NULL
) q;
ROLLBACK;"
```
Debe mostrar `violaciones > 0` dentro de la transacción (y el `ROLLBACK` deja todo limpio).

### 3.7 (C) Simulador + evidencia SCD2

1. Con la carga histórica ya hecha (3.4/3.5), ejecuta una ráfaga del simulador sobre la fuente:
```bash
cd /home/akmte/u/semi2/SS2_Grupo_13/fase1/ss2-fase1-kit
docker compose exec fuente psql -U fuente -d fuente -c "CALL sim.simular(100);"
```
2. Dispara el DAG de ingesta otra vez (Airflow UI) para capturar los cambios.
3. Re-ejecuta la transformación en orden (`01` a `05`) sobre el DW.
4. Repite pasos 1-3 varias veces (las `empresa` pueden cambiar varias veces; `pais` solo cambia 1 vez y solo los que tenían `Ninguno`).

Evidencia de SCD2 (>= 5 entidades con 2+ versiones en total entre empresa y pais):
```bash
cd /home/akmte/u/semi2/SS2_Grupo_13/fase1
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT 'empresa' AS dim, empresa_id AS id_natural, count(*) AS versiones
FROM marts.dim_empresa GROUP BY 1,2 HAVING count(*) >= 2
UNION ALL
SELECT 'pais', pais_id, count(*)
FROM marts.dim_pais GROUP BY 1,2 HAVING count(*) >= 2
ORDER BY 1,3 DESC;"
```

Ejemplo de hecho apuntando a versión antigua (SCD2):
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT f.linea_id, f.numero_dua, d.fecha AS fecha_aceptacion,
       e.empresa_id, e.tamano, e.vigente_desde, e.vigente_hasta, e.es_actual
FROM marts.fact_operacion_comercio f
JOIN marts.dim_fecha d ON d.fecha_sk = f.fecha_sk
JOIN marts.dim_empresa e ON e.empresa_sk = f.empresa_sk
WHERE e.es_actual = false
LIMIT 10;"
```

Conciliación (debe cuadrar):
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT (SELECT sum(l.valor_fob_usd)
        FROM staging.stg_declaracion_linea l
        JOIN staging.stg_declaracion d ON d.declaracion_id = l.declaracion_id) AS staging_fob,
       (SELECT sum(valor_fob_usd) FROM marts.fact_operacion_comercio) AS fact_fob,
       (SELECT count(*) FROM staging.stg_declaracion_linea) AS staging_lineas,
       (SELECT count(*) FROM marts.fact_operacion_comercio) AS fact_lineas;"
```

---

## 4. Orden de ejecución (para cablear en Airflow — B8, pendiente Integrante 01)

```
transformacion/01_staging.sql
transformacion/02_marts_ddl.sql
transformacion/03_dimensiones.sql
transformacion/04_scd2.sql
transformacion/05_hechos.sql
transformacion/06_metas.sql
calidad/01_dimensiones.sql ... calidad/05_scd2.sql  (falla si alguna violación > 0)
```

- Los volúmenes `./transformacion` y `./calidad` ya están montados en el compose.
- El 01 debe agregar tareas `SQLExecuteQueryOperator` (una por script) dependientes de `verificar_ingesta`, y una tarea final de calidad que haga fallar el DAG ante violaciones.

---

## 5. Pendientes / notas

- **A5 (prueba real):** ejecutar la ingesta end-to-end en Docker (requiere levantar kit + proyecto). Los scripts fueron validados con `py_compile` pero no se corrió contra el motor.
- **A6 (borrados):** definido como decisión de ADR — los borrados de DUA no se propagan en Fase 1 (la marca de agua no los ve); se resolvería con CDC en Fase 2. Documentar en el ADR del equipo.
- **A7 (dlt, variante 2):** no implementado. Requiere coordinar con Integrante 01 (API Banco Mundial, `raw_api`, dependencia `dlt[postgres]` en imagen Airflow, tarea en DAG).
- **B1:** `docs/modelo.pdf` (diagrama dimensional / matriz de bus) pendiente de dibujar (draw.io).
- **`datos/metas.csv`:** se incluye plantilla de ejemplo; el CSV oficial debe venir del Integrante 03 (mismas columnas `mes,capitulo,meta_fob_usd`, mes = día 1).
- **B8 (cableado DAG):** falta que el Integrante 01 agregue las tareas de transformación/calidad al DAG.
- **Calidad 04 (conciliación) y borrados:** si se borran DUAs en fuente, el hecho puede conservarlas y la conciliación contra staging no lo detecta (ambos leen datos que no retroceden); ver nota A6.
- **`dim_medio_transporte` sk=-1:** miembro desconocido insertado con `OVERRIDING SYSTEM VALUE`; el mapeo en staging ya envía valores desconocidos a `'Desconocido'`.
- No se modificó nada de `practica1/`. No se subieron `.env`.

---

## 6. Actualización (lo que se resolvió después)

Commits adicionales (locales, sin push):

- `bbb4e8e` `feat(fase1): ejecutar transformacion y calidad desde el dag` — cablea B8: tareas `ejecutar_transformacion` (01-06 en orden) y `ejecutar_calidad` (falla si violaciones > 0) dentro del DAG.
- `bf6a2dc` `feat(fase1): cargar metas csv antes de transformacion` — task `cargar_metas` lee `datos/metas.csv` y carga `raw.metas` antes de transformar.
- `a494205` `fix(fase1): alinear capitulos de metas con catalogo sac` — corrige nombres de capítulo en la plantilla para que coincidan con `producto_sac`.
- `7f7193d` `feat(fase1): agregar pipeline dlt de indicadores banco mundial` — `dags/dlt_banco_mundial.py` (WB GTM -> `raw_api.indicadores_gt`) y variables compose para dlt.
- `bbb011f` `feat(fase1): integrar carga dlt banco mundial en el dag` — task `cargar_api_banco_mundial` en el DAG.
- `d7710f1` `feat(fase1): agregar consulta de cruce dlt con comercio exterior` — `analisis/consulta_dlt_banco_mundial.sql`.
- `38c808f` `docs(fase1): agregar guia reproducible paso a paso integrante 2` — guía completa reproducible.
- `d07832a` `feat(fase1): registrar carga dlt en bitacora` — registra la carga dlt en `control.bitacora_cargas`.
- `6a3645e` `docs(fase1): agregar adr de borrados y base de modelo dimensional` — ADR-0001 y especificación para construir `modelo.pdf`.

### Estado real ahora

**Resuelto por mí en repo/código:**
- A1-A4, A2: ingesta + DAG adaptados a comercio_exterior.
- B2-B7: staging, DDL marts, dims, SCD2, hechos, metas, 5 pruebas de calidad.
- B8 (cableado DAG): transformación + calidad se ejecutan desde el DAG (y fallan ante violaciones).
- Metas: carga automática desde `datos/metas.csv` (plantilla alineada a SAC).
- Variante 2 (dlt): código de pipeline + tarea en DAG + consulta de cruce + dependencia compose (`_PIP_ADDITIONAL_REQUIREMENTS=dlt[postgres]`).
- Docs: diccionario, avance, guía reproducible, ADR borrados, spec de modelo.

**Requiere tu intervención (no lo puedo cerrar yo):**
1. Ejecutar end-to-end con Docker (levantar kit + proyecto, disparar DAG, capturar evidencia de bitácora/conteos/calidad).
2. Confirmar 2ª corrida = 0 filas extraídas.
3. Simular (`CALL sim.simular(100);`) + re-correr DAG varias veces y capturar evidencia SCD2 (>=5 entidades con 2+ versiones).
4. Confirmar que la tarea dlt cargue `raw_api.indicadores_gt` (necesita internet en contenedor + paquete dlt instalado al recrear contenedores). Si no carga, ver guía reproducible sección 7.
5. Crear `docs/modelo.pdf` en draw.io usando `docs/modelo_dimensional.md` como especificación.
6. Reemplazar `datos/metas.csv` con el CSV oficial del Integrante 03 (mismas columnas).
7. Revisar/confirmar ADR-0001 con el equipo (decisión de borrados).
8. Revisar cambios, hacer push y abrir PR (no hice push).

La guía operativa completa y reproducible está en: `fase1/docs/GUIA_REPRODUCIBLE_INTEGRANTE2.md`.
