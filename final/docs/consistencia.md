# Prueba de consistencia

Periodo fijo elegido: **2026-11-01 a 2026-11-30** (último mes completo indicado en el contrato del integrante 1). Todos los consumidores deben emplear el mismo corte de captura y periodo; las correcciones CDC pueden cambiar el valor histórico.

## SQL de referencia
Ejecutar en el catálogo del grupo cuando las metric views estén desplegadas:

```sql
SELECT mes,
       MEASURE(exportaciones_usd) AS exportaciones_usd,
       MEASURE(importaciones_usd) AS importaciones_usd,
       MEASURE(balanza_usd) AS balanza_usd
FROM ss2_grupo13.semantica.mv_comercio_exterior
WHERE mes = DATE '2026-11-01'
GROUP BY mes;
```

Reconciliación con Gold:

```sql
SELECT mes, exportaciones_usd, importaciones_usd, balanza_usd
FROM ss2_grupo13.gold.comercio_mensual
WHERE mes = DATE '2026-11-01';
```

## Resultado en producción (Gold vs metric view)

El 28/12/2026 se compararon en producción (`ss2_grupo13`) los KPI de noviembre de 2026 entre Gold (`gold.comercio_mensual`) y la metric view (`semantica.mv_comercio_exterior`). La hora exacta de ejecución no quedó registrada; la captura/registro de la consulta debe adjuntarse como evidencia. Las exportaciones fueron USD 27,332,667.18, las importaciones USD 84,035,718.83 y la balanza USD -56,703,051.65. Los valores coincidieron entre ambas fuentes, con una diferencia de USD 0.00 en los tres KPI. La balanza negativa corresponde a un nivel de importaciones superior al de exportaciones.

| KPI (USD) | Gold (`ss2_grupo13`) | Metric view (`ss2_grupo13`) | Power BI | Preset/Superset | Genie / otro consumidor | Diferencia Gold vs MV |
|---|---:|---:|---:|---:|---:|---:|
| Exportaciones FOB | 27,332,667.18 | 27,332,667.18 | 27,332,667.18 (YearMonth 2026-11) | ~27,300,000 (tooltip redondeado, nov-2026) | Pendiente | 0.00 |
| Importaciones FOB | 84,035,718.83 | 84,035,718.83 | Pendiente (sin tarjeta separada en captura) | ~84,000,000 (tooltip redondeado, nov-2026) | Pendiente | 0.00 |
| Balanza comercial | -56,703,051.65 | -56,703,051.65 | -56,703,051.65 (YearMonth 2026-11) | ~-56,700,000 (gráfica, aprox.) | Pendiente | 0.00 |

**Notas**
- No rellenar con cifras estimadas. Registrar fecha/hora de la prueba y valores devueltos; validar diferencias de hasta 0.01 USD por representación decimal.
- Los valores de Preset se registran como **aproximados/redondeados** según el tooltip/visual; no constituyen validación exacta al centavo. Para validación exacta usar exportación/tooltip con decimales o consulta SQL equivalente.
- Si un consumidor no puede leer metric views, construir un objeto Gold que consulte `MEASURE(...)` al grano requerido y documentar la materialización: no volver a definir las métricas en DAX ni en otra fuente.
- Pendiente: registrar resultado exacto de importaciones en Power BI (o confirmar que no se muestra en el tablero), valor exacto en Preset y valor reportado por Genie para el mismo periodo/filtro.

## Validación previa en dev (referencia, no prod)

El 27/12/2026 se ejecutó `semantica/02_validar_metric_views.py` en `ss2_grupo13_dev`. Los siete controles finalizaron correctamente. Estos valores son de dev y **no sustituyen** la validación de producción.

| KPI | Noviembre 2026 (USD, dev) |
|---|---:|
| Exportaciones FOB | 27,826,908.96 |
| Importaciones FOB | 83,901,581.95 |
| Balanza comercial | -56,074,672.99 |

La diferencia respecto a prod se explica por el corte/correcciones CDC entre ejecuciones; por eso la consistencia final debe usar el mismo catálogo, periodo y corte en todos los consumidores.

## Q20 (Genie) — aclaración de respuesta esperada

En producción (`ss2_grupo13`), para el periodo del 1 de enero al 31 de diciembre de 2026, la consulta acotada devolvió `meses_bajo_90 = 0`. Enero–noviembre no tienen valores comparables de meta y cumplimiento (`NULL`); diciembre registra un cumplimiento de 1,372.61%. El resultado anterior de 12 se obtuvo sin límite superior (`mes < DATE '2027-01-01'`) y no corresponde únicamente a 2026.

SQL de referencia (corregida):

```sql
WITH m AS (
  SELECT mes,
         MEASURE(cumplimiento_pct) AS cumplimiento_pct
  FROM ss2_grupo13.semantica.mv_meta_exportaciones
  WHERE mes >= DATE '2026-01-01' AND mes < DATE '2027-01-01'
  GROUP BY mes
)
SELECT COUNT(*) AS meses_bajo_90
FROM m
WHERE cumplimiento_pct < 90;
```

Criterio: `cumplimiento_pct` nulo (sin meta positiva) no cuenta como mes bajo 90%; solo cuentan meses con cumplimiento comparable menor a 90%.
