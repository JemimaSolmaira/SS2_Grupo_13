# Guía reproducible (paso a paso) — Integrante 2 (comercio_exterior)

Esta guía documenta **qué ya dejé resuelto en el repo** y **qué te toca hacer a ti** para completar la Fase 1 por tu cuenta en el futuro (o repetirla). Está pensada para ejecutarse en orden.

> Todo lo de esta guía asume: dominio `comercio_exterior`, ruta A (PostgreSQL + Airflow), variante 2 (dlt), rama de trabajo `feature/fase1-modelado`.

---

## 0. Lo que yo ya resolví (commits locales, sin push)

- **Ingesta adaptada** a comercio_exterior: `fase1/dags/ingesta.py` (TABLAS/LLAVE, validación por dominio, `tipo_cambio` por `fecha`, `ON CONFLICT/ORDER BY` por llave).
- **DAG renombrado** y extendido: `fase1/dags/fase1_pipeline.py` (`fase1_pipeline_comercio_exterior`) ahora ejecuta: init esquemas -> extracción incremental -> verificación -> carga metas CSV -> carga dlt (Banco Mundial) -> transformación (01-06) -> calidad (01-05). Falla si una prueba de calidad devuelve violaciones > 0.
- **Transformación SQL completa** (B2-B6): `fase1/transformacion/01_staging.sql` … `06_metas.sql`.
- **Calidad SQL completa** (B7): `fase1/calidad/01_dimensiones.sql` … `05_scd2.sql`.
- **Metas**: `fase1/datos/metas.csv` (plantilla alineada a capítulos SAC reales) + carga automática en el DAG (task `cargar_metas`).
- **Variante 2 (dlt) base**: `fase1/dags/dlt_banco_mundial.py` (indicadores WB GTM -> `raw_api.indicadores_gt`) + task en DAG + consulta de cruce `fase1/analisis/consulta_dlt_banco_mundial.sql`.
- **Docker compose**: `fase1/docker-compose.yml` pasa `DW_*` y `_PIP_ADDITIONAL_REQUIREMENTS` (default `dlt[postgres]`) a los contenedores Airflow.
- **Docs**: `fase1/docs/diccionario.md`, `fase1/docs/avance_integrante2.md`, y esta guía.
- **Git**: la guía personal está ignorada (`fase1/.gitignore`).

### Lo que NO pude resolver yo (requiere tu intervención)
- Ejecutar Docker end-to-end y capturar evidencia real (conteos, 2ª corrida en 0, SCD2 con >=5 entidades con 2+ versiones).
- Levantar/confirmar la fuente con `DOMINIO=comercio_exterior` y credenciales reales.
- `docs/modelo.pdf` (diagrama/matriz de bus) — requiere dibujo (draw.io) y validación tuya.
- Reemplazar `datos/metas.csv` por el oficial del Integrante 03 (yo dejé plantilla).
- Confirmar que la carga dlt funcione en tu red (necesita internet desde el contenedor) y ajustar si el entorno no tiene salida.
- Decisión/documentación ADR de borrados (A6) y coordinación final con Integrante 01.
- Push/PR/revisión (no hice push).

---

## 1. Prerrequisitos (tu máquina)

- Docker y Docker Compose plugin (`docker compose version`).
- Puertos libres: 8080 (Airflow), 5434 (DW, host), 5433 (fuente kit, host).
- Repo clonado y en la rama correcta.

```bash
git clone https://github.com/JemimaSolmaira/SS2_Grupo_13.git   # si aplica
cd SS2_Grupo_13
git switch feature/fase1-modelado
git status
```

---

## 2. Levantar la FUENTE (kit, comercio_exterior)

```bash
cd fase1/ss2-fase1-kit
cp .env.example .env
```

Edita `fase1/ss2-fase1-kit/.env` y deja:
```env
DOMINIO=comercio_exterior
FUENTE_USUARIO=fuente
FUENTE_CLAVE=fuente_ss2
FUENTE_PUERTO=5433
```

Levanta:
```bash
docker compose up -d
docker compose ps
```

Verifica dominio/carga:
```bash
docker compose exec fuente psql -U fuente -d fuente -c "\dt oltp.*"
docker compose exec fuente psql -U fuente -d fuente -c "SELECT count(*) FROM oltp.declaracion;"
docker compose exec fuente psql -U fuente -d fuente -c "SELECT count(*) FROM oltp.declaracion_linea;"
docker compose exec fuente psql -U fuente -d fuente -c "SELECT count(*) FROM oltp.tipo_cambio;"
```
Esperado aprox: declaracion 8500, declaracion_linea 19023, tipo_cambio 1065.

> La fuente y el proyecto comparten la red externa `ss2_red` (el kit la crea como `ss2_red`).

---

