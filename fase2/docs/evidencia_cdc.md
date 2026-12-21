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

 
## 8. Trazabilidad de un registro controlado (insert, update, delete)
 
Se usa una DUA creada para la prueba, con `numero_dua = 'EVID-0001'`, para seguirla de la fuente hasta gold.
 
### 8.1 Insert en la fuente
 
```bash
docker exec ss2_fuente psql -U fuente -d fuente -c "
INSERT INTO oltp.declaracion (numero_dua, fecha_aceptacion, tipo_operacion, empresa_id, aduana_id, pais_id, regimen, medio_transporte, estado)
SELECT 'EVID-0001', current_date, tipo_operacion, empresa_id, aduana_id, pais_id, regimen, medio_transporte, estado
FROM oltp.declaracion WHERE tipo_operacion ILIKE 'Export%' ORDER BY id DESC LIMIT 1 RETURNING id;"
```
 
Con el `id` devuelto (`9259`), se crea su línea:
 
```bash
docker exec ss2_fuente psql -U fuente -d fuente -c "
INSERT INTO oltp.declaracion_linea (declaracion_id, numero_linea, producto_id, peso_neto_kg, unidad, valor_fob_usd, flete_usd, seguro_usd)
SELECT 9259, 1, producto_id, peso_neto_kg, unidad, 1000.00, flete_usd, seguro_usd
FROM oltp.declaracion_linea ORDER BY id DESC LIMIT 1;"
```
 
![08a. Insert en la fuente](evidencias/08a-insert-fuente.png)
 
Tras ejecutar el DAG `fase2_cdc_pipeline` (que dispara el Job), se consulta cada capa.
 
**Bronze** (el evento `c` con su posición en Kafka):
 
```sql
SELECT op, llave, lsn, topic, partition, offset, lote, archivo, ts_origen
FROM ss2_grupo13.bronze.cdc_eventos
WHERE tabla = 'declaracion' AND llave LIKE '%9259%' ORDER BY lsn;
```
 
**Silver** (estado actual):
 
```sql
SELECT id, numero_dua, is_deleted, _op, _lsn, _offset
FROM ss2_grupo13.silver.declaracion WHERE id = 9259;
```
 
**Gold** (el FOB aparece en el día y el mes):
 
```sql
SELECT * FROM ss2_grupo13.gold.comercio_diario WHERE fecha = current_date();
```
  ![alt text](image.png)
  ![alt text](image-1.png)
  ![alt text](image-2.png)
![08b. Insert en bronze, silver y gold](evidencias/08b-insert-capas.png)
 
### 8.2 Update (rectificación de FOB)
 
```bash
docker exec ss2_fuente psql -U fuente -d fuente -c "UPDATE oltp.declaracion_linea SET valor_fob_usd = 1500.00 WHERE declaracion_id = 9259;"
```
 
Se verifica el evento `u` con `before` y `after` en bronze, el valor nuevo en silver y su efecto en `gold.cambios_dua`:
 
```sql
SELECT op, before, after FROM ss2_grupo13.bronze.cdc_eventos
WHERE tabla = 'declaracion_linea' AND op = 'u' ORDER BY lsn DESC LIMIT 1;
 
SELECT * FROM ss2_grupo13.gold.cambios_dua ORDER BY fecha_evento DESC LIMIT 3;
```
 
Resultado esperado: `fob_rectificado_neto_usd` aumenta en 500.00 y `rectificaciones` en 1.
![alt text](image-4.png)
![alt text](image-3.png)
![08c. Update y su efecto en gold](evidencias/08c-update.png)
 
### 8.3 Delete
 
```bash
docker exec ss2_fuente psql -U fuente -d fuente -c "DELETE FROM oltp.declaracion WHERE id = 9259;"
```
 
