# Catálogo de medidas DAX — Práctica 2

## Alcance y reglas de negocio

Las 67 medidas explícitas residen en `_Medidas`, organizadas en nueve carpetas. Las fórmulas se transcriben del TMDL aplicado al modelo. Fecha de corte: 30 de noviembre de 2026. Los importes se expresan en quetzales.

- Ventas por línea de ticket; devoluciones con importes y cantidades negativos. Presupuesto por mes, tienda y categoría; no se distribuye artificialmente por día, producto o subcategoría.
- El presupuesto comparable excluye diciembre de 2026; la proyección utiliza septiembre, octubre y noviembre para estimar diciembre.
- Santa Elena abrió el 1 de julio de 2025; las comparaciones que requieren un año base completo se dejan en blanco.
- Segmento histórico al comprar y segmento actual son clasificaciones distintas; la clave 0 se excluye de clientes activos e identificados. Para Premium se adoptó como denominador las ventas netas del contexto (incluidas las no identificadas), pues el enunciado no fija otro denominador explícito.
- Los semáforos consultan meta, umbral y sentido en `metas_bsc`; no se redondea el valor antes de evaluar el estado.

## Tres explicaciones de contexto de filtro

### 1. Ventas YTD

1. Una fila de noviembre de 2026 establece el contexto inicial de fecha; los filtros de tienda y categoría permanecen activos.
2. `MAX` obtiene la última fecha del contexto y `MIN` limita el corte al 30/11/2026.
3. `IF` evita calcular cuando el periodo comienza después del corte.
4. `CALCULATE` con `DATESBETWEEN` establece el intervalo desde el 1 de enero hasta el corte en la tabla de fechas marcada, conservando los filtros de negocio.
5. Sin filtros de tienda ni categoría, noviembre de 2026 devuelve Q5,712,470.57 acumulados.

### 2. Presupuesto comparable

1. El contexto inicial puede incluir año, tienda y categoría. `CALCULATE` evalúa `[Presupuesto]` con un filtro adicional sobre el hecho presupuestario.
2. `KEEPFILTERS` intersecta el contexto existente con los meses anteriores a 2026 o enero–noviembre de 2026.
3. La medida base `[Presupuesto]` verifica la granularidad; devuelve `BLANK()` para día o detalle de producto no admitido.
4. `TREATAS` transmite las claves de categoría visibles al hecho de presupuesto; los filtros de tienda y fecha se conservan.
5. En el total histórico se obtienen Q11,477,425.00, frente a Q12,183,875.00 de presupuesto completo.

### 3. Ranking de tiendas por cumplimiento

1. Cada fila de tienda determina el cumplimiento actual mediante ventas netas divididas entre presupuesto comparable.
2. `ALLSELECTED(dim_tienda)` recupera las tiendas de la selección externa, sin limitar la comparación a la fila actual.
3. `FILTER` descarta tiendas sin cumplimiento; al evaluar la medida dentro del iterador se produce transición de contexto para cada tienda.
4. `RANKX` compara los valores en orden descendente con empates densos (`DENSE`), manteniendo los filtros externos de fecha y categoría.
5. `HASONEVALUE` evita mostrar un ranking en contextos con varias tiendas. Para 2026, la tienda 12 ocupa el primer lugar y la 6 el último.

## Resultados de validación

| Prueba | Resultado observado |
|---|---|
| Ventas históricas | Q11,419,895.04 |
| Costo | Q7,901,993.17 |
| Margen bruto | Q3,517,901.87 |
| Tickets / clientes activos | 255,054 / 4,158 |
| Ventas 2025 | Q5,707,424.47 |
| Ventas reales 2026 | Q5,712,470.57 |
| Presupuesto anual 2026 | Q6,447,825.00 |
| Proyección diciembre | Q692,756.41 |
| Proyección cierre | Q6,405,226.98 |
| Granularidad de presupuesto y proyección | 0 errores en seis comprobaciones por producto, subcategoría y día |
| BSC 2026 | 3 verdes, 6 amarillos, 1 rojo; iconos y colores coherentes |
| Ranking 2026 | 12 tiendas, posiciones 1–12 |

Los resultados corresponden a las consultas ejecutadas en Power BI; no implican una prueba exhaustiva de todas las combinaciones de filtros. Los indicadores BSC se muestran con formatos dinámicos por unidad; la capacitación anual mostrada corresponde al último trimestre disponible, no a un acumulado anual.

## Catálogo completo

### 01 - Base (11 medidas)

#### Clientes activos

Cantidad de clientes identificados distintos que realizaron compras durante el periodo seleccionado.

**Formato:** `0`.