## 3. Configurar y levantar el PROYECTO (Airflow + DW)

```bash
cd /ruta/a/SS2_Grupo_13/fase1
cp .env.example .env
```

Genera secretos (pega los valores en `fase1/.env`):
```bash
python3 -c "from cryptography.fernet import Fernet; print('AIRFLOW_FERNET_KEY=' + Fernet.generate_key().decode())"
python3 -c "import secrets; print('AIRFLOW_JWT_SECRET=' + secrets.token_urlsafe(48))"
python3 -c "import secrets; print('AIRFLOW_API_SECRET=' + secrets.token_urlsafe(48))"
```

Deja en `fase1/.env` (ejemplo; usa tus propias contraseñas):
```env
AIRFLOW_IMAGE_NAME=apache/airflow:3.1.3
AIRFLOW_UID=50000
AIRFLOW_PORT=8080
AIRFLOW_FERNET_KEY=<generado>
AIRFLOW_JWT_SECRET=<generado>
AIRFLOW_API_SECRET=<generado>

AIRFLOW_DB_USER=airflow
AIRFLOW_DB_PASSWORD=airflow_ss2
AIRFLOW_DB_NAME=airflow

AIRFLOW_ADMIN_USER=admin
AIRFLOW_ADMIN_PASSWORD=admin_ss2

DW_USER=dw
DW_PASSWORD=dw_ss2
DW_DATABASE=datawarehouse
DW_PORT=5434

FUENTE_HOST=fuente
FUENTE_PORT=5432
FUENTE_DATABASE=fuente
FUENTE_USER=fuente
FUENTE_PASSWORD=fuente_ss2
```

Levanta:
```bash
docker compose up -d
docker compose ps
```

Si el DW ya tenía datos de retail (corridas anteriores) y quieres empezar limpio:
```bash
docker compose down -v
docker compose up -d
```
(Advertencia: `-v` borra volúmenes del proyecto, incluye el DW.)

Logs útiles:
```bash
docker compose logs -f airflow-init
docker compose logs -f airflow-scheduler
```

---

## 4. Correr el DAG (ingesta + transformación + calidad)

1. Abre http://localhost:8080 e inicia sesión (admin / la clave de tu `.env`).
2. Busca `fase1_pipeline_comercio_exterior`.
3. Actívalo (unpause) y ejecútalo (Trigger DAG).

Orden de tareas esperado:
`inicializar_esquemas -> extraccion_incremental -> verificar_ingesta -> cargar_metas -> cargar_api_banco_mundial -> ejecutar_transformacion -> ejecutar_calidad`

Notas:
- `cargar_api_banco_mundial` (dlt) puede quedar en OMITIDO si no hay internet o falla el paquete; el DAG está hecho para no tumbarse por eso (pero para la variante 2 debes lograr que cargue).
- `ejecutar_calidad` falla el DAG si cualquier prueba devuelve `violaciones > 0`.

---

## 5. Verificaciones obligatorias (evidencia)

### 5.1 Bitácora de ingesta (A5)
```bash
cd /ruta/a/SS2_Grupo_13/fase1
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT tabla, filas_extraidas, filas_cargadas, filas_rechazadas, estado
FROM control.bitacora_cargas
ORDER BY id_bitacora;"
```
Esperado 1a corrida (sin simulador): `tipo_cambio` ~1065 cargadas / 0 rechazadas; `declaracion` 8500; `declaracion_linea` ~18962 cargadas / ~61 rechazadas (FOB nulo o <=0). Todo `EXITOSO`.

### 5.2 Segunda corrida = 0 extraídas
Dispara el DAG otra vez (sin tocar la fuente) y verifica:
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT lote, tabla, filas_extraidas, filas_cargadas, estado
FROM control.bitacora_cargas
ORDER BY id_bitacora DESC LIMIT 20;"
```
Las tablas del último lote deben mostrar `filas_extraidas = 0`.

### 5.3 Cuarentena (esperada, no masiva en tipo_cambio)
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT tabla, motivo, count(*) FROM control.cuarentena GROUP BY 1,2 ORDER BY 1,2;"
```

### 5.4 Staging / marts
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT 'stg_declaracion' t, count(*), count(DISTINCT declaracion_id) FROM staging.stg_declaracion
UNION ALL SELECT 'stg_declaracion_linea', count(*), count(DISTINCT linea_id) FROM staging.stg_declaracion_linea;"
docker compose exec dw-db psql -U dw -d datawarehouse -c "SELECT DISTINCT medio_transporte FROM staging.stg_declaracion ORDER BY 1;"
docker compose exec dw-db psql -U dw -d datawarehouse -c "SELECT count(*) FROM marts.fact_operacion_comercio;"
```

### 5.5 Calidad (todas en 0)
```bash
for f in calidad/01_dimensiones.sql calidad/02_integridad.sql calidad/03_categorias.sql calidad/04_negocio.sql calidad/05_scd2.sql; do
  echo "===== $f ====="
  docker compose exec -T dw-db psql -U dw -d datawarehouse -f /dev/stdin < "$f"
