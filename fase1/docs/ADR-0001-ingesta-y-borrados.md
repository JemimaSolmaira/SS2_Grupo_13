# ADR-0001 — Ingesta incremental, cuarentena y política de borrados

- **Estado:** Propuesto (pendiente de aprobación del equipo)
- **Fecha:** 2026-12-14
- **Dominio:** comercio_exterior (Grupo 13)
- **Ruta:** A (PostgreSQL + Airflow)
- **Relacionado:** A6 de la guía Integrante 2

## Contexto

La fuente OLTP (`oltp.*`) expone `actualizado_en` como marca de agua. El simulador:
- borra ~5% de DUAs (`declaracion`) y sus líneas se eliminan por `ON DELETE CASCADE`;
- cambia `empresa.tamano` (cíclico) y `pais.acuerdo_comercial` (solo `Ninguno` -> `Acuerdo de alcance parcial`, una vez por país).

Restricciones observadas:
- `tipo_cambio` usa PK `fecha` (no `id`) y ~50% trae `actualizado_en < creado_en`.
- `declaracion_linea` tiene valores FOB nulos/<=0 y `peso_neto_kg = 0`.
- `medio_transporte` y `unidad` vienen con variantes de formato.

## Decisión

1. **Incremental por watermark (`actualizado_en`)** por tabla, con llave natural por tabla (`fecha` para `tipo_cambio`, `id` para el resto).
2. **Idempotencia**: carga a raw por lote con `ON CONFLICT (_lote_id, llave) DO NOTHING`; la marca de agua solo avanza si el lote termina `EXITOSO`.
3. **Cuarentena**: filas que no pasan validación van a `control.cuarentena` (con motivo y huella); no se descartan silenciosamente.
4. **Reglas de validación (dominio)**:
   - llave nula/no positiva;
   - fechas de auditoría incoherentes **excepto `tipo_cambio`** (se documenta la excepción por calidad de dato origen);
   - `declaracion_linea`: FOB nulo o <= 0, peso neto negativo, número de línea inválido;
   - `declaracion`: fecha aceptación nula/futura, tipo de operación inválido;
   - `tipo_cambio`: tasa fuera de [5,10].
5. **Normalización en staging (no en raw)**: mapeo de `medio_transporte`, normalización de `unidad` a KG, `NULLIF(peso_neto_kg,0)`.
6. **Borrados (A6) — opción elegida para Fase 1: NO propagar borrados**.
   - La marca de agua no detecta `DELETE`. Los hechos de DUAs borradas pueden quedar en el mart.
   - La conciliación staging-vs-fact no detecta este caso porque staging también refleja lo extraído (no borra).
   - **Mitigación Fase 1**: documentar la limitación; no borrar en mart.
   - **Fase 2 (futuro)**: resolver con CDC (Debezium) o snapshot de llaves (`raw.declaracion_llaves`) + bandera `anulada` en el hecho.

## Consecuencias

- Positivas: carga simple, idempotente, trazable; no se pierden filas rechazadas.
- Negativas: borrados no reflejados en Fase 1; cambios entre corridas solo conservan el último valor observado (limitación SCD2 por watermark).
- Riesgo controlado: si la conciliación falla por borrados, registrar evidencia y referenciar este ADR.

## Evidencia esperada

- Bitácora `control.bitacora_cargas` con `tipo_cambio` cargado completo.
- Cuarentena solo con rechazos reales (FOB nulo/<=0, etc.), no masiva por `tipo_cambio`.
- Segunda corrida con 0 extraídas.
