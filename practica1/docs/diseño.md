# Diseño dimensional: Data mart de ventas de Distribuidora Quetzal

Seminario de Sistemas 2 · Práctica 1 · Grupo 13

Jemima Solmaira Chavajay - 201801521
Kevin José de la Cruz Girón - 202010844
Jose Andres de Paz Benito - 202202525


---

## 1. Proceso de negocio y granularidad

**Proceso de negocio:** venta de productos en las tiendas de Distribuidora Quetzal.

**Granularidad:** cada fila de la tabla de hechos representa una línea de producto vendida en un ticket


## 2. Preguntas de negocio que el modelo responde

- ¿Cuánto se vendió (monto neto y unidades) por mes, trimestre y año?
- ¿Qué categorías y qué productos dentro de cada categoría generan más ventas?
- ¿Cómo se distribuyen las ventas por tienda, municipio, departamento y región?
- ¿Cuál es el ticket promedio por tienda?
- ¿Cuánto se otorgó en descuentos y en qué categorías?
- ¿Cuánto compran los clientes de cada segmento, tomando el segmento que tenían al momento de la compra y no el actual?

## 3. Matriz de bus

| Proceso | Fecha | Producto | Tienda | Cliente | Empleado | Promoción |
|---|:-:|:-:|:-:|:-:|:-:|:-:|
| **Ventas** (implementado) | X | X | X | X | X | |
| Inventario | X | X | X | | | |
| Devoluciones | X | X | X | X | X | |
| Turnos | X | | X | | X | |
| Promociones | X | X | X | | | X |

Solo el proceso de **Ventas** se implementa en esta práctica; los demás se diseñan únicamente en la matriz. Fecha, producto y tienda son las dimensiones que más procesos comparten.

- **Ventas:** mide las ventas y los descuentos aplicados en cada línea de venta. No utiliza la dimensión **Promoción** porque el monto del descuento ya se registra directamente en la línea.
- **Inventario:** mide las unidades contadas de cada producto en cada tienda durante cada día.
- **Devoluciones:** mide la cantidad de productos o paquetes retornados a cada tienda, por fecha.
- **Turnos:** registra los horarios de los empleados en cada tienda y fecha.
- **Promociones:** registra los descuentos realizados o programados, incluyendo su período de vigencia, la tienda y los productos a los que aplican.

## 4. Diagrama en estrella

![Diagrama en estrella](img/diagrama_estrella.png)

### Cómo leer el diagrama

- **PK** indica la clave primaria de una tabla; **FK**, una clave foránea que relaciona la tabla de hechos con una dimensión.
- `dw.fact_ventas` reúne las claves foráneas y las medidas del proceso: `cantidad`, `precio_unitario`, `descuento`, `monto_bruto` y `monto_neto`.

### Jerarquías

- **dim_producto:** categoría → subcategoría → producto
- **dim_tienda:** región → departamento → municipio → tienda
- **dim_fecha:** año → trimestre → mes → día

Las jerarquías están representadas por columnas dentro de cada dimensión, no por tablas separadas.

### dim_fecha

Se genera con `generate_series` e incluye al menos del 1 de enero de 2025 al 31 de diciembre de 2026, con día, mes, nombre del mes, trimestre, año y día de la semana. Su clave `fecha_sk` es un entero con formato AAAAMMDD.

### dim_cliente (SCD tipo 2)

El segmento del cliente cambia con el tiempo. Cada cambio crea una fila nueva con otra `cliente_sk`, y las columnas `fecha_inicio`, `fecha_fin` y `es_actual` indican en qué periodo estuvo vigente cada versión. Así, cada venta queda ligada al segmento que tenía el cliente al momento de la compra.

Las ventas sin cliente identificado apuntan a una fila especial (`cliente_codigo = 'SIN-CLIENTE'`, `segmento = 'Sin segmento'`), para no dejar llaves foráneas nulas.

### Dimensión degenerada

`ticket_numero` vive en la tabla de hechos y no tiene tabla propia: del ticket solo hace falta el número, y el resto de sus datos ya está en las dimensiones fecha, tienda, cliente y empleado. Sirve para agrupar las líneas de un mismo ticket y calcular el ticket promedio.

## 5. Tabla de medidas

| Medida | Tipo de dato | Fórmula | Clasificación | Justificación |
|---|---|---|---|---|
| `cantidad` | `INT` (CHECK > 0) | directa del origen | Aditiva | Se puede sumar porque cada línea aporta unidades vendidas, la suma es el total de unidades por producto, tienda, cliente o mes. |
| `precio_unitario` | `NUMERIC(10,2)` (CHECK ≥ 0) | directa del origen | No aditiva | No se puede sumar porque es el precio de una sola unidad al momento de la compra, sumar precios de productos distintos no representa nada. Se usa por línea o se promedia. |
| `descuento` | `NUMERIC(10,2)` (DEFAULT 0, CHECK ≥ 0) | monto en Q por línea | Aditiva | Se puede sumar porque es un monto en quetzales por línea, la suma es el total descontado por categoría, tienda o periodo. |
| `monto_bruto` | `NUMERIC(12,2)` | `cantidad * precio_unitario` | Aditiva | Se puede sumar porque cada línea es cantidad por precio, la suma es el valor vendido antes de descuentos. |
| `monto_neto` | `NUMERIC(12,2)` | `monto_bruto - descuento` | Aditiva | Se puede sumar porque es el bruto menos el descuento, ambos aditivos, su suma es el ingreso real por cualquier dimensión y nivel de tiempo. |
| Ticket promedio | no se almacena | `SUM(monto_neto) / COUNT(DISTINCT ticket_numero)` | No aditiva | No se puede sumar porque es una razón pero promediar el de dos tiendas no da el promedio global. Se calcula al consultar. |

**Medidas semiaditivas:** este hecho no tiene ninguna. Un ejemplo sería el saldo de inventario (proceso Inventario de la matriz): se suma entre tiendas y productos, pero no a lo largo del tiempo, porque sumar el saldo del lunes con el del martes no tiene sentido.



## 6. Estrella vs copo de nieve


El modelo en estrella fue usado debido a que tenemos desnormalizacion en las tablas, donde podemos ver que las categorias y subcategorias conviven en la misma tabla. Esto nos da una ventaja al momento de realizar consultas, donde ganaremos eficiencia y serán simples de armar; sin embargo, esto también generará que el texto se repita pero es algo que se puede tolerar. Un copo de nieve tendría una mejor jerarquia y orden pero implica consultas más complejas y menor eficiencia.


## 7. Justificación de las dimensiones (opcional)

| Dimensión | Pregunta de negocio que responde |
|---|---|
| `dim_fecha` | Ventas por mes, trimestre y año |
| `dim_producto` | Categorías y productos que más venden; descuentos por categoría |
| `dim_tienda` | Ventas por tienda, municipio, departamento y región; ticket promedio por tienda |
| `dim_cliente` | Compras por segmento vigente al momento de la compra |
| `dim_empleado` | Ventas por empleado que cobró (se incluye porque el ticket lo registra) |