```sql
-- El evento d permanece en bronze
SELECT op, before, after FROM ss2_grupo13.bronze.cdc_eventos
WHERE tabla = 'declaracion' AND op = 'd' AND llave LIKE '%9259%';
 
-- Silver conserva la fila con baja lógica; sus líneas también quedan inactivas
SELECT d.id, d.is_deleted, sum(CASE WHEN NOT l.is_deleted THEN 1 ELSE 0 END) AS lineas_activas
FROM ss2_grupo13.silver.declaracion d
LEFT JOIN ss2_grupo13.silver.declaracion_linea l ON l.declaracion_id = d.id
WHERE d.id = 9259 GROUP BY d.id, d.is_deleted;
 
-- Gold: el FOB del día baja y la anulación se cuenta una vez
SELECT * FROM ss2_grupo13.gold.cambios_dua ORDER BY fecha_evento DESC LIMIT 3;
```
 
Resultado esperado: `is_deleted = true`, `lineas_activas = 0` y `dua_anuladas` aumenta en 1 (sin contar las líneas en cascada).
![alt text](image-8.png)
 ![alt text](image-5.png)
 ![alt text](image-6.png)
 ![alt text](image-7.png)
![08d. Delete en las capas](evidencias/08d-delete.png)
 
## 9. Prueba: dos actualizaciones de empresa en un lote
 
Dos cambios consecutivos de `tamano` antes de ejecutar el pipeline:
 
```bash
docker exec ss2_fuente psql -U fuente -d fuente -c "UPDATE oltp.empresa SET tamano = 'Grande' WHERE id = 3;"
docker exec ss2_fuente psql -U fuente -d fuente -c "UPDATE oltp.empresa SET tamano = 'Pequeña' WHERE id = 3;"
```
 
```sql
SELECT empresa_id, tamano, vigente_desde, vigente_hasta, es_actual, es_baseline
FROM ss2_grupo13.silver.empresa_historia WHERE empresa_id = 3 ORDER BY vigente_desde;
```
 
Resultado esperado: dos versiones nuevas con vigencias contiguas, sin traslapes, y una sola versión actual. Los cambios del mismo día se distinguen porque la vigencia usa el timestamp de origen, no solo la fecha.
 
![09. Historia con dos cambios en un lote](evidencias/09-dos-updates-empresa.png)
 
## 10. Prueba: lote repetido idéntico
 
Se vuelve a ejecutar el Job (Run now) sin cambios en la fuente.
 
```sql
SELECT 'bronze' AS capa, count(*) FROM ss2_grupo13.bronze.cdc_eventos
UNION ALL SELECT 'silver.declaracion', count(*) FROM ss2_grupo13.silver.declaracion
UNION ALL SELECT 'gold.comercio_mensual', count(*) FROM ss2_grupo13.gold.comercio_mensual;
```
 
Resultado esperado: los conteos son idénticos antes y después de la segunda corrida. Bronze no inserta de nuevo porque la identidad física es `topic + partition + offset`.
 
![10. Conteos antes y después del reproceso](evidencias/10-lote-repetido.png)
 
## 11. Prueba: actualización antigua después de un borrado
 
Se comprueba que el MERGE de silver no revive una fila borrada. La prueba se hace en una tabla de ensayo para no alterar silver:
 
```sql
CREATE OR REPLACE TABLE ss2_grupo13.silver._prueba_merge AS
SELECT * FROM ss2_grupo13.silver.declaracion WHERE is_deleted LIMIT 1;
 
CREATE OR REPLACE TEMP VIEW src AS
SELECT id, numero_dua, fecha_aceptacion, tipo_operacion, empresa_id, aduana_id,
       pais_id, regimen, medio_transporte, estado, creado_en, actualizado_en,
       false AS is_deleted, 'u' AS _op, _es_snapshot, _lsn - 1000 AS _lsn,
       _offset, _partition, _ts_origen, _lote
FROM ss2_grupo13.silver._prueba_merge;
 
MERGE INTO ss2_grupo13.silver._prueba_merge t USING src s ON t.id = s.id
WHEN MATCHED AND (coalesce(s._lsn,-1) > coalesce(t._lsn,-1) OR
     (coalesce(s._lsn,-1) = coalesce(t._lsn,-1) AND s._offset > t._offset))
THEN UPDATE SET *;
 
SELECT id, is_deleted, _op, _lsn FROM ss2_grupo13.silver._prueba_merge;  -- debe seguir is_deleted = true
DROP TABLE ss2_grupo13.silver._prueba_merge;
```
 
