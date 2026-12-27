# Guía de la etapa 1: Databricks, conexión y modelo en Power BI

Pasos en orden para dejar `powerbi/practica2.pbix` con el modelo listo para las medidas. Las decisiones se justifican en el [README](../README.md); aquí está el **cómo**.

## A. Databricks (unos 10 min)

1. Entrar a Databricks Free Edition. En **SQL Warehouses**, encender el *Serverless Starter Warehouse*.
2. **SQL Editor:** pegar el bloque 1 de `sql/01_carga.sql`, de `USE CATALOG` a `CREATE VOLUME`, y ejecutarlo.
   - Si `USE CATALOG workspace` falla, buscar el nombre real en **Catalog** y reemplazar `workspace` con Buscar y reemplazar en todo el script: en `USE CATALOG` y en las 10 rutas `/Volumes/<catalogo>/practica2/datos/`. Haga lo mismo en `02_validacion.sql`.
3. **Catalog › workspace › practica2 › Volumes › datos › Upload to this volume:** arrastrar los 10 CSV de `practica2_datos/`. `fact_ventas.csv` pesa 52 MB.
4. Ejecutar **todo** `sql/01_carga.sql`. Al final, `SHOW TABLES` debe listar 10 tablas.
5. Ejecutar `sql/02_validacion.sql`:
   - Resultado 1: 10 filas en **OK**.
   - Resultado 2: 2 filas en **OK**.
   - Resultado 3: 7 controles en **0**.

   Tome captura de los tres resultados para `docs/` y llene la columna *Databricks* del README.
6. **SQL Warehouses › Connection details:** copiar *Server hostname* y *HTTP path*.
7. **Settings › Developer › Access tokens › Generate new token**, con duración de 90 días. Cópielo solo en Power BI. No lo guarde en ningún archivo del repo.

## B. Conexión en Power BI Desktop (unos 5 min)

1. **Inicio › Obtener datos › Más… › Azure Databricks.** Pegar hostname y HTTP path, y elegir **Importar**.
2. Autenticación: **Token de acceso personal** y pegar el token.
3. Navegador: `workspace › practica2`, marcar las 10 tablas y pulsar **Transformar datos**.
4. En Power Query, poner en **Número decimal fijo** (moneda) las columnas de montos, para que las sumas sean exactas:
   - `fact_ventas`: `precio_unitario`, `venta_bruta`, `descuento`, `venta_neta` y `costo`.
   - `fact_presupuesto`: `presupuesto_venta` y `presupuesto_margen`.
   - `dim_producto`: `precio_lista` y `costo_lista`.
   - `metas_bsc`: `meta` y `umbral_alerta` quedan en **Número decimal**, porque tienen 4 decimales.
5. **Cerrar y aplicar.** Guardar como `practica2/powerbi/practica2.pbix`.

## C. Relaciones (vista de modelo)

Primero borre las relaciones que Power BI detectó solo (**Administrar relaciones**). Luego cree estas 11. Todas son **uno a varios** (de la dimensión al hecho), con **filtro cruzado único** y activas:

| # | Tabla 1 | Columna | Tabla * | Columna |
|---|---|---|---|---|
| 1 | dim_fecha | fecha_sk | fact_ventas | fecha_sk |
| 2 | dim_tienda | tienda_sk | fact_ventas | tienda_sk |
| 3 | dim_producto | producto_sk | fact_ventas | producto_sk |
| 4 | dim_cliente | cliente_sk | fact_ventas | cliente_sk |
| 5 | dim_categoria | categoria_sk | dim_producto | categoria_sk |
| 6 | dim_fecha | fecha_sk | fact_presupuesto | fecha_sk |
| 7 | dim_tienda | tienda_sk | fact_presupuesto | tienda_sk |
| 8 | dim_categoria | categoria_sk | fact_presupuesto | categoria_sk |
| 9 | dim_tienda | tienda_sk | dim_empleado | tienda_sk |
| 10 | dim_empleado | empleado_sk | capacitacion | empleado_sk |
| 11 | dim_fecha | fecha_sk | capacitacion | fecha_sk |

**No** cree `dim_empleado → fact_ventas`, porque habría dos caminos de tienda a ventas. `metas_bsc` queda sin relaciones.

## D. Columnas calculadas

**En `dim_cliente`**, el segmento actual en cada versión (SCD2):
```DAX
segmento_actual =
LOOKUPVALUE (
    dim_cliente[segmento],
    dim_cliente[cliente_id], dim_cliente[cliente_id],
    dim_cliente[es_actual], TRUE ()
)
```