done
```

### 5.6 Prueba de que la prueba detecta (evidencia de defensa)
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "BEGIN;
INSERT INTO marts.fact_operacion_comercio(linea_id,fecha_sk,geografia_sk,pais_sk,empresa_sk,producto_sk,aduana_sk,transporte_sk,numero_dua,numero_linea,tipo_operacion,regimen,estado,valor_fob_usd,actualizado_origen)
VALUES (-999,20240101,(SELECT min(geografia_sk) FROM marts.dim_geografia),(SELECT min(pais_sk) FROM marts.dim_pais),-999999,(SELECT min(producto_sk) FROM marts.dim_producto_sac),(SELECT min(aduana_sk) FROM marts.dim_aduana),(SELECT min(transporte_sk) FROM marts.dim_medio_transporte),'X',1,'Exportación','Definitivo','Aceptada',1,now());
SELECT 'fact -> dim_empresa' prueba, count(*) violaciones FROM marts.fact_operacion_comercio f LEFT JOIN marts.dim_empresa d USING (empresa_sk) WHERE d.empresa_sk IS NULL;
ROLLBACK;"
```
Debe dar `violaciones > 0` (luego ROLLBACK).

### 5.7 SCD2 (>= 5 entidades con 2+ versiones) — requiere simulador
Primero carga histórica (ya hecha). Luego:
```bash
cd /ruta/a/SS2_Grupo_13/fase1/ss2-fase1-kit
docker compose exec fuente psql -U fuente -d fuente -c "CALL sim.simular(100);"
```
Dispara el DAG de nuevo. Repite simulador + DAG varias veces (empresas cambian varias veces; paises con `Ninguno` cambian una vez).

Evidencia:
```bash
cd /ruta/a/SS2_Grupo_13/fase1
docker compose exec dw-db psql -U dw -d datawarehouse -c "
SELECT 'empresa' AS dim, empresa_id AS id_natural, count(*) AS versiones
FROM marts.dim_empresa GROUP BY 1,2 HAVING count(*) >= 2
UNION ALL
SELECT 'pais', pais_id, count(*)
FROM marts.dim_pais GROUP BY 1,2 HAVING count(*) >= 2
ORDER BY 1,3 DESC;"
```
Debes poder mostrar >= 5 entidades en total con 2+ versiones.

Hecho apuntando a versión antigua (SCD2):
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

### 5.8 Variante 2 (dlt) cargada + consulta de cruce
Verifica tabla raw_api:
```bash
docker compose exec dw-db psql -U dw -d datawarehouse -c "\dt raw_api.*"
docker compose exec dw-db psql -U dw -d datawarehouse -c "SELECT indicador, indicador_nombre, anio, valor FROM raw_api.indicadores_gt ORDER BY indicador, anio LIMIT 20;"
```

Ejecuta la consulta de cruce:
```bash
docker compose exec -T dw-db psql -U dw -d datawarehouse -f /dev/stdin < analisis/consulta_dlt_banco_mundial.sql
```

Si `raw_api` no existe: revisa logs de la tarea `cargar_api_banco_mundial` en Airflow (probable falta de internet o paquete dlt). Ver sección 7.

---

## 6. Cómo repetirlo / hacerlo desde cero en el futuro

1. **Definir dominio y llaves**: lista tablas, marca la llave natural por tabla (ojo tablas cuya PK no es `id`, como `tipo_cambio(fecha)`).
2. **Adaptar ingesta** (`dags/ingesta.py`): `TABLAS`, `LLAVE`, `validar()` con reglas del dominio (no rechazar masivamente por datos reales sucios: documenta la excepción), y usar `sql.Identifier` para llave en PK/ORDER BY/ON CONFLICT.
3. **Adaptar DAG** (`dags/fase1_pipeline.py`): `dag_id/tags`, y encadenar tareas: init -> ingesta -> verificación -> (metas/API) -> transformación -> calidad.
4. **Staging** (`transformacion/01_staging.sql`): una vista por tabla, `ROW_NUMBER()` por llave natural para quedarte con la última versión; normaliza valores (TRIM/INITCAP/mapeos), no borres rechazados.
5. **DDL marts** (`02_marts_ddl.sql`): define granularidad, dims (tipo 1 / SCD2), hechos, FKs, medidas (aditivas/no aditivas), `COMMENT ON`.
6. **Dims tipo 1** (`03_dimensiones.sql`): `MERGE` por llave natural; `dim_fecha` con `generate_series`.
7. **SCD2** (`04_scd2.sql`): dos `MERGE` por dimensión (cerrar vigente si cambia atributo, insertar nueva versión). Define política de fechas y documéntala.
8. **Hechos** (`05_hechos.sql`): `MERGE` incremental por llave de evento; joins a dims (SCD2 por vigencia); medidas derivadas.
9. **Metas** (`06_metas.sql`): tabla raw + staging + MERGE a fact por grano de meta.
10. **Calidad** (`calidad/0x_*.sql`): cada query devuelve `(prueba, violaciones)`. Incluye llaves duplicadas/nulas, FKs huérfanas, dominios, conciliación negocio, SCD2 sin traslapes.
11. **Cargar y probar**: 1a corrida completa, 2a corrida = 0 extraídas, calidad en 0, simulador para evidencia SCD2.
12. **Variante (dlt)**: recurso `@dlt.resource` con `primary_key` + `write_disposition="merge"`, destino postgres schema `raw_api`; agregar tarea al DAG y una consulta SQL de cruce.
13. **Evidencia**: guarda capturas/queries (bitácora, SCD2, conciliación, calidad, cruce dlt).

