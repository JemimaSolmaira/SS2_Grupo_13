# Seminario de Sistemas 2 — Kit de inicio del proyecto

Base transaccional de origen (PostgreSQL 16) y simulador de transacciones para el proyecto del laboratorio. Es la **fuente** de la que su plataforma de datos extrae: no se modela ni se transforma aquí.

> Los datos son **sintéticos**. La estructura se inspira en registros públicos de Guatemala (INE, Banguat, MINEDUC, INSIVUMEH, MAGA), pero ninguna cifra representa estadísticas reales. No saque conclusiones sobre el país a partir de ellos.

## 1. Levantar la base

Requisitos: Docker Desktop (o Docker Engine) con Docker Compose v2.

```bash
cp .env.example .env          # edite DOMINIO con el dominio que le tocó
docker compose up -d
docker compose logs -f fuente # espere el mensaje "database system is ready to accept connections"
```

La primera vez, el contenedor crea el esquema, carga los datos y crea el simulador (tarda menos de un minuto). Para empezar de cero, con los datos originales:

```bash
docker compose down -v && docker compose up -d
```

## 2. Conexión

| Desde | Host | Puerto | Base | Usuario | Clave |
|---|---|---|---|---|---|
| Su máquina (DBeaver, psql, Python) | `localhost` | `5433` | `fuente` | `fuente` | `fuente_ss2` |
| Contenedores de su proyecto (Airflow) en la red `ss2_red` | `fuente` | `5432` | `fuente` | `fuente` | `fuente_ss2` |
| Contenedores fuera de `ss2_red` | `host.docker.internal` | `5433` | `fuente` | `fuente` | `fuente_ss2` |

Para que los contenedores de Airflow vean la base por su nombre, declare la red en el `docker-compose.yml` de su proyecto y agréguela a los servicios de Airflow:

```yaml
networks:
  ss2_red:
    external: true
```

Las tablas de negocio están en el esquema **`oltp`**. El esquema **`sim`** pertenece al simulador: no lo extraiga.

## 3. Simulador de transacciones

Genera inserciones, actualizaciones y borrados como lo haría el sistema en producción.

```bash
# Una ráfaga de N operaciones
docker compose exec fuente psql -U fuente -d fuente -c "CALL sim.simular(50);"

# Simulación continua (20 operaciones cada 60 segundos; se ajusta en .env)
docker compose --profile simulador up -d
docker compose --profile simulador stop simulador
```

Mezcla aproximada por operación: 65 % inserciones, 23 % actualizaciones de hechos, 7 % cambios en entidades descriptivas (por ejemplo, el segmento de un cliente o el tamaño de una empresa) y 5 % borrados. Cada operación queda en `sim.bitacora`; `sim.resumen` la agrupa por hora.

`sim.simular` también se puede llamar desde Airflow (por ejemplo, con `SQLExecuteQueryOperator`) para generar cambios antes de una carga.

## 4. Lo que debe saber de la fuente

- **Marca de agua.** Todas las tablas tienen `creado_en` y `actualizado_en`. Un trigger actualiza `actualizado_en` en cada `UPDATE`, así que sirve como marca de agua para la extracción incremental.
- **Borrados físicos.** El sistema borra filas (`DELETE`), por ejemplo un ticket anulado o una partida anulada. Una extracción por marca de agua **no ve los borrados**. Decida qué hace al respecto y documéntelo en su ADR; en la Fase 2 el CDC resuelve este problema.
- **Calidad de datos.** Como en cualquier sistema real, hay valores nulos, fuera de rango, con mayúsculas, espacios o acentos inconsistentes, y fechas incoherentes, tanto en los datos históricos como en lo que genera el simulador. Encontrarlos y tratarlos es parte del trabajo.
- **Historia de atributos.** La base guarda solo el valor **actual** de cada atributo descriptivo. Si su data warehouse no captura los cambios desde la primera carga, esa historia se pierde.
- **Fase 2.** La base ya corre con `wal_level=logical` y tiene la publicación `ss2_publicacion`. No la borre.

## 5. Dominios

Periodo de los datos históricos: 1 de enero de 2024 al 30 de noviembre de 2026. Todos los dominios incluyen `oltp.departamento` (22) y `oltp.municipio` (52).

### estadisticas_vitales — Registro civil de nacimientos y defunciones