```dax
Clientes activos =
VAR ClientesConCompras =
    CALCULATETABLE (
        VALUES ( fact_ventas[cliente_sk] ),
        KEEPFILTERS ( fact_ventas[cliente_sk] <> 0 ),
        fact_ventas[es_devolucion] = FALSE ()
    )
RETURN
    CALCULATE (
        DISTINCTCOUNT ( dim_cliente[cliente_id] ),
        TREATAS (
            ClientesConCompras,
            dim_cliente[cliente_sk]
        )
    )
```

#### Costo

Costo total asociado a las ventas del periodo seleccionado.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Costo =
SUM ( fact_ventas[costo] )
```

#### Descuento sobre venta bruta %

Proporción de los descuentos aplicados respecto al importe bruto de ventas.

**Formato:** `0.00%`.

```dax
Descuento sobre venta bruta % =
DIVIDE (
    SUM ( fact_ventas[descuento] ),
    SUM ( fact_ventas[venta_bruta] )
)
```

#### Margen %

Proporción del margen bruto respecto a las ventas netas.

**Formato:** `0.00%`.

```dax
Margen % =
DIVIDE ( [Margen bruto], [Ventas netas] )
```

#### Margen bruto

Diferencia monetaria entre las ventas netas y el costo de ventas.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Margen bruto =
[Ventas netas] - [Costo]
```

#### Tasa de devoluciones

Proporción de devoluciones según la definición de la medida base.

**Formato:** `0.00%`.

```dax
Tasa de devoluciones =
VAR UnidadesDevueltas =
    CALCULATE (
        SUM ( fact_ventas[cantidad] ),
        fact_ventas[es_devolucion] = TRUE ()
    )
VAR UnidadesVendidas =
    CALCULATE (
        SUM ( fact_ventas[cantidad] ),
        fact_ventas[es_devolucion] = FALSE ()
    )
RETURN
    DIVIDE (
        ABS ( UnidadesDevueltas ),
        UnidadesVendidas
    )
```

#### Ticket promedio

Importe promedio de ventas netas por ticket.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ticket promedio =
DIVIDE ( [Ventas netas], [Tickets] )
```

#### Tickets

Cantidad de tickets de venta distintos registrados en el periodo seleccionado.

**Formato:** `0`.

```dax
Tickets =
CALCULATE (
    DISTINCTCOUNT ( fact_ventas[ticket_id] ),
    fact_ventas[es_devolucion] = FALSE ()
)
```

#### Unidades

Cantidad de unidades vendidas según el contexto de filtros seleccionado.

**Formato:** `0`.

```dax
Unidades =
SUM ( fact_ventas[cantidad] )
```

#### Ventas a clientes identificados %

Proporción de ventas netas correspondientes a clientes identificados respecto a las ventas netas totales.

**Formato:** `0.00%`.

```dax
Ventas a clientes identificados % =
DIVIDE (
    CALCULATE (
        [Ventas netas],
        KEEPFILTERS ( fact_ventas[cliente_sk] <> 0 )
    ),
    [Ventas netas]
)
```

#### Ventas netas

Importe neto de las ventas después de aplicar descuentos y considerar devoluciones, según el contexto de filtros seleccionado.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas netas =
SUM ( fact_ventas[venta_neta] )
```

### 02 - Inteligencia de tiempo (12 medidas)

#### Margen % año anterior

Margen porcentual del periodo comparable del año anterior.

**Formato:** `0.00%`.

```dax
Margen % año anterior =
VAR InicioAnterior =
    EDATE ( MIN ( dim_fecha[fecha] ), -12 )
VAR FinAnterior =
    EDATE (
        MIN ( MAX ( dim_fecha[fecha] ), DATE ( 2026, 11, 30 ) ),
        -12
    )
RETURN
    IF (
        NOT ISBLANK ( [Ventas año anterior] ),
        CALCULATE (
            [Margen %],
            REMOVEFILTERS ( dim_fecha ),
            DATESBETWEEN (
                dim_fecha[fecha],
                InicioAnterior,
                FinAnterior
            )
        )
    )
```

#### Promedio móvil de 3 meses

Promedio de ventas de tres meses consecutivos con datos, hasta noviembre de 2026.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Promedio móvil de 3 meses =
VAR FechaFinal =
    EOMONTH ( MAX ( dim_fecha[fecha] ), 0 )
VAR FechaInicial =
    EOMONTH ( FechaFinal, -3 ) + 1
VAR MesesConVentas =
    CALCULATETABLE (
        FILTER (
            VALUES ( dim_fecha[anio_mes] ),
            NOT ISBLANK ( [Ventas netas] )
        ),
        REMOVEFILTERS ( dim_fecha ),
        DATESBETWEEN (
            dim_fecha[fecha],
            FechaInicial,
            FechaFinal
        )
    )