---

## 7. Problemas comunes y solución

- **`tipo_cambio` se va masivo a cuarentena**: la regla de fechas incoherentes lo atrapa. Debe excluirse para `tipo_cambio` (ya está en `ingesta.py`).
- **`tipo_cambio` falla por PK**: su llave es `fecha`, no `id` (ya soportado con `LLAVE`).
- **Segunda corrida trae filas otra vez**: revisa que el lote terminó `EXITOSO` y que la marca de agua avanzó (`control.marca_agua`).
- **Error de conexión fuente/DW en Airflow**: revisa `AIRFLOW_CONN_*` en compose y que la red `ss2_red` exista (la crea el kit). Asegúrate de levantar el kit primero.
- **DW con datos viejos de retail**: `docker compose down -v` en `fase1/` (borra DW) y vuelve a levantar.
- **`dlt` no se instala / tarea dlt OMITIDA**: `_PIP_ADDITIONAL_REQUIREMENTS=dlt[postgres]` está en compose; el contenedor necesita internet al iniciar para instalarlo. Si no hay internet, instala la imagen custom o ejecuta el pipeline dlt desde tu máquina local apuntando al DW (puerto 5434).
- **Metas no cuadran al cruzar**: los nombres de `capitulo` en `datos/metas.csv` deben coincidir con `staging.stg_producto_sac.capitulo` (normalizados). Ajusta el CSV.
- **Calidad falla por conciliación tras borrar DUAs**: los DELETE en fuente no se propagan (watermark). Es una limitación conocida; documéntala (A6).
- **SCD2 no genera versiones**: hay que simular cambios (`CALL sim.simular(100);`) y volver a correr el DAG; `pais` solo cambia una vez por país (y solo los que tenían `Ninguno`).

---

## 8. Checklist final (rúbrica / entrega)

- [ ] `TABLAS`/`validar()`/`LLAVE`/DAG son de comercio_exterior.
- [ ] `tipo_cambio` carga completa (~1065) y sin cuarentena en bloque.
- [ ] Segunda corrida sin cambios: 0 filas extraídas.
- [ ] Staging, marts, dims, SCD2, hechos y metas corren de principio a fin desde Airflow.
- [ ] Las 5 pruebas de calidad detienen el flujo con un dato corrupto y pasan en limpio.
- [ ] >= 5 entidades con 2+ versiones (SCD2) con evidencia.
- [ ] `docs/modelo.pdf`, `docs/diccionario.md` y `datos/metas.csv` listos.
- [ ] Variante 2 (dlt) cargada y consulta que cruza con comercio exterior.
- [ ] Sin credenciales en el repo; `.env.example` completo.
- [ ] Commits tuyos verificables y PR integrado antes del corte.

---

## 9. Archivos clave (mapa rápido)

- DAG/ingesta: `fase1/dags/fase1_pipeline.py`, `fase1/dags/ingesta.py`, `fase1/dags/dlt_banco_mundial.py`
- SQL control/raw: `fase1/sql/01_control.sql`, `fase1/sql/02_raw.sql`
- Transformación: `fase1/transformacion/01_staging.sql` ... `06_metas.sql`
- Calidad: `fase1/calidad/01_dimensiones.sql` ... `05_scd2.sql`
- Datos: `fase1/datos/metas.csv`
- Consulta dlt: `fase1/analisis/consulta_dlt_banco_mundial.sql`
- Docs: `fase1/docs/diccionario.md`, `fase1/docs/avance_integrante2.md`, `fase1/docs/GUIA_REPRODUCIBLE_INTEGRANTE2.md`
- Compose: `fase1/docker-compose.yml` (proyecto), `fase1/ss2-fase1-kit/docker-compose.yml` (fuente)
