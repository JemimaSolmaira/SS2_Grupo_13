# Diccionario de KPI — Fase 2

Grupo 13 · Dominio `comercio_exterior` · Catálogo `ss2_grupo13`, esquema `gold`

Este documento define cada indicador del tablero. Todas las cifras salen de tablas gold; ninguna se calcula a mano ni fuera del lakehouse.

## Convenciones comunes

| Tema | Regla |
|---|---|
| Fuente | Datos **sintéticos** del kit del curso. Solo los indicadores del Banco Mundial son datos oficiales. |
| Valor | FOB declarado por línea de DUA (`valor_fob_usd`), en dólares. |
| Quetzales | FOB en USD × última tasa de referencia con fecha ≤ fecha de aceptación, redondeado a 2 decimales por línea. Si falta la tasa, el valor queda nulo y se cuenta en `lineas_sin_tasa`; no se convierte en cero. |
| Periodo | `fecha_aceptacion` de la DUA, salvo el KPI 3, que usa la fecha en que ocurrió el **cambio** en la fuente. |
| Zona horaria | Los días y horas se muestran en `America/Guatemala`. Los `TIMESTAMP` de gold se guardan como instantes. |
| Filas incluidas | Declaraciones y líneas activas (`is_deleted = false`) con FOB mayor que 0. |
| Filas excluidas | DUA borradas en la fuente y registros cuya última versión está en `silver.cuarentena_eventos`. |
| Nulos | En `comercio_diario`, un tipo de operación sin movimientos llega como `NULL`; las consultas lo muestran como 0. |

## Resumen

| # | Indicador | Tabla gold | Interpretación |
|---|---|---|---|
| 1 | Exportaciones, importaciones y balanza | `comercio_diario`, `comercio_mensual` | Contextual |
| 2 | Avance de la meta de exportaciones | `avance_meta_sac` | Más es mejor |
| 3 | DUA anuladas y FOB rectificado | `cambios_dua` | Menos es mejor, según el volumen |
| 4 | Exportaciones por tamaño histórico de empresa | `exportaciones_tamano` | Contextual |
| 5 | Frescura de los datos | `frescura` | Menos es mejor |
| 6 | Contexto del Banco Mundial | `comercio_contexto_anual` | Contextual |

---

## KPI 1. Exportaciones, importaciones y balanza comercial

- **Pregunta:** ¿cuánto exportamos e importamos hoy y en el mes, y cuál es el saldo?
- **Fórmula:**
  - Exportaciones = `SUM(valor_fob)` de las líneas con `tipo_operacion = 'Exportación'`.
  - Importaciones = lo mismo con `'Importación'`.
  - Balanza = exportaciones − importaciones.
- **Unidad:** USD y GTQ.
- **Granularidad:** un día (`comercio_diario`) o un mes (`comercio_mensual`).
- **Columnas:** `fecha` o `mes`, `exportaciones_usd`, `importaciones_usd`, `balanza_usd`, las tres equivalentes en `_gtq` y `lineas_sin_tasa`.
- **Interpretación:** contextual. Una balanza positiva es un superávit, que no siempre es mejor: también aparece cuando caen las importaciones.
- **Precaución:** el último mes puede estar en curso y no es comparable con un mes cerrado.
- **Consultas:** `analisis/01_acumulado_mes.sql`, `02_promedio_movil_7d.sql`, `03_variacion_periodo.sql`.

## KPI 2. Avance de las exportaciones frente a la meta mensual

- **Pregunta:** ¿qué capítulos SAC van a cumplir la meta del mes y cuáles están rezagados?
- **Fórmula:** `100 × real_fob_usd / meta_fob_usd`.
- **Unidad:** porcentaje; 100 % es cumplimiento.
- **Granularidad:** mes × capítulo SAC.
- **Tabla y columnas:** `avance_meta_sac` (`mes`, `capitulo`, `real_fob_usd`, `meta_fob_usd`, `cumplimiento_pct`, `sin_meta`).
- **Meta:** `fase1/datos/metas.csv`: 104 registros (8 capítulos × 13 meses, de diciembre de 2026 a diciembre de 2027).
- **Filtros:** solo exportaciones. Los capítulos sin meta conservan `sin_meta = true` y `cumplimiento_pct` nulo.
- **Interpretación:** más es mejor.
- **Precauciones:**
  - Los porcentajes **no se suman ni se promedian**. El total es `100 × SUM(real) / SUM(meta)`, solo con capítulos que tienen meta.
  - El total oculta rezagos: puede superar 100 % aunque los capítulos con la meta más alta estén por debajo.
  - El simulador inserta muchas operaciones en pocos días y elige el producto al azar, por lo que infla el cumplimiento de los capítulos con metas pequeñas.
- **Consulta:** `analisis/04_ranking_capitulos.sql`.

## KPI 3. DUA anuladas y FOB rectificado

- **Pregunta:** ¿cuánto se anula y cuánto cambia el valor declarado después de aceptada la declaración?
- **Fórmula:**
  - DUA anuladas = `COUNT(DISTINCT id)` de los eventos `d` de `declaracion`. Las líneas borradas en cascada no se cuentan.
  - FOB rectificado neto = `SUM(after.valor_fob_usd − before.valor_fob_usd)`.
  - FOB rectificado absoluto = `SUM(|after.valor_fob_usd − before.valor_fob_usd|)`.