RETURN
    IF (
        FechaFinal <= DATE ( 2026, 11, 30 )
            && COUNTROWS ( MesesConVentas ) = 3,
        DIVIDE (
            CALCULATE (
                [Ventas netas],
                REMOVEFILTERS ( dim_fecha ),
                DATESBETWEEN (
                    dim_fecha[fecha],
                    FechaInicial,
                    FechaFinal
                )
            ),
            3
        )
    )
```

#### Variación % contra año anterior

Cambio relativo de ventas netas frente al periodo comparable del año anterior.

**Formato:** `0.00%`.

```dax
Variación % contra año anterior =
VAR Anterior =
    [Ventas año anterior]
RETURN
    IF (
        NOT ISBLANK ( Anterior )
            && NOT ISBLANK ( [Ventas netas] ),
        DIVIDE (
            [Ventas netas] - Anterior,
            Anterior
        )
    )
```

#### Variación % contra mes anterior

Cambio relativo de ventas netas frente al mes anterior.

**Formato:** `0.00%`.

```dax
Variación % contra mes anterior =
VAR Anterior =
    [Ventas mes anterior]
RETURN
    IF (
        NOT ISBLANK ( Anterior )
            && NOT ISBLANK ( [Ventas netas] ),
        DIVIDE (
            [Ventas netas] - Anterior,
            Anterior
        )
    )
```

#### Variación interanual del margen

Diferencia entre margen porcentual actual y anterior, expresada en puntos porcentuales al interpretar el resultado.

**Formato:** `0.00%`.

```dax
Variación interanual del margen =
IF (
    NOT ISBLANK ( [Margen % año anterior] )
        && NOT ISBLANK ( [Margen %] ),
    [Margen %] - [Margen % año anterior]
)
```

#### Variación YTD % contra año anterior

Cambio relativo de ventas acumuladas frente al acumulado comparable del año anterior.

**Formato:** `0.00%`.

```dax
Variación YTD % contra año anterior =
VAR Anterior =
    [Ventas año anterior YTD]
RETURN
    IF (
        NOT ISBLANK ( Anterior )
            && NOT ISBLANK ( [Ventas YTD] ),
        DIVIDE (
            [Ventas YTD] - Anterior,
            Anterior
        )
    )
```

#### Ventas año anterior

Ventas del periodo comparable desplazado doce meses, con restricciones de cobertura y apertura de tienda.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas año anterior =
VAR InicioActual =
    MIN ( dim_fecha[fecha] )
VAR FinActual =
    MIN ( MAX ( dim_fecha[fecha] ), DATE ( 2026, 11, 30 ) )
VAR InicioAnterior =
    EDATE ( InicioActual, -12 )
VAR FinAnterior =
    EDATE ( FinActual, -12 )
VAR Apertura =
    MAX ( dim_tienda[fecha_apertura] )
RETURN
    IF (
        InicioActual <= FinActual
            && InicioAnterior >= DATE ( 2025, 1, 1 )
            && (
                NOT HASONEVALUE ( dim_tienda[tienda_sk] )
                    || Apertura <= InicioAnterior
            ),
        CALCULATE (
            [Ventas netas],
            REMOVEFILTERS ( dim_fecha ),
            DATESBETWEEN (
                dim_fecha[fecha],
                InicioAnterior,
                FinAnterior
            )
        )
    )
```

#### Ventas año anterior YTD

Ventas acumuladas del año anterior hasta la fecha comparable, con restricciones de cobertura y apertura.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas año anterior YTD =
VAR FechaCorte =
    MIN ( MAX ( dim_fecha[fecha] ), DATE ( 2026, 11, 30 ) )
VAR InicioAnterior =
    DATE ( YEAR ( FechaCorte ) - 1, 1, 1 )
VAR FinAnterior =
    EDATE ( FechaCorte, -12 )
VAR Apertura =
    MAX ( dim_tienda[fecha_apertura] )
RETURN
    IF (
        MIN ( dim_fecha[fecha] ) <= FechaCorte
            && InicioAnterior >= DATE ( 2025, 1, 1 )
            && (
                NOT HASONEVALUE ( dim_tienda[tienda_sk] )
                    || Apertura <= InicioAnterior
            ),
        CALCULATE (
            [Ventas netas],
            REMOVEFILTERS ( dim_fecha ),
            DATESBETWEEN (
                dim_fecha[fecha],
                InicioAnterior,
                FinAnterior
            )
        )
    )
```

#### Ventas mes anterior

Ventas netas del contexto de fecha desplazado un mes hacia atrás.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas mes anterior =
CALCULATE (
    [Ventas netas],
    DATEADD ( dim_fecha[fecha], -1, MONTH )
)
```

