# Tablero preliminar — Comercio exterior

`comercio_exterior.lvdash.json` es la definición del tablero para **Databricks AI/BI Dashboards**. Lee solo tablas de `ss2_grupo13.gold`, a través del SQL warehouse. Los indicadores están definidos en [`../docs/kpis.md`](../docs/kpis.md).

## Contenido

| Página | Visualización | Tabla gold | KPI |
|---|---|---|---|
| Meta y tendencia | Cumplimiento global y capítulos por debajo de la meta | `avance_meta_sac` | 2 |
| | 1. Real contra meta por capítulo, con tabla de detalle | `avance_meta_sac` | 2 |
| | 2. Tendencia de exportaciones, importaciones y balanza (USD y GTQ) | `comercio_mensual` | 1 |
| | 3. Ranking de capítulos | `avance_meta_sac` | 2 |
| | Exportaciones por tamaño histórico de empresa | `exportaciones_tamano` | 4 |
| CDC, frescura y contexto | 4. DUA anuladas y FOB rectificado | `cambios_dua` | 3 |
| | 5. Latencia, último cambio y minutos sin cambios | `frescura` | 5 |
| | 6. Exportaciones como % del PIB y FOB anual del proyecto | `comercio_contexto_anual` | 6 |

La meta y el ranking muestran el último mes con operaciones, sin fechas fijas en las consultas.

## Importar y publicar

1. En Databricks, abrir **Dashboards** y elegir **Import dashboard from file** en el menú del botón de crear.
2. Seleccionar `comercio_exterior.lvdash.json`.
3. Asignar el SQL warehouse y revisar que las dos páginas carguen sin errores.
4. Pulsar **Publish**.

Requisitos: permiso de lectura sobre `ss2_grupo13.gold` y que el Job principal haya terminado bien al menos una vez.

## Actualización automática

Que gold cambie no basta. Según la [documentación de Databricks](https://docs.databricks.com/aws/en/dashboards/caching), un tablero publicado puede mostrar resultados guardados de hasta 24 horas. Para que se actualice al correr el pipeline:

1. Abrir el Job `ss2_fase2_procesamiento_cdc`.
2. Agregar una tarea de tipo **Dashboard** que dependa de la última, la que ejecuta el notebook `05_control_job`.
3. Seleccionar este tablero, ya publicado, y el SQL warehouse.

Así el orden queda: bronze → silver → gold → control → tablero, todo disparado por `fase2_cdc_pipeline`.

**Comprobación:** anotar «Último cambio recibido», ejecutar `CALL sim.simular(20);` en la fuente, esperar una corrida del DAG y volver a abrir el tablero. La hora debe avanzar sin pulsar *Refresh*.

## Hallazgos y recomendación

Cifras de diciembre de 2026 con corte 21/12/2026 13:22 (Guatemala), medidas en el entorno descrito en [`../docs/reconciliacion.md`](../docs/reconciliacion.md). Los datos son sintéticos y el despliegue oficial tendrá otros valores: antes de presentar se actualizan con las consultas indicadas.

### 1. El cumplimiento global esconde a los dos capítulos más importantes

El total llega a **111.72 %** de la meta, pero **30 Productos farmacéuticos** va en **43.44 %** y **61 Prendas de punto** en **43.70 %**. Juntos representan el **80.2 %** de la meta del mes (20.2 de 25.2 millones de USD). El total se ve bien porque capítulos con metas pequeñas las superan varias veces.

*Fuente:* `analisis/04_ranking_capitulos.sql`.

### 2. Una parte del valor cambia después de aceptada la declaración

En un día se anularon **19 DUA** y se hicieron **115 rectificaciones**. El cambio neto fue de solo **−62,577 USD**, pero la magnitud corregida suma **800,857 USD**: quien mire solo el neto no ve casi 13 veces más movimiento.

*Fuente:* `analisis/05_cambios_cdc.sql`. Solo es visible con CDC.

### 3. El data warehouse de la Fase 1 sobrestima las exportaciones del mes

Reporta **1,139,193 USD** de más (**2.12 %**), que corresponden a 12 DUA anuladas que la marca de agua no detecta. Gold coincide con la fuente al centavo.

*Fuente:* [`../docs/reconciliacion.md`](../docs/reconciliacion.md).

### Recomendación

**Dar seguimiento semanal a los capítulos 30 y 61, no al porcentaje global,** y tomar la cifra oficial de exportaciones de gold. Con los datos actuales, a esos dos capítulos les faltan **11.4 millones de USD** para llegar a su meta de diciembre.

**Límite del análisis:** el simulador concentra operaciones en pocos días y elige los productos al azar. Los cumplimientos muy altos de otros capítulos vienen de ahí y no deben leerse como crecimiento real.
