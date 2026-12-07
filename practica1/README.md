# Práctica 1 — Data Mart de Ventas (Distribuidora Quetzal)

Implementación del primer data mart de ventas en **PostgreSQL 16** (Docker): modelo en estrella, dimensión cliente SCD tipo 2, dimensión fecha completa y 5 consultas OLAP.

## Requisitos

- Docker Desktop
- Docker Compose v2
- Git

## Levantar el entorno

Desde la carpeta `practica1/`:

```bash
docker compose up -d
```

Verificar que el contenedor esté listo:

```bash
docker compose exec db psql -U quetzal -d dw_quetzal -c "select version();"
```

## Orden de scripts

Al iniciar el contenedor por primera vez (con el volumen vacío), PostgreSQL ejecuta automáticamente los scripts montados en `/docker-entrypoint-initdb.d` en este orden:

1. `sql/01_ddl.sql` — creación del esquema y tablas (modelo estrella).
2. `sql/02_carga.sql` — carga de datos.
3. `sql/03_olap.sql` — consultas OLAP.

> Los scripts de inicialización solo se ejecutan cuando el volumen está vacío.

## Ver resultados de las consultas OLAP

```bash
docker compose exec db psql -U quetzal -d dw_quetzal -f /sql/03_olap.sql
```

## Reiniciar desde cero

Para reejecutar los scripts desde un estado limpio:

```bash
docker compose down -v
docker compose up -d
```

## Datos de conexión

| Campo | Valor |
|---|---|
| Host | `localhost` |
| Puerto | `5432` |
| Base de datos | `dw_quetzal` |
| Usuario | `quetzal` |
| Contraseña | `quetzal` |

## Consultas OLAP (capturas)

Cada consulta de `sql/03_olap.sql` lleva encima un comentario con la pregunta de negocio que responde y la operación OLAP que aplica (ver también `docs/diseno.pdf`).

| # | Operación | Qué muestra | Captura |
|---|---|---|---|
| 1 | Roll-up | Monto neto, unidades y tickets por año → trimestre → mes en una sola consulta (`ROLLUP`) | ![Consulta 1](docs/img/consulta1.png) |
| 2 | Drill-down | 2a: ventas por categoría. 2b: detalle por producto dentro de la categoría Limpieza | ![Consulta 2a](docs/img/consulta2_1.png) ![Consulta 2b](docs/img/consulta2_2.png) |
| 3 | Slice | Año 2026 fijo: ventas por región → departamento → municipio → tienda y ticket promedio | ![Consulta 3](docs/img/consulta3.png) |
| 4 | Dice | Departamentos Guatemala y Escuintla × categorías Bebidas, Snacks y Lácteos × 4.º trimestre 2025: ventas y descuentos | ![Consulta 4](docs/img/consulta4.png) |
| 5 | SCD tipo 2 | 5a: ventas por segmento al momento de la compra comparadas con el segmento actual. 5b: versiones de los clientes que cambiaron de segmento | ![Consulta 5a](docs/img/consulta5_1.png) ![Consulta 5b](docs/img/consulta5_2.png) |