#### Ventas MTD

Ventas acumuladas desde el inicio del mes hasta la fecha de corte.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas MTD =
VAR FechaCorte =
    MIN ( MAX ( dim_fecha[fecha] ), DATE ( 2026, 11, 30 ) )
RETURN
    IF (
        MIN ( dim_fecha[fecha] ) <= FechaCorte,
        CALCULATE (
            [Ventas netas],
            DATESBETWEEN (
                dim_fecha[fecha],
                DATE ( YEAR ( FechaCorte ), MONTH ( FechaCorte ), 1 ),
                FechaCorte
            )
        )
    )
```

#### Ventas QTD

Ventas acumuladas desde el inicio del trimestre hasta la fecha de corte.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas QTD =
VAR FechaCorte =
    MIN ( MAX ( dim_fecha[fecha] ), DATE ( 2026, 11, 30 ) )
VAR InicioTrimestre =
    DATE (
        YEAR ( FechaCorte ),
        1 + 3 * INT ( ( MONTH ( FechaCorte ) - 1 ) / 3 ),
        1
    )
RETURN
    IF (
        MIN ( dim_fecha[fecha] ) <= FechaCorte,
        CALCULATE (
            [Ventas netas],
            DATESBETWEEN (
                dim_fecha[fecha],
                InicioTrimestre,
                FechaCorte
            )
        )
    )
```

#### Ventas YTD

Ventas acumuladas desde enero hasta la fecha de corte.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas YTD =
VAR FechaCorte =
    MIN ( MAX ( dim_fecha[fecha] ), DATE ( 2026, 11, 30 ) )
RETURN
    IF (
        MIN ( dim_fecha[fecha] ) <= FechaCorte,
        CALCULATE (
            [Ventas netas],
            DATESBETWEEN (
                dim_fecha[fecha],
                DATE ( YEAR ( FechaCorte ), 1, 1 ),
                FechaCorte
            )
        )
    )
```

### 03 - Presupuesto (8 medidas)

#### Cumplimiento del presupuesto %

Ventas netas divididas entre el presupuesto comparable.

**Formato:** `0.00%`.

```dax
Cumplimiento del presupuesto % =
DIVIDE (
    [Ventas netas],
    [Presupuesto comparable]
)
```

#### Cumplimiento del presupuesto YTD %

Ventas acumuladas del año divididas entre el presupuesto acumulado comparable.

**Formato:** `0.00%`.

```dax
Cumplimiento del presupuesto YTD % =
DIVIDE (
    [Ventas YTD],
    [Presupuesto YTD]
)
```

#### Desviación en quetzales

Diferencia entre ventas netas y presupuesto comparable cuando ambos existen.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Desviación en quetzales =
VAR PresupuestoReal =
    [Presupuesto comparable]
RETURN
    IF (
        NOT ISBLANK ( PresupuestoReal )
            && NOT ISBLANK ( [Ventas netas] ),
        [Ventas netas] - PresupuestoReal
    )
```

#### Margen contra presupuesto de margen

Diferencia monetaria entre margen bruto y margen presupuestado comparable.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Margen contra presupuesto de margen =
VAR MargenPresupuestado =
    [Presupuesto de margen]
RETURN
    IF (
        NOT ISBLANK ( MargenPresupuestado )
            && NOT ISBLANK ( [Margen bruto] ),
        [Margen bruto] - MargenPresupuestado
    )
```

#### Presupuesto

Suma el presupuesto de ventas por categoría, tienda y periodo; devuelve blanco en granularidades no admitidas.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Presupuesto =
IF (
    ISINSCOPE ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[fecha] )
        || ISFILTERED ( dim_producto[nombre_producto] )
        || ISFILTERED ( dim_producto[subcategoria] )
        || ISFILTERED ( dim_producto[producto_sk] )
        || ISFILTERED ( dim_producto[marca] ),
    BLANK (),
    CALCULATE (
        SUM ( fact_presupuesto[presupuesto_venta] ),
        TREATAS (
            VALUES ( dim_producto[categoria_sk] ),
            fact_presupuesto[categoria_sk]
        )
    )
)
```

#### Presupuesto comparable

Presupuesto limitado a periodos con cobertura real hasta noviembre de 2026.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Presupuesto comparable =
VAR FechaCorte =
    DATE ( 2026, 11, 30 )
RETURN
    CALCULATE (
        [Presupuesto],
        KEEPFILTERS (
            fact_presupuesto[anio] < 2026
                || (
                    fact_presupuesto[anio] = 2026
                        && fact_presupuesto[mes] <= MONTH ( FechaCorte )
                )
        )
    )
