# Diccionario de datos — Data Mart `comercio_exterior` (Grupo 13)

> Generado a partir del DDL (`transformacion/02_marts_ddl.sql`). Granularidad del hecho principal: **una línea de declaración aduanera (DUA + número de línea)**.

## marts.dim_fecha
Dimensión calendario diaria (2024-2027).

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| fecha_sk | integer | NO | PK. Llave sustituta `YYYYMMDD`. |
| fecha | date | NO | Fecha calendario (llave natural), UNIQUE. |
| anio | smallint | NO | Año. |
| mes | smallint | NO | Mes (1-12). |
| nombre_mes | varchar(15) | NO | Nombre del mes. |
| trimestre | smallint | NO | Trimestre (1-4). |
| dia_semana | smallint | NO | Día de semana (0=domingo .. 6=sábado). |
| nombre_dia | varchar(15) | NO | Nombre del día. |

## marts.dim_geografia
Municipio -> departamento -> región. Tipo 1.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| geografia_sk | integer (identity) | NO | PK sustituta. |
| municipio_id | integer | NO | Llave natural (`oltp.municipio.id`), UNIQUE. |
| municipio | varchar(60) | NO | Nombre municipio. |
| departamento_id | integer | NO | Id departamento. |
| departamento | varchar(60) | NO | Nombre departamento. |
| region | varchar(30) | NO | Región del departamento. |

## marts.dim_pais
Dimensión país. **SCD Tipo 2** por `acuerdo_comercial`.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| pais_sk | bigint (identity) | NO | PK sustituta (versión). |
| pais_id | integer | NO | Llave natural (`oltp.pais.id`). |
| codigo_iso | varchar(3) | NO | Código ISO. |
| nombre | varchar(60) | NO | Nombre del país. |
| region | varchar(30) | NO | Región del país. |
| acuerdo_comercial | varchar(30) | NO | **Atributo SCD2** (acuerdo comercial vigente). |
| vigente_desde | date | NO | Inicio de vigencia de la versión. |
| vigente_hasta | date | NO | Fin de vigencia (exclusiva). `9999-12-31` si actual. |
| es_actual | boolean | NO | Indica versión vigente. |

## marts.dim_empresa
Dimensión empresa. **SCD Tipo 2** por `tamano`.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| empresa_sk | bigint (identity) | NO | PK sustituta (versión). |
| empresa_id | integer | NO | Llave natural (`oltp.empresa.id`). |
| codigo | varchar(10) | NO | Código de empresa. |
| razon_social | varchar(120) | NO | Razón social. |
| municipio_id | integer | NO | Municipio de la empresa. |
| tamano | varchar(15) | NO | **Atributo SCD2** (Micro/Pequeña/Mediana/Grande). |
| sector | varchar(20) | NO | Sector económico. |
| vigente_desde | date | NO | Inicio de vigencia. |
| vigente_hasta | date | NO | Fin de vigencia (exclusiva). `9999-12-31` si actual. |
| es_actual | boolean | NO | Indica versión vigente. |

## marts.dim_producto_sac
Producto SAC. Tipo 1.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| producto_sk | integer (identity) | NO | PK sustituta. |
| producto_id | integer | NO | Llave natural (`oltp.producto_sac.id`), UNIQUE. |
| codigo_sac | varchar(10) | NO | Código SAC. |
| descripcion | varchar(100) | NO | Descripción del producto. |
| capitulo | varchar(60) | NO | Capítulo SAC. |
| seccion | varchar(40) | NO | Sección SAC. |

## marts.dim_capitulo_sac
Dimensión conformada de capítulo SAC (para metas). Tipo 1.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| capitulo_sk | integer (identity) | NO | PK sustituta. |
| capitulo | varchar(60) | NO | Capítulo SAC (llave natural), UNIQUE. |