| Tabla | Filas | Contenido |
|---|---|---|
| `oficina_registro` | 52 | Oficina del registro civil; `tipo` y `modalidad` (Presencial o Digital, cambia en el tiempo) |
| `establecimiento_salud` | 68 | Hospital, centro, puesto de salud o privado; `nivel_atencion` (cambia) |
| `causa_defuncion` | 13 | Código CIE-10, descripción y capítulo |
| `nacimiento` | 18 000 | Partida de nacimiento: fechas de ocurrencia y de registro, oficina, residencia, establecimiento (nulo si fue en casa), sexo, peso, semanas, tipo y vía de parto, asistencia, edad de la madre, estado |
| `defuncion` | 8 000 | Partida de defunción: fechas, oficina, residencia, establecimiento, sexo, edad, causa, sitio, asistencia médica, estado |

### comercio_exterior — Declaraciones aduaneras

| Tabla | Filas | Contenido |
|---|---|---|
| `pais` | 20 | País de origen o destino, región y acuerdo comercial (cambia) |
| `aduana` | 8 | Aduana, tipo (marítima, terrestre o aérea) y departamento |
| `producto_sac` | 22 | Código arancelario SAC, capítulo y sección |
| `empresa` | 160 | Exportador o importador; `tamano` (cambia) y sector |
| `tipo_cambio` | 1 065 | Tasa de referencia diaria (GTQ por USD) |
| `declaracion` | 8 500 | DUA: fecha, exportación o importación, empresa, aduana, país, régimen, medio de transporte, estado |
| `declaracion_linea` | 19 023 | Líneas de la DUA: producto, peso neto, unidad, valor FOB, flete y seguro en USD |

### educacion — Matrícula y resultados

| Tabla | Filas | Contenido |
|---|---|---|
| `establecimiento` | 90 | Centro educativo: sector, área y jornada (sector y jornada cambian) |
| `grado` | 11 | Grados de primaria, básico y diversificado |
| `area_curricular` | 4 | Matemáticas, Comunicación y Lenguaje, Ciencias Naturales y Ciencias Sociales |
| `estudiante` | 3 200 | Código personal, sexo, fecha de nacimiento y residencia |
| `inscripcion` | 8 471 | Estudiante, establecimiento, grado, ciclo (2024 a 2026; el simulador abre 2027), estado final |
| `calificacion` | 131 712 | Nota por inscripción, área curricular y bimestre |

### clima_agricultura — Estaciones meteorológicas y precios de mercado

| Tabla | Filas | Contenido |
|---|---|---|
| `estacion` | 26 | Estación, municipio, altitud, tipo (Convencional o Automática, cambia) y si está activa |
| `lectura_diaria` | 27 299 | Temperatura máxima y mínima, precipitación, humedad relativa y viento por estación y día |
| `mercado` | 5 | Mercado mayorista o minorista |
| `producto_agricola` | 15 | Producto, categoría y unidad de medida |
| `precio_mercado` | 33 223 | Precio mínimo, máximo y frecuente por mercado, producto y día (lunes, miércoles y viernes) |

### retail — Distribuidora Quetzal

| Tabla | Filas | Contenido |
|---|---|---|
| `tienda` | 12 | Tienda, municipio, formato (Express, Estándar o Super) y fecha de apertura |
| `categoria`, `subcategoria` | 6, 17 | Jerarquía de productos |
| `producto` | 51 | Producto, marca, subcategoría y `precio_lista` (cambia) |
| `cliente` | 450 | Cliente y `segmento` (Básico, Frecuente o Premium; cambia) |
| `empleado` | 48 | Cajero o supervisor de una tienda |
| `ticket` | 21 000 | Venta: fecha y hora, tienda, cliente (opcional), empleado, medio de pago, estado (Pagado o Devuelto) |
| `ticket_detalle` | 57 925 | Producto, cantidad, precio unitario y descuento |

## 6. Problemas comunes

- **`Defina DOMINIO en el archivo .env`**: falta el archivo `.env` o la variable.
- **El puerto 5433 está ocupado**: cambie `FUENTE_PUERTO` en `.env`.
- **Cambié de dominio y sigo viendo el anterior**: los scripts solo corren con el volumen vacío. Use `docker compose down -v`.
- **Llamé al simulador desde Airflow y no aparecen cambios**: la tarea debe confirmar la transacción (autocommit o commit explícito).