```

#### Presupuesto de margen

Margen presupuestado para los periodos comparables hasta noviembre de 2026.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Presupuesto de margen =
IF (
    NOT ISBLANK ( [Presupuesto comparable] ),
    CALCULATE (
        SUM ( fact_presupuesto[presupuesto_margen] ),
        TREATAS (
            VALUES ( dim_producto[categoria_sk] ),
            fact_presupuesto[categoria_sk]
        ),
        KEEPFILTERS (
            fact_presupuesto[anio] < 2026
                || (
                    fact_presupuesto[anio] = 2026
                        && fact_presupuesto[mes] <= 11
                )
        )
    )
)
```

#### Presupuesto YTD

Presupuesto acumulado desde enero hasta el mes de corte comparable.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Presupuesto YTD =
VAR FechaCorte =
    MIN (
        MAX ( dim_fecha[fecha] ),
        DATE ( 2026, 11, 30 )
    )
RETURN
    IF (
        NOT ISBLANK ( [Presupuesto] )
            && MIN ( dim_fecha[fecha] ) <= FechaCorte,
        CALCULATE (
            [Presupuesto],
            REMOVEFILTERS ( dim_fecha ),
            fact_presupuesto[anio] = YEAR ( FechaCorte ),
            fact_presupuesto[mes] <= MONTH ( FechaCorte )
        )
    )
```

### 04 - Proyección (10 medidas)

#### Crecimiento proyectado contra 2025 %

Variación relativa del cierre proyectado 2026 frente a las ventas anuales 2025; excluye tiendas sin año base completo.

**Formato:** `0.00%`.

```dax
Crecimiento proyectado contra 2025 % =
VAR Anterior =
    [Ventas anuales 2025]
VAR Apertura =
    MAX ( dim_tienda[fecha_apertura] )
RETURN
    IF (
        NOT ISBLANK ( Anterior )
            && NOT ISBLANK ( [Proyección cierre 2026] )
            && (
                NOT HASONEVALUE ( dim_tienda[tienda_sk] )
                    || Apertura <= DATE ( 2025, 1, 1 )
            ),
        DIVIDE (
            [Proyección cierre 2026] - Anterior,
            Anterior
        )
    )
```

#### Cumplimiento proyectado 2026 %

Cierre proyectado dividido entre el presupuesto anual 2026.

**Formato:** `0.00%`.

```dax
Cumplimiento proyectado 2026 % =
DIVIDE (
    [Proyección cierre 2026],
    [Presupuesto anual 2026]
)
```

#### Cumplimiento últimos 3 meses

Relación entre ventas y presupuesto de septiembre a noviembre de 2026.

**Formato:** `0.00%`.

```dax
Cumplimiento últimos 3 meses =
VAR NivelNoValido =
    ISINSCOPE ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[fecha] )
VAR VentasPeriodo =
    CALCULATE (
        [Ventas netas],
        REMOVEFILTERS ( dim_fecha ),
        dim_fecha[anio] = 2026,
        dim_fecha[mes] IN { 9, 10, 11 }
    )
VAR PresupuestoPeriodo =
    CALCULATE (
        [Presupuesto],
        REMOVEFILTERS ( dim_fecha ),
        dim_fecha[anio] = 2026,
        dim_fecha[mes] IN { 9, 10, 11 }
    )
RETURN
    IF (
        NOT NivelNoValido,
        DIVIDE ( VentasPeriodo, PresupuestoPeriodo )
    )
```

#### Presupuesto anual 2026

Presupuesto de ventas de todo 2026, independiente del periodo seleccionado salvo restricciones de granularidad.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Presupuesto anual 2026 =
IF (
    ISINSCOPE ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[fecha] ),
    BLANK (),
    CALCULATE (
        [Presupuesto],
        REMOVEFILTERS ( dim_fecha ),
        dim_fecha[anio] = 2026
    )
)
```

#### Presupuesto meses pendientes

Presupuesto de diciembre de 2026, sujeto a la granularidad admitida.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Presupuesto meses pendientes =
IF (
    ISINSCOPE ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[dia] )
        || ISFILTERED ( dim_fecha[fecha] ),
    BLANK (),
    CALCULATE (
        [Presupuesto],
        REMOVEFILTERS ( dim_fecha ),
        dim_fecha[anio] = 2026,
        dim_fecha[mes] > 11
    )
)
```

#### Proyección cierre 2026

Suma las ventas reales de 2026 y la proyección de diciembre cuando esta existe.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Proyección cierre 2026 =
VAR VentasReales =
    [Ventas reales 2026]
VAR ProyeccionPendiente =
    [Proyección diciembre 2026]
RETURN
    IF (
        ISBLANK ( ProyeccionPendiente ),
        BLANK (),
        VentasReales + ProyeccionPendiente
    )
```

