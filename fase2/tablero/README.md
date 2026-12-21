# Tablero preliminar — Comercio exterior

`comercio_exterior.lvdash.json` es la definición del tablero para **Databricks AI/BI Dashboards**. Lee solo tablas de `ss2_grupo13.gold`, a través del SQL warehouse. Los indicadores están definidos en [`../docs/kpis.md`](../docs/kpis.md).

**Tablero publicado:** [Comercio exterior - Grupo 13](https://dbc-0dc71954-eaef.cloud.databricks.com/dashboardsv3/01f1fd792bb71d77b057efc0d94bfd41/published) (requiere una cuenta del workspace).

## Capturas

Tomadas el 21/12/2026 a las 15:47 (Guatemala) del tablero publicado, con datos hasta las 14:49.

![Meta y tendencia](01_meta_y_tendencia.png)

![CDC, frescura y contexto](02_cdc_frescura_contexto.png)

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

Que gold cambie no basta. Según la [documentación de Databricks](https://docs.databricks.com/aws/en/dashboards/caching), un tablero publicado puede mostrar resultados guardados de hasta 24 horas. Por eso el Job `ss2_fase2_procesamiento_cdc` termina con una tarea de tipo **Dashboard**:

`bronze → silver_actual → silver_historia_calidad → gold → control → refrescar_tablero`

Todo lo dispara `fase2_cdc_pipeline`, sin pasos manuales. La tarea depende de `control`: si una validación falla, el tablero no se refresca. Su primera corrida exitosa fue el 21/12/2026 a las 15:31 y tardó 32 segundos.

En otro workspace hay que publicar el tablero y crear esa tarea: en el Job, **Add task → Dashboard**, elegir el tablero y el SQL warehouse, y hacerla depender de `control`.

**Comprobación:** anotar «Último cambio recibido», ejecutar `CALL sim.simular(20);` en la fuente, esperar una corrida del DAG y volver a abrir el tablero. La hora debe avanzar sin pulsar *Refresh*.

## Hallazgos y recomendación

Cifras del despliegue oficial, de diciembre de 2026 y con corte 21/12/2026 14:49 (Guatemala). Los datos son sintéticos y cambian con cada corrida del simulador: antes de presentar se actualizan con las consultas indicadas.

### 1. Los dos capítulos con la meta más alta son los más atrasados

Las exportaciones llevan **48.37 %** de la meta del mes. **61 Prendas de punto** va en **18.81 %** y **30 Productos farmacéuticos** en **21.58 %**; juntos concentran el **80.2 %** de la meta (20.2 de 25.2 millones de USD). **09 Café, té y especias** también está por debajo, con 58.64 %. Los otros cinco capítulos con meta ya la superaron, pero son metas pequeñas y no compensan.

*Fuente:* `analisis/04_ranking_capitulos.sql`.

### 2. Pocas correcciones concentran casi todo el valor rectificado

Entre el 20 y el 21 de diciembre hubo **108 rectificaciones** por **2.32 millones de USD** en magnitud absoluta, y un efecto neto de **−1.76 millones**. Solo **4 de ellas suman el 70 %** del monto corregido, y todas son importaciones de octubre y noviembre. La mayor, en `DUA-2026-0001199`, bajó una línea de 9.05 a 8.18 millones.

*Fuente:* `analisis/05_cambios_cdc.sql` y el detalle de `bronze.cdc_eventos_validos`. Solo es visible con CDC.

### 3. El data warehouse de la Fase 1 sobrestima las exportaciones del mes

Reporta **647,230 USD** de más (**2.82 %**), que corresponden a 5 DUA anuladas que la marca de agua no detecta. Gold coincide con la fuente al centavo. En esos dos días se anularon 30 DUA en total, contando importaciones y exportaciones.

*Fuente:* [`../docs/reconciliacion.md`](../docs/reconciliacion.md).

### Recomendación

**Dar seguimiento semanal a los capítulos 30 y 61:** les faltan **16.1 millones de USD** para llegar a su meta de diciembre. Además, **revisar toda rectificación mayor a 200,000 USD** antes de aceptarla, y tomar de gold la cifra oficial de exportaciones.

**Límite del análisis:** el simulador concentra operaciones en pocos días y elige los productos al azar. Los cumplimientos de más de 200 % en capítulos con metas pequeñas vienen de ahí y no deben leerse como crecimiento real.