## marts.dim_aduana
Aduana. Tipo 1.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| aduana_sk | integer (identity) | NO | PK sustituta. |
| aduana_id | integer | NO | Llave natural (`oltp.aduana.id`), UNIQUE. |
| codigo | varchar(5) | NO | Código de aduana. |
| nombre | varchar(80) | NO | Nombre. |
| tipo | varchar(20) | NO | Tipo (Maritima/Terrestre/Aerea/Postal). |
| departamento_id | integer | NO | Departamento de ubicación. |

## marts.dim_medio_transporte
Medio de transporte. Tipo 1. Incluye miembro `Desconocido`.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| transporte_sk | integer (identity) | NO | PK sustituta. |
| medio_transporte | varchar(15) | NO | Medio normalizado (Marítimo/Terrestre/Aéreo/Desconocido), UNIQUE. |

## marts.fact_operacion_comercio
Hecho principal. **1 fila = 1 línea de declaración aduanera**.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| linea_id | integer | NO | PK / llave de negocio (`declaracion_linea.id`), usada para MERGE incremental. |
| fecha_sk | integer | NO | FK -> `dim_fecha`. Fecha de aceptación. |
| geografia_sk | integer | NO | FK -> `dim_geografia` (municipio de la empresa). |
| pais_sk | bigint | NO | FK -> `dim_pais` (versión SCD2 vigente a la fecha de aceptación). |
| empresa_sk | bigint | NO | FK -> `dim_empresa` (versión SCD2 vigente a la fecha de aceptación). |
| producto_sk | integer | NO | FK -> `dim_producto_sac`. |
| aduana_sk | integer | NO | FK -> `dim_aduana`. |
| transporte_sk | integer | NO | FK -> `dim_medio_transporte`. |
| numero_dua | varchar(20) | NO | Degenerado. Número de DUA. |
| numero_linea | smallint | NO | Degenerado. Número de línea. |
| tipo_operacion | varchar(15) | NO | Degenerado. Exportación/Importación. |
| regimen | varchar(15) | NO | Degenerado. Régimen. |
| estado | varchar(15) | NO | Degenerado. Estado de la declaración. |
| valor_fob_usd | numeric(16,2) | NO | Medida aditiva. Valor FOB USD. |
| flete_usd | numeric(14,2) | SI | Medida aditiva. Flete USD. |
| seguro_usd | numeric(14,2) | SI | Medida aditiva. Seguro USD. |
| peso_neto_kg | numeric(14,2) | SI | Medida aditiva. Peso neto kg (NULL si dato faltante/0). |
| tasa_cambio | numeric(8,5) | SI | **No aditiva**. Tasa de referencia del día de aceptación. |
| valor_fob_gtq | numeric(18,2) | SI | Medida aditiva derivada: `valor_fob_usd * tasa_cambio`. |
| actualizado_origen | timestamptz | NO | Marca para carga incremental (`GREATEST` línea/declaración). |

## marts.fact_meta_exportacion
Meta de exportación. **1 fila = mes × capítulo SAC**.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| meta_id | bigint (identity) | NO | PK sustituta. |
| fecha_sk | integer | NO | FK -> `dim_fecha` (primer día del mes). |
| capitulo_sk | integer | NO | FK -> `dim_capitulo_sac`. |
| meta_fob_usd | numeric(16,2) | NO | Meta FOB USD del mes/capítulo. |

UNIQUE (`fecha_sk`, `capitulo_sk`).

## marts.fact_tipo_cambio
Tipo de cambio diario. **1 fila = 1 día**.

| Columna | Tipo | Nulo | Descripción |
|---|---|---:|---|
| fecha_sk | integer | NO | PK / FK -> `dim_fecha`. |
| fecha | date | NO | Fecha (natural), UNIQUE. |
| tasa_referencia | numeric(8,5) | NO | Tasa de referencia (no aditiva). |
| actualizado_en | timestamptz | NO | Marca de actualización origen. |

---

## Valores aceptados (verificados por `calidad/03_categorias.sql`)