#### Proyección diciembre 2026

Presupuesto pendiente multiplicado por el cumplimiento de septiembre a noviembre de 2026.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Proyección diciembre 2026 =
[Presupuesto meses pendientes]
    * [Cumplimiento últimos 3 meses]
```

#### Proyección mensual 2026

Muestra la proyección de diciembre únicamente en el contexto de diciembre de 2026.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Proyección mensual 2026 =
IF (
    SELECTEDVALUE ( dim_fecha[anio] ) = 2026
        && SELECTEDVALUE ( dim_fecha[mes] ) = 12,
    [Proyección diciembre 2026],
    BLANK ()
)
```

#### Ventas anuales 2025

Ventas netas de todo el año 2025, ignorando filtros de fecha.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas anuales 2025 =
CALCULATE (
    [Ventas netas],
    REMOVEFILTERS ( dim_fecha ),
    dim_fecha[anio] = 2025
)
```

#### Ventas reales 2026

Ventas netas de enero a noviembre de 2026, ignorando filtros de fecha.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas reales 2026 =
CALCULATE (
    [Ventas netas],
    REMOVEFILTERS ( dim_fecha ),
    dim_fecha[anio] = 2026,
    dim_fecha[mes] <= 11
)
```

### 05 - Clientes (3 medidas)

#### Ventas a clientes Premium %

Ventas netas de clientes identificados del segmento Premium histórico divididas entre las ventas netas del contexto.

**Formato:** `0.00%`.

```dax
Ventas a clientes Premium % =
DIVIDE (
    CALCULATE (
        [Ventas netas],
        KEEPFILTERS ( dim_cliente[segmento] = "Premium" ),
        KEEPFILTERS ( dim_cliente[cliente_sk] <> 0 )
    ),
    [Ventas netas]
)
```

#### Ventas por segmento actual

Ventas netas ignorando el filtro de segmento histórico; permite analizar el segmento actual.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas por segmento actual =
CALCULATE (
    [Ventas netas],
    REMOVEFILTERS ( dim_cliente[segmento] )
)
```

#### Ventas por segmento al comprar

Ventas netas ignorando el filtro de segmento actual; permite analizar el segmento histórico.

**Formato:** `"Q" #,0.00;-"Q" #,0.00;"Q" 0.00`.

```dax
Ventas por segmento al comprar =
CALCULATE (
    [Ventas netas],
    REMOVEFILTERS ( dim_cliente[segmento_actual] )
)
```

### 06 - Capacitación (5 medidas)

#### Empleados activos

Cuenta empleados ingresados hasta la fecha de corte, limitada al 30 de noviembre de 2026.

**Formato:** `0`.

```dax
Empleados activos =
VAR FechaCorte =
    MIN (
        MAX ( dim_fecha[fecha] ),
        DATE ( 2026, 11, 30 )
    )
RETURN
    IF (
        MIN ( dim_fecha[fecha] ) <= FechaCorte,
        CALCULATE (
            DISTINCTCOUNT ( dim_empleado[empleado_sk] ),
            KEEPFILTERS (
                dim_empleado[fecha_ingreso] <= FechaCorte
            )
        )
    )
```

#### Empleados capacitados en el trimestre

Cuenta empleados distintos capacitados desde el inicio del trimestre hasta la fecha de corte.

**Formato:** `0`.

```dax
Empleados capacitados en el trimestre =
VAR FechaCorte =
    MIN (
        MAX ( dim_fecha[fecha] ),
        DATE ( 2026, 11, 30 )
    )
VAR InicioTrimestre =
    DATE (
        YEAR ( FechaCorte ),
        1 + 3 * INT ( ( MONTH ( FechaCorte ) - 1 ) / 3 ),
        1
    )
RETURN
    IF (
        MIN ( dim_fecha[fecha] ) <= FechaCorte,
        CALCULATE (
            DISTINCTCOUNT ( capacitacion[empleado_sk] ),
            REMOVEFILTERS ( dim_fecha ),
            DATESBETWEEN (
                dim_fecha[fecha],
                InicioTrimestre,
                FechaCorte
            ),
            KEEPFILTERS (
                dim_empleado[fecha_ingreso] <= FechaCorte
            )
        )
    )
```

#### Empleados capacitados en el trimestre %

Proporción de empleados activos capacitados durante el trimestre.

**Formato:** `0.00%`.

```dax
Empleados capacitados en el trimestre % =
DIVIDE (
    COALESCE ( [Empleados capacitados en el trimestre], 0 ),
    [Empleados activos]
)
```

#### Horas de capacitación en el trimestre

Suma las horas de capacitación desde el inicio del trimestre hasta la fecha de corte.

**Formato:** `0`.

