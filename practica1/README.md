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

> Pendiente: agregar las capturas entregadas por el Integrante C en `docs/img/`.

| # | Consulta | Captura |
|---|---|---|
| 1 | *(pendiente)* | ![Consulta 1](docs/img/consulta1.png) |
| 2 | *(pendiente)* | ![Consulta 2](docs/img/consulta2.png) |
| 3 | *(pendiente)* | ![Consulta 3](docs/img/consulta3.png) |
| 4 | *(pendiente)* | ![Consulta 4](docs/img/consulta4.png) |
| 5 | *(pendiente)* | ![Consulta 5](docs/img/consulta5.png) |
