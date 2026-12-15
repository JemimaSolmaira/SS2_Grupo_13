# Modelo dimensional (referencia para `modelo.pdf`) — comercio_exterior

> Este archivo es la especificación textual para dibujar el modelo en draw.io y exportarlo como `docs/modelo.pdf`. (El PDF es el entregable; este MD es la guía para construirlo.)

## Granularidad

- **fact_operacion_comercio**: 1 fila = **1 línea de declaración aduanera** (DUA + `numero_linea`).
- **fact_meta_exportacion**: 1 fila = **1 mes × 1 capítulo SAC**.
- **fact_tipo_cambio**: 1 fila = **1 día**.

## Matriz bus

| Proceso \ Dimensión | dim_fecha | dim_geografia | dim_pais | dim_empresa | dim_producto_sac / dim_capitulo_sac | dim_aduana | dim_medio_transporte |
|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| Operación (exp./imp.) | X | X | X (SCD2) | X (SCD2) | X (producto) | X | X |
| Meta de exportación | X (mes) | | | | X (capítulo) | | |
| Tipo de cambio diario | X | | | | | | |

## Dimensiones

| Dimensión | Llave natural | Tipo | Atributos clave |
|---|---|---|---|
| dim_fecha | fecha | estática | fecha_sk(YYYYMMDD), anio, mes, nombre_mes, trimestre, dia_semana |
| dim_geografia | municipio_id | Tipo 1 | municipio, departamento, region |
| dim_pais | pais_id | **SCD2** (`acuerdo_comercial`) | codigo_iso, nombre, region, acuerdo_comercial, vigente_desde/hasta, es_actual |
| dim_empresa | empresa_id | **SCD2** (`tamano`) | codigo, razon_social, municipio_id, tamano, sector, vigente_desde/hasta, es_actual |
| dim_producto_sac | producto_id | Tipo 1 | codigo_sac, descripcion, capitulo, seccion |
| dim_capitulo_sac | capitulo | Tipo 1 (conformada) | capitulo |
| dim_aduana | aduana_id | Tipo 1 | codigo, nombre, tipo, departamento_id |
| dim_medio_transporte | medio_transporte | Tipo 1 | medio_transporte (Marítimo/Terrestre/Aéreo/Desconocido) |

## Hechos

### fact_operacion_comercio
- PK/degenerada de evento: `linea_id`
- FKs: `fecha_sk, geografia_sk, pais_sk, empresa_sk, producto_sk, aduana_sk, transporte_sk`
- Degenerados: `numero_dua, numero_linea, tipo_operacion, regimen, estado`
- Medidas:
  - `valor_fob_usd` numeric(16,2) **aditiva**
  - `flete_usd` numeric(14,2) **aditiva**
  - `seguro_usd` numeric(14,2) **aditiva**
  - `peso_neto_kg` numeric(14,2) **aditiva** (NULL si faltante)
  - `tasa_cambio` numeric(8,5) **NO aditiva**
  - `valor_fob_gtq` numeric(18,2) **aditiva** (derivada = valor_fob_usd * tasa_cambio)
- Auditoría: `actualizado_origen`

### fact_meta_exportacion
- Grano: mes × capítulo
- FKs: `fecha_sk` (primer día del mes), `capitulo_sk`
- Medida: `meta_fob_usd` (aditiva)

### fact_tipo_cambio
- Grano: día
- FK/PK: `fecha_sk`
- Medida: `tasa_referencia` (no aditiva)

## Notas de diseño (para la defensa / PDF)

- **SCD2**: `dim_empresa.tamano` y `dim_pais.acuerdo_comercial`. La versión inicial inicia en `2024-01-01`; los cambios inician en `actualizado_en::date`. Solo se observa el último valor entre corridas.
- **Balanza comercial**: métrica derivada en consulta, no almacenada: `SUM(FOB exportación) - SUM(FOB importación)`.
- **Aditividad**: FOB/flete/seguro/peso/FOB_GTQ aditivos; tasa de cambio no aditiva.
- **Desconocido**: `dim_medio_transporte` incluye miembro `Desconocido` (sk=-1).
- **Borrados**: no propagados en Fase 1 (ver ADR-0001).

## Qué dibujar en draw.io (para exportar a `modelo.pdf`)

1. Diagrama estrella: `fact_operacion_comercio` al centro con líneas a las 7 dimensiones.
2. Marcar SCD2 en `dim_empresa` y `dim_pais` (icono/etiqueta).
3. Mostrar PK (sk/natural) y FKs, y listar medidas clave en el hecho.
4. Incluir mini-diagrama o nota de `fact_meta_exportacion` (mes × capitulo) y `fact_tipo_cambio` (día).
5. Agregar la matriz bus (tabla) en una esquina/segunda página.
6. Exportar como `fase1/docs/modelo.pdf`.