**En `dim_producto`**, la categoría para la jerarquía de producto:
```DAX
categoria = RELATED ( dim_categoria[nombre_categoria] )
```

## E. Fechas, jerarquías y orden

1. **dim_fecha:** clic derecho › **Marcar como tabla de fechas** › columna `fecha`.
2. `nombre_mes` › *Herramientas de columna* › **Ordenar por columna** › `mes`. Igual con `nombre_dia` › `dia_semana`.
3. **Jerarquías** (clic derecho en la primera columna › *Crear jerarquía*, y luego *Agregar a jerarquía*):
   - `dim_fecha` › **Calendario:** `anio` › `trimestre` › `nombre_mes` › `dia`.
   - `dim_tienda` › **Geografía:** `region` › `departamento` › `nombre_tienda`.
   - `dim_producto` › **Producto:** `categoria` › `subcategoria` › `nombre_producto`.

## F. Limpieza y formatos

- **Ocultar** (clic derecho › *Ocultar en la vista de informe*):
  - Todas las columnas `*_sk`, `ticket_origen_id` y `linea`.
  - En `fact_ventas` y `fact_presupuesto`, también las columnas numéricas: se usan solo a través de medidas.
  - En `dim_fecha`: `anio_mes` (opcional).
- **Formato de moneda:** formato personalizado `"Q" #,0.00` en los montos y en `precio_lista` y `costo_lista`.
- **Formato de porcentaje:** con 1 decimal en `meta` y `umbral_alerta` solo donde la unidad es porcentaje. Como en `metas_bsc` hay mezcla de unidades, mejor dejarlas en decimal y dar el formato en las medidas.
- **Tabla de medidas vacía:** *Inicio* › **Escribir datos** › nombre `_Medidas` › Cargar. Cuando el integrante 2 cree la primera medida en ella, se borra la columna de relleno y la tabla queda arriba con ícono de calculadora.

## G. Validación rápida (temporal, luego se borra)

En una página de prueba:
- **Tarjeta** con `Suma de venta_neta` → **11,419,895.04**.
- **Tarjeta** con `Suma de presupuesto_venta` → **12,183,875.00**.
- **Matriz** de `region` por `anio` con las dos sumas: las ventas y el presupuesto deben cambiar al filtrar tienda, categoría, mes y trimestre.
- **Tabla** con `dim_cliente[segmento]` y la suma de ventas, y otra con `segmento_actual`: el **total es el mismo** y cambia el reparto.
- **Tabla** de `nombre_tienda` por mes: *Quetzal Santa Elena* aparece desde julio de 2025.
- **Inicio › Actualizar:** debe terminar sin errores con el warehouse encendido.

Luego, en la vista de modelo, tome la captura `docs/modelo.png` y borre la página de prueba.

---

## Traspaso al integrante 2 (reglas para las medidas)

- **Granularidad:**
  - `fact_ventas` está por línea de ticket.
  - `fact_presupuesto` está por mes × tienda × categoría, con `fecha_sk` = día 1 del mes.
  - `capacitacion` está por curso × empleado.
- **Fecha de corte:** 2026-11-30. Las comparaciones contra el año anterior y contra el presupuesto usan solo meses con ventas: 2026 llega hasta noviembre.
- **Presupuesto en blanco con detalle de día o producto.** Patrón propuesto:
  ```DAX
  Presupuesto =
  IF (
      ISINSCOPE ( dim_fecha[dia] ) || ISFILTERED ( dim_fecha[fecha] )
          || ISFILTERED ( dim_producto[nombre_producto] ) || ISFILTERED ( dim_producto[subcategoria] ),
      BLANK (),
      CALCULATE (
          SUM ( fact_presupuesto[presupuesto_venta] ),
          TREATAS ( VALUES ( dim_producto[categoria_sk] ), fact_presupuesto[categoria_sk] )
      )
  )
  ```
  El `TREATAS` hace que un filtro de la jerarquía de producto por categoría también llegue al presupuesto.
- **Segmentos:** `dim_cliente[segmento]` es el segmento al comprar y `dim_cliente[segmento_actual]` el actual. La clave 0 (*Consumidor final*, *Sin identificar*) se excluye de *clientes activos* y de *identificados*.
- **Trampas:** Santa Elena abrió el 2025-07-01, así que no tiene año anterior completo. Las devoluciones (`es_devolucion = true`) traen montos y cantidades negativos.
- **Conexión (no secreta):** catálogo `workspace`, esquema `practica2`. El hostname y el HTTP path están en *Connection details* del warehouse. **El token nunca se comparte.**
