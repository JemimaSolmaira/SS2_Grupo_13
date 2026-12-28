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

| KPI (USD) | Gold | Metric view | Power BI | Superset/Tableau | Genie |
|---|---|---|---|---|---|
| Exportaciones FOB | Pendiente | Pendiente | Pendiente | Pendiente | Pendiente |
| Importaciones FOB | Pendiente | Pendiente | Pendiente | Pendiente | Pendiente |
| Balanza comercial | Pendiente | Pendiente | Pendiente | Pendiente | Pendiente |

No rellenar con cifras estimadas. Registrar fecha/hora de la prueba y valores devueltos; validar diferencias de hasta 0.01 USD por representación decimal. Si un consumidor no puede leer metric views, construir un objeto Gold que consulte `MEASURE(...)` al grano requerido y documentar la materialización: no volver a definir las métricas en DAX ni en otra fuente.

El notebook `semantica/02_validar_metric_views.py` compara Gold con las seis vistas, valida la ventana histórica y emite los tres valores. Ejecutar primero en dev. Completar Power BI, self-service y Genie en coordinación con el integrante 3.

## Validación ejecutada en ss2_grupo13_dev

Los siete controles de 02_validar_metric_views.py finalizaron correctamente.

| KPI | Noviembre 2026 (USD) |
|---|---:|
| Exportaciones FOB | 27826908.96 |
| Importaciones FOB | 83901581.95 |
| Balanza comercial | -56074672.99 |

Pendiente: repetir la validación en producción y comparar con Power BI, Superset/Tableau y Genie.