- **Unidad:** cantidad de DUA, cantidad de rectificaciones y USD.
- **Granularidad:** día del evento en la fuente.
- **Tabla y columnas:** `cambios_dua` (`fecha_evento`, `dua_anuladas`, `fob_rectificado_neto_usd`, `fob_rectificado_abs_usd`, `rectificaciones`).
- **Filtros:** eventos `u` de `declaracion_linea` en los que el FOB cambió y es mayor que 0 antes y después. Corregir un FOB negativo no cuenta como rectificación: es el arreglo de un dato inválido.
- **Interpretación:** menos es mejor, porque indica menos retrabajo, pero siempre junto al volumen: más declaraciones traen más correcciones.
- **Precauciones:**
  - El neto y el absoluto se leen juntos. Las correcciones de signo contrario se cancelan en el neto.
  - Solo hay historia desde que se registró el conector. Los cambios anteriores no se pueden recuperar.
- **Por qué necesita CDC:** la marca de agua no detecta filas borradas y solo conserva el valor que encuentra al extraer.
- **Consulta:** `analisis/05_cambios_cdc.sql`.

## KPI 4. Exportaciones por tamaño histórico de la empresa

- **Pregunta:** ¿qué tamaño de empresa sostiene las exportaciones, según el tamaño que tenía al declarar?
- **Fórmula:** `SUM(valor_fob_usd)` de exportaciones, agrupado por el tamaño vigente en el instante de la declaración.
- **Unidad:** USD, cantidad de declaraciones y de líneas.
- **Granularidad:** mes × tamaño × origen del tamaño.
- **Tabla y columnas:** `exportaciones_tamano` (`mes`, `tamano_empresa`, `origen_tamano`, `exportaciones_usd`, `declaraciones`, `lineas`).
- **Origen del tamaño (`origen_tamano`):**
  - `cdc`: la versión se reconstruyó con un cambio visto en los eventos.
  - `baseline_aproximado`: es el valor del snapshot inicial. Si la empresa cambió antes, ese cambio no se conoce.
  - `desconocido`: no hay versión vigente para esa fecha.
- **Vigencia:** intervalo `[vigente_desde, vigente_hasta)` de `silver.empresa_historia`. Como `fecha_aceptacion` no trae hora, se usa `creado_en` si coincide con ese día y, si no, el cierre del día en Guatemala.
- **Interpretación:** contextual; se compara la participación de cada tamaño dentro del mes.
- **Precaución:** no se debe usar el tamaño actual de la empresa. Atribuiría ventas pasadas a una categoría que la empresa no tenía.
- **Consulta:** `analisis/06_exportaciones_tamano.sql`.

## KPI 5. Frescura de los datos

- **Pregunta:** ¿qué tan reciente es lo que muestra el tablero?
- **Fórmula:** `latencia_seg` = momento de escritura en gold − marca de tiempo del cambio más reciente del lote en la fuente (`source.ts_ms`).
- **Unidad:** segundos, y fecha y hora del último cambio.
- **Granularidad:** un lote de CDC. El snapshot inicial se excluye porque su antigüedad no es latencia.
- **Tabla y columnas:** `frescura` (`lote`, `eventos_cdc`, `max_ts_origen`, `ts_ultimo_evento`, `llegada_gold`, `latencia_seg`).
- **Último lote:** se elige por `ts_ultimo_evento`. Dos lotes procesados en la misma corrida comparten `llegada_gold`, así que esa columna no los distingue.
- **Interpretación:** menos es mejor. El DAG corre cada 5 minutos, así que ese es el orden de magnitud esperado.
- **Precauciones:**
  - Una corrida sin eventos no crea fila. Si «minutos desde el último cambio» crece con el DAG en verde, la fuente no tiene actividad; no es una falla.
  - `gold.bitacora_ingesta.latencia_segundos` es otra medida: parte del cambio **más antiguo** de cada tópico, por lo que suele ser mayor.

## KPI 6. Contexto del Banco Mundial (variante dlt)

- **Pregunta:** ¿qué peso tienen las exportaciones en la economía de Guatemala, como contexto del comercio del proyecto?
- **Fórmula:** valor publicado del indicador `NE.EXP.GNFS.ZS` (exportaciones de bienes y servicios, % del PIB). Al lado se muestra `SUM(exportaciones_usd)` anual del proyecto.
- **Unidad:** porcentaje del PIB y USD, en gráficos separados.
- **Granularidad:** año.
- **Tabla y columnas:** `comercio_contexto_anual` (`anio`, `exportaciones_fob_usd`, `importaciones_fob_usd`, `bm_exportaciones_pct_pib`, `bm_pib_crecimiento_pct`, `bm_inflacion_pct`).
- **Linaje:** API → dlt → volumen `api_raw` → `bronze.banco_mundial` → `silver.banco_mundial` → gold.
- **Interpretación:** contextual.
- **Precauciones:**
  - El dato oficial y el monto sintético **no son comparables** y no implican causa y efecto.
  - El Banco Mundial publica con atraso. Un año sin publicar queda nulo; no se completa con estimaciones.