| Tabla.columna | Valores aceptados | Origen de la regla |
|---|---|---|
| `fact_operacion_comercio.tipo_operacion` | `Exportación`, `Importación` | Fuente |
| `fact_operacion_comercio.estado` | `Aceptada`, `Rectificada` | Fuente. El simulador marca `Rectificada` al corregir un FOB; las DUAs anuladas se **borran** físicamente, así que no tienen estado (ver ADR, borrados) |
| `fact_operacion_comercio.regimen` | `Definitivo`, `Temporal`, `Zona franca` | Fuente |
| `dim_empresa.tamano` | `Micro`, `Pequeña`, `Mediana`, `Grande` | Fuente (atributo SCD2) |
| `dim_medio_transporte.medio_transporte` | `Marítimo`, `Terrestre`, `Aéreo`, `Desconocido` | Staging normaliza variantes de escritura; lo no reconocido va a `Desconocido` (`transporte_sk = -1`) |
| `dim_aduana.tipo` | `Marítima`, `Terrestre`, `Aérea` | Fuente |
| `dim_pais.acuerdo_comercial` | Texto no vacío (p. ej. `Ninguno`, `Acuerdo de alcance parcial`) | Fuente (atributo SCD2) |

## Unidades y moneda

- Montos `*_usd`: dólares estadounidenses, valor FOB, 2 decimales.
- `valor_fob_gtq`: quetzales, `ROUND(valor_fob_usd * tasa_cambio, 2)`.
- `tasa_cambio` / `tasa_referencia`: quetzales por dólar (GTQ/USD) del día de aceptación de la DUA; si ese día no tiene tasa, se usa la última anterior.
- `peso_neto_kg`: kilogramos; la fuente usa `0` para "sin dato", que staging convierte en `NULL`.
- `meta_fob_usd`: dólares, meta mensual; ver supuestos en `README.md`.

## Linaje: de dónde sale cada tabla de marts

| Tabla de marts | Staging de origen | Script | Carga |
|---|---|---|---|
| `dim_fecha` | (generada) | `03_dimensiones.sql` | `generate_series` 2024-01-01 a 2027-12-31, `ON CONFLICT DO NOTHING` |
| `dim_geografia` | `stg_municipio` ⨝ `stg_departamento` | `03_dimensiones.sql` | `MERGE` por `municipio_id` (tipo 1) |
| `dim_producto_sac` | `stg_producto_sac` | `03_dimensiones.sql` | `MERGE` por `producto_id` (tipo 1) |
| `dim_capitulo_sac` | `stg_producto_sac` (capítulos distintos) | `03_dimensiones.sql` | `MERGE` por `capitulo` (dimensión conformada con metas) |
| `dim_aduana` | `stg_aduana` | `03_dimensiones.sql` | `MERGE` por `aduana_id` (tipo 1) |
| `dim_medio_transporte` | `stg_declaracion.medio_transporte` | `03_dimensiones.sql` | `MERGE` por valor normalizado + miembro `Desconocido` |
| `dim_empresa` | `stg_empresa` | `04_scd2.sql` | 2 `MERGE` (cierra versión / inserta nueva) por cambio de `tamano` |
| `dim_pais` | `stg_pais` | `04_scd2.sql` | 2 `MERGE` por cambio de `acuerdo_comercial` |
| `fact_operacion_comercio` | `stg_declaracion_linea` ⨝ `stg_declaracion` ⨝ `stg_tipo_cambio` | `05_hechos.sql` | `MERGE` incremental por `linea_id`, solo filas con `actualizado_origen` mayor al máximo ya cargado |
| `fact_tipo_cambio` | `stg_tipo_cambio` | `05_hechos.sql` | `MERGE` por `fecha_sk` |
| `fact_meta_exportacion` | `stg_metas` ← `raw.metas` ← `datos/metas.csv` | `06_metas.sql` | `MERGE` por (`fecha_sk`, `capitulo_sk`) |