```dax
Horas de capacitación en el trimestre =
VAR FechaCorte =
    MIN (
        MAX ( dim_fecha[fecha] ),
        DATE ( 2026, 11, 30 )
    )
VAR InicioTrimestre =
    DATE (
        YEAR ( FechaCorte ),
        1 + 3 * INT ( ( MONTH ( FechaCorte ) - 1 ) / 3 ),
        1
    )
RETURN
    IF (
        MIN ( dim_fecha[fecha] ) <= FechaCorte,
        CALCULATE (
            SUM ( capacitacion[horas] ),
            REMOVEFILTERS ( dim_fecha ),
            DATESBETWEEN (
                dim_fecha[fecha],
                InicioTrimestre,
                FechaCorte
            ),
            KEEPFILTERS (
                dim_empleado[fecha_ingreso] <= FechaCorte
            )
        )
    )
```

#### Horas de capacitación por empleado en el trimestre

Horas de capacitación trimestrales divididas entre empleados activos.

**Formato:** `#,0.00`.

```dax
Horas de capacitación por empleado en el trimestre =
DIVIDE (
    COALESCE ( [Horas de capacitación en el trimestre], 0 ),
    [Empleados activos]
)
```

### 07 - BSC (7 medidas)

#### Color indicador BSC

Devuelve el color hexadecimal asociado al estado del indicador.

**Formato:** `Texto / general`.

```dax
Color indicador BSC =
SWITCH (
    [Estado indicador BSC],
    "Verde", "#16A34A",
    "Amarillo", "#EAB308",
    "Rojo", "#DC2626",
    "#9CA3AF"
)
```

#### Estado indicador BSC

Clasifica el indicador en Verde, Amarillo o Rojo según meta, umbral y sentido; devuelve blanco si faltan datos.

**Formato:** `Texto / general`.

```dax
Estado indicador BSC =
VAR Valor = [Valor indicador BSC]
VAR Meta = [Meta indicador BSC]
VAR Umbral = [Umbral indicador BSC]
VAR Sentido = [Sentido indicador BSC]
RETURN
    SWITCH (
        TRUE (),
        ISBLANK ( Valor ), BLANK (),
        ISBLANK ( Meta ), BLANK (),
        ISBLANK ( Umbral ), BLANK (),
        Sentido = "mayor" && Valor >= Meta, "Verde",
        Sentido = "mayor" && Valor >= Umbral, "Amarillo",
        Sentido = "mayor", "Rojo",
        Sentido = "menor" && Valor <= Meta, "Verde",
        Sentido = "menor" && Valor <= Umbral, "Amarillo",
        Sentido = "menor", "Rojo",
        BLANK ()
    )
```

#### Icono indicador BSC

Devuelve un símbolo y texto de cumplimiento según el estado del indicador.

**Formato:** `Texto / general`.

```dax
Icono indicador BSC =
VAR Estado = [Estado indicador BSC]
RETURN
    SWITCH (
        Estado,
        "Verde", "✓ Cumple",
        "Amarillo", "⚠ Alerta",
        "Rojo", "✗ Incumple",
        "— Sin datos"
    )
```

#### Meta indicador BSC

Obtiene la meta del indicador seleccionado desde metas_bsc.

**Formato:** `Dinámico según unidad BSC`.

```dax
Meta indicador BSC =
SELECTEDVALUE ( metas_bsc[meta] )
```

#### Sentido indicador BSC

Obtiene el sentido de evaluación mayor o menor desde metas_bsc.

**Formato:** `Texto / general`.

```dax
Sentido indicador BSC =
SELECTEDVALUE ( metas_bsc[sentido] )
```

#### Umbral indicador BSC

Obtiene el umbral de alerta del indicador seleccionado desde metas_bsc.

**Formato:** `Dinámico según unidad BSC`.

```dax
Umbral indicador BSC =
SELECTEDVALUE ( metas_bsc[umbral_alerta] )
```

#### Valor indicador BSC

Selecciona la medida correspondiente a uno de los diez indicadores del BSC.

**Formato:** `Dinámico según unidad BSC`.

```dax
Valor indicador BSC =
SWITCH (
    SELECTEDVALUE ( metas_bsc[indicador_id] ),
    1, [Variación % contra año anterior],
    2, [Margen %],
    3, [Cumplimiento del presupuesto %],
    4, [Ticket promedio],
    5, [Ventas a clientes identificados %],
    6, [Ventas a clientes Premium %],
    7, [Tasa de devoluciones],
    8, [Descuento sobre venta bruta %],
    9, [Empleados capacitados en el trimestre %],
    10, [Horas de capacitación por empleado en el trimestre],
    BLANK ()
)
```

### 08 - Semáforos (10 medidas)