Resultado esperado: la fila sigue con `is_deleted = true`, porque el evento tiene un LSN menor al último procesado.
 
![11. Evento antiguo no revive el borrado](evidencias/11-evento-antiguo.png)
 
## 12. Prueba: FOB inválido en cuarentena
 
```bash
docker exec ss2_fuente psql -U fuente -d fuente -c "UPDATE oltp.declaracion_linea SET valor_fob_usd = -100 WHERE id = (SELECT max(id) FROM oltp.declaracion_linea);"
```
 
```sql
SELECT tabla, op, llave_id, motivo, lote FROM ss2_grupo13.silver.cuarentena_eventos ORDER BY fecha_cuarentena DESC LIMIT 5;
SELECT * FROM ss2_grupo13.silver.llaves_en_cuarentena;
SELECT tabla, sum(total), sum(validos), sum(rechazados) FROM ss2_grupo13.silver.metricas_calidad GROUP BY tabla;
```
 
Resultado esperado: el evento aparece con el motivo `valor_fob_usd nulo o no positivo`, la línea sigue en silver con su valor anterior válido y gold la excluye mientras la llave esté en `llaves_en_cuarentena`.
 
Decisión documentada: una actualización inválida no se aplica a silver ni se conserva silenciosamente como dato vigente; queda registrada en cuarentena y su llave se excluye de gold hasta que llegue un evento válido.
 
![12. Evento inválido en cuarentena](evidencias/12-cuarentena.png)
 
## 13. Prueba: rectificación válida
 
Ya cubierta en la sección 8.2. Un cambio de FOB con valores antes y después positivos y distintos se refleja en `gold.cambios_dua` (neto y absoluto) y en `gold.comercio_mensual`.
 
## 14. Prueba: recuperación tras una interrupción
 
1. Se provoca una falla en el task `silver_historia_calidad` (por ejemplo, renombrar temporalmente `metas.csv` en el volumen `api_raw`).
2. Se ejecuta el Job: el task falla y los tasks siguientes (`gold`, `control`) no corren.
3. Se restaura el archivo y se usa **Repair run**.
4. Se comprueba que los conteos finales no tienen duplicados:
 
```sql
SELECT count(*) AS filas, count(DISTINCT topic, partition, offset) AS distintas
FROM ss2_grupo13.bronze.cdc_eventos;
```
 
Resultado esperado: `filas = distintas`, el Job termina en `Succeeded` y el DAG de Airflow, que espera ese estado, continúa.
 
![14a. Job con el task fallido](evidencias/14a-job-falla.png)
![14b. Repair run exitoso](evidencias/14b-job-reparado.png)
 
## 15. Límites conocidos
 
- **Tombstones:** el consumidor los cuenta pero no los escribe en los JSONL, por lo que no existen en bronze. No afectan el estado actual, porque el `d` ya lo refleja.
- **Baseline de la historia de empresa:** el snapshot solo conoce el valor vigente en ese momento. La versión inicial de cada empresa empieza en `2024-01-01` y se marca `es_baseline = true`; no se presenta como CDC.
- **Fecha de aceptación:** es una fecha sin hora. Se toma el cierre del día en Guatemala, o `creado_en` para las declaraciones generadas el mismo día.
- **Latencia (`gold.frescura`):** se mide desde `source.ts_ms` hasta la ejecución del notebook de gold, e incluye la espera del DAG. No usa la edad del histórico del snapshot.