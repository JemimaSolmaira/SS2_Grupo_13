# Práctica 2 — Analítica en Power BI: KPIs, DAX y Balanced Scorecard

Seminario de Sistemas 2 · Sección P 

- 201801521	- Jemima Solmaira - Chavajay
- 202010844	- Kevin José de la Cruz Girón
- 202202525	- Jose Andres de Paz Benito

Tablero ejecutivo sobre el data mart de ventas de **Distribuidora Quetzal**, publicado en Databricks Free Edition (Unity Catalog) y consumido desde Power BI Desktop en modo importación.

| Archivo | Contenido |
|---|---|
| [`sql/01_carga.sql`](sql/01_carga.sql) | Esquema `practica2`, volumen y una tabla Delta tipada y comentada por cada CSV del kit |
| [`sql/02_validacion.sql`](sql/02_validacion.sql) | Conteos de filas, las dos sumas de control del kit y controles de llaves del modelo |
| `powerbi/practica2.pbix` | Modelo semántico, medidas y tablero |
| `docs/modelo.png` | Vista de modelo de Power BI |
| `docs/medidas.md` | Medidas DAX con su fórmula y tres explicaciones de contexto de filtro |
| `docs/hallazgos.md` | Tres hallazgos de negocio con cifra, página y recomendación |

Los CSV del kit (`ss2-practica2-datos.zip`, de UEDI) **no se versionan** ([`.gitignore`](.gitignore)) y no se modifican.

---

## 1. Carga en Databricks

1. En el SQL Editor, con el SQL warehouse encendido, ejecutar el bloque 1 de `sql/01_carga.sql`. Crea el esquema `workspace.practica2` y el volumen `workspace.practica2.datos`. En Free Edition el catálogo de la cuenta es `workspace`.
2. Subir los 10 CSV sin modificar al volumen: **Catalog › workspace › practica2 › Volumes › datos › Upload to this volume**.
3. Ejecutar el resto de `sql/01_carga.sql`. Cada tabla se crea con `CREATE OR REPLACE TABLE`, con tipos y comentarios explícitos, y se llena con `INSERT … SELECT` desde `read_files`. El esquema del CSV va declarado, para que nada se infiera, y `mode => 'FAILFAST'` hace fallar la carga si alguna fila no respeta los tipos. El script es idempotente.
4. Ejecutar `sql/02_validacion.sql`. Todas las filas deben decir **OK** y todos los controles, **0**.

**Tipos.**
- Llaves, conteos y horas: `INT`. `ticket_id` y `ticket_origen_id`: `BIGINT`.
- Montos en quetzales: `DECIMAL(12,2)`, nunca `DOUBLE`, para que las sumas sean exactas.
- Metas y umbrales: `DECIMAL(10,4)`, porque vienen como fracción (0.012 = 1.2 %).
- Fechas: `DATE`. Banderas: `BOOLEAN`.

**Resultado de la validación.**

| Control | Esperado (README del kit) | CSV originales | Databricks (`02_validacion.sql`) |
|---|---:|---:|---:|
| Filas de `fact_ventas` | 686,150 | 686,150 | 686,150 ✔ |
| `SUM(venta_neta)` | 11,419,895.04 | 11,419,895.04 | 11,419,895.04 ✔ |
| `SUM(presupuesto_venta)` | 12,183,875.00 | 12,183,875.00 | 12,183,875.00 ✔ |

En Databricks, los conteos de las 10 tablas dan **OK** y los 7 controles adicionales dan **0**: llaves, integridad, granularidad del presupuesto, una versión actual por cliente y `venta_neta = venta_bruta − descuento`. La salida completa está en [`docs/validacion_databricks.txt`](docs/validacion_databricks.txt).

## 2. Conexión desde Power BI

1. En Databricks: **SQL Warehouses › (warehouse) › Connection details**. Copiar *Server hostname* y *HTTP path*. No son secretos.
2. En Power BI Desktop: **Obtener datos › Azure Databricks** (sirve también para cuentas en AWS). Pegar hostname y HTTP path. Elegir **Importar**.
3. Autenticación: **Token de acceso personal**. El token se genera en *Settings › Developer › Access tokens* y Power BI lo guarda en su almacén de credenciales, no dentro del `.pbix`. **El token no se escribe en el repositorio, en el README ni en capturas.**
4. En el navegador: `workspace › practica2`, marcar las 10 tablas y cargar.
5. Antes de cada presentación: encender el warehouse y pulsar **Actualizar**.

**Importación frente a DirectQuery.** Con importación, Power BI guarda una copia comprimida de las tablas y los visuales responden en memoria sin encender el warehouse. A cambio, los datos solo cambian al actualizar. Con DirectQuery, cada visual mandaría SQL al warehouse en cada interacción: los datos estarían al día, pero el warehouse tendría que estar encendido siempre, cada clic gastaría cuota y algunas funciones de DAX y de inteligencia de tiempo quedarían limitadas o serían más lentas.

## 3. Modelo semántico

![Modelo](docs/modelo.png)

### Relaciones

Todas las relaciones son **uno a muchos, de la dimensión hacia el hecho, con filtro en una sola dirección**. No hay relaciones bidireccionales ni muchos a muchos.

| Desde (1) | Hacia (*) | Columna |
|---|---|---|
| `dim_fecha` | `fact_ventas` | `fecha_sk` |
| `dim_tienda` | `fact_ventas` | `tienda_sk` |
| `dim_producto` | `fact_ventas` | `producto_sk` |
| `dim_cliente` | `fact_ventas` | `cliente_sk` (versión SCD2) |
| `dim_categoria` | `dim_producto` | `categoria_sk` |
| `dim_fecha` | `fact_presupuesto` | `fecha_sk` (primer día del mes) |
| `dim_tienda` | `fact_presupuesto` | `tienda_sk` |
| `dim_categoria` | `fact_presupuesto` | `categoria_sk` |
| `dim_tienda` | `dim_empleado` | `tienda_sk` |
| `dim_empleado` | `capacitacion` | `empleado_sk` |
| `dim_fecha` | `capacitacion` | `fecha_sk` |

- `fact_ventas[empleado_sk]` **no se relaciona** con `dim_empleado`. Si se relacionara, habría dos caminos de `dim_tienda` a `fact_ventas`: el directo y el que pasa por el empleado. Ese camino sería ambiguo, y ningún indicador pide ventas por empleado.
- `metas_bsc` queda **desconectada**: es una tabla de parámetros que leen las medidas de semáforo.

### Granularidad del presupuesto

`fact_presupuesto` está por **mes × tienda × categoría**, y su `fecha_sk` es el primer día del mes. Por eso se relaciona directamente con `dim_fecha`.

- Los filtros de **mes, trimestre y año** llegan a los dos hechos por `dim_fecha`.
- Los de **tienda** llegan por `dim_tienda`.
- Los de **categoría** llegan por dos caminos: `dim_categoria → dim_producto → fact_ventas` y `dim_categoria → fact_presupuesto`.

Así, ventas y presupuesto se comparan por tienda, categoría, mes, trimestre y año.

**Si se filtra por día o por producto.** El presupuesto no tiene ese detalle, así que un número ahí sería engañoso:
- Por **día**, todo el presupuesto del mes caería en el día 1.
- Por **producto** o **subcategoría**, se vería el de toda la categoría.

Por eso las medidas de presupuesto devuelven **blanco** cuando el contexto tiene un día, un producto o una subcategoría (`ISINSCOPE` / `ISFILTERED`). La categoría de la jerarquía de producto se traslada al presupuesto con `TREATAS`, para que también filtre cuando el usuario la usa desde `dim_producto`. El detalle está en `docs/medidas.md`.

### Cliente SCD tipo 2

`fact_ventas` se relaciona con la **llave sustituta** `cliente_sk`, que identifica la versión del cliente vigente al comprar:
- `dim_cliente[segmento]` es el **segmento al comprar**.
- La columna calculada `dim_cliente[segmento_actual]` copia en cada versión el segmento de la versión con `es_actual = true` del mismo `cliente_id`. Así se ven las ventas por el **segmento actual** sin duplicar filas.

La clave 0, *Consumidor final*, tiene una sola versión, con segmento *Sin identificar*, y se conserva tal cual.

### Orden y limpieza

- **Fechas:** `dim_fecha` está marcada como tabla de fechas, con la columna `fecha`. Tiene la jerarquía año › trimestre › mes › día, y `nombre_mes` se ordena por `mes` (y `nombre_dia` por `dia_semana`).
- **Jerarquías:** tienda (región › departamento › tienda) y producto (categoría › subcategoría › producto). La categoría se lleva a `dim_producto` con `RELATED`.
- **Columnas ocultas:** las llaves (`*_sk`), `ticket_origen_id`, `linea` y las columnas numéricas de los hechos, que solo se consumen con medidas.
- **Formatos:** moneda `Q #,0.00` y porcentajes con un decimal.
- **Medidas:** todas están en la tabla `_Medidas`, organizada en carpetas.

---

## 4. Medidas y semáforos

Las medidas son explícitas y están en `_Medidas`; sus fórmulas y tres explicaciones de contexto de filtro están en [`docs/medidas.md`](docs/medidas.md).

Los estados se calculan con la meta, el umbral y el sentido de `metas_bsc`. En las tarjetas se muestran con símbolo y color (✅ Cumple, ⚠️ Alerta, ❌ Incumple), para que se lean sin depender del color.

## 5. Tablero

### Resumen ejecutivo
Ventas YTD, variación contra el año anterior, margen %, cumplimiento del presupuesto y tendencia mensual.

![Resumen ejecutivo](docs/capturas/01_resumen.png)

### Balanced Scorecard
Las cuatro perspectivas, los 10 indicadores y su tendencia por trimestre.

![Balanced Scorecard](docs/capturas/02_scorecard.png)

### Tiendas y categorías
Drill-down por región, departamento y tienda, ranking de cumplimiento y margen por categoría.

![Tiendas y categorías](docs/capturas/03_tiendas_categorias.png)

### Detalle de tienda
Se llega con clic derecho sobre una tienda › **Drill through** › **Detalle de tienda**.

![Detalle de tienda](docs/capturas/04_detalle_tienda.png)

### Cierre del año
Ventas reales de 2026, proyección de diciembre y comparación con el presupuesto anual y con 2025.

![Cierre del año](docs/capturas/05_cierre.png)

## 6. Hallazgos

Los tres hallazgos, con cifra, página y recomendación, están en [`docs/hallazgos.md`](docs/hallazgos.md).