#### Semáforo clientes identificados

Devuelve el estado de cumplimiento del indicador de clientes identificados según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo clientes identificados =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 5
)
```

#### Semáforo clientes Premium

Devuelve el estado de cumplimiento del indicador de clientes Premium según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo clientes Premium =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 6
)
```

#### Semáforo cumplimiento presupuesto

Devuelve el estado de cumplimiento del indicador de cumplimiento presupuesto según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo cumplimiento presupuesto =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 3
)
```

#### Semáforo descuentos

Devuelve el estado de cumplimiento del indicador de descuentos según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo descuentos =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 8
)
```

#### Semáforo devoluciones

Devuelve el estado de cumplimiento del indicador de devoluciones según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo devoluciones =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 7
)
```

#### Semáforo empleados capacitados

Devuelve el estado de cumplimiento del indicador de empleados capacitados según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo empleados capacitados =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 9
)
```

#### Semáforo horas de capacitación

Devuelve el estado de cumplimiento del indicador de horas de capacitación según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo horas de capacitación =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 10
)
```

#### Semáforo margen bruto

Devuelve el estado de cumplimiento del indicador de margen bruto según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo margen bruto =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 2
)
```

#### Semáforo ticket promedio

Devuelve el estado de cumplimiento del indicador de ticket promedio según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo ticket promedio =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 4
)
```

#### Semáforo variación de ventas

Devuelve el estado de cumplimiento del indicador de variación de ventas según las metas del BSC.

**Formato:** `Texto / general`.

```dax
Semáforo variación de ventas =
CALCULATE (
    [Estado indicador BSC],
    REMOVEFILTERS ( metas_bsc ),
    metas_bsc[indicador_id] = 1
)
```

### 09 - Ranking (1 medidas)

#### Ranking de tiendas por cumplimiento

Posición descendente de cada tienda por cumplimiento presupuestario entre las tiendas seleccionadas, con ranking denso.

**Formato:** `0`.

```dax
Ranking de tiendas por cumplimiento =
VAR CumplimientoActual =
    [Cumplimiento del presupuesto %]
VAR TiendasValidas =
    FILTER (
        ALLSELECTED ( dim_tienda ),
        NOT ISBLANK ( [Cumplimiento del presupuesto %] )
    )
RETURN
    IF (
        HASONEVALUE ( dim_tienda[tienda_sk] )
            && NOT ISBLANK ( CumplimientoActual ),
        RANKX (
            TiendasValidas,
            [Cumplimiento del presupuesto %],
            CumplimientoActual,
            DESC,
            DENSE
        )
    )
```

## Formato dinámico BSC

Aplicado a `Valor indicador BSC`, `Meta indicador BSC` y `Umbral indicador BSC`:

```dax
SWITCH (
    SELECTEDVALUE ( metas_bsc[unidad] ),
    "porcentaje", "0.00%",
    "quetzales", """Q"" #,0.00",
    "horas", "#,0.00",
    "#,0.00"
)
```
## Iconos y colores de las tarjetas

Usan las medidas de semáforo, que leen meta, umbral y sentido de `metas_bsc`.

### Icono cumplimiento
```dax
Icono cumplimiento =
SWITCH (
    [Semáforo cumplimiento presupuesto],
    "Verde", "✅ Cumple",
    "Amarillo", "⚠️ Alerta",
    "Rojo", "❌ Incumple",
    "➖ Sin datos"
)
```

### Icono variación
```dax
Icono variación =
SWITCH (
    [Semáforo variación de ventas],
    "Verde", "✅ Cumple",
    "Amarillo", "⚠️ Alerta",
    "Rojo", "❌ Incumple",
    "➖ Sin datos"
)
```

### Icono margen
```dax
Icono margen =
SWITCH (
    [Semáforo margen bruto],
    "Verde", "✅ Cumple",
    "Amarillo", "⚠️ Alerta",
    "Rojo", "❌ Incumple",
    "➖ Sin datos"
)
```

### Color cumplimiento
```dax
Color cumplimiento =
SWITCH (
    [Semáforo cumplimiento presupuesto],
    "Verde", "#16A34A",
    "Amarillo", "#CA8A04",
    "Rojo", "#DC2626",
    "#6B7280"
)
```

### Color variación
```dax
Color variación =
SWITCH (
    [Semáforo variación de ventas],
    "Verde", "#16A34A",
    "Amarillo", "#CA8A04",
    "Rojo", "#DC2626",
    "#6B7280"
)
```

### Color margen
```dax
Color margen =
SWITCH (
    [Semáforo margen bruto],
    "Verde", "#16A34A",
    "Amarillo", "#CA8A04",
    "Rojo", "#DC2626",
    "#6B7280"
)
```