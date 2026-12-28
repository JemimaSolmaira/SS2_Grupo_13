# Evidencia integrante 3 — Power BI, self-service y Genie

Documento breve de evidencia. No incluir tokens, contraseñas, cadenas de conexión con secretos, datos personales sensibles ni capturas que expongan credenciales.

## 1. Power BI

- Archivo: `final/tableros/FaseFinal.pbix`
- Conexión: SQL warehouse Databricks (indicar host/warehouse usado, sin token).
- Modo: <!-- DirectQuery / Importación --> PENDIENTE justificar decisión real.
- Fecha de captura: <!-- DD/MM/AAAA --> PENDIENTE

| Requisito | Evidencia (captura/enlace) | Estado |
|---|---|---|
| Resumen FOB e impulsores contra meta (semáforos) | ![PENDIENTE captura resumen](./img/powerbi_resumen.png) | PENDIENTE |
| Balanced Scorecard (4 perspectivas) | ![PENDIENTE captura BSC](./img/powerbi_bsc.png) | PENDIENTE |
| Rolling forecast real + pronóstico + intervalo | ![PENDIENTE captura forecast](./img/powerbi_forecast.png) | PENDIENTE |
| What-if tipo de cambio vs meta | ![PENDIENTE captura whatif](./img/powerbi_whatif.png) | PENDIENTE |
| Medidas DAX (MTD, YTD, mes anterior, año anterior, var. mensual, var. anual) | ![PENDIENTE captura medidas](./img/powerbi_dax.png) | PENDIENTE |
| Drill-through al detalle | ![PENDIENTE captura drill-through](./img/powerbi_drillthrough.png) | PENDIENTE |

Notas:
- DAX debe consumir medidas centrales; no duplicar lógica de negocio.
- Registrar periodo/filtros usados en las capturas (ej. YearMonth = 2026-11).

## 2. Self-service (Preset/Superset/Tableau)

- Herramienta usada: <!-- Preset/Superset/Tableau Public --> PENDIENTE
- Enlace/exportación: <!-- URL o ruta --> PENDIENTE
- Dataset/catálogo: `ss2_grupo13` (gold/semantica) o indicar alternativa.
- Fecha de captura: <!-- DD/MM/AAAA --> PENDIENTE

| Requisito | Evidencia (captura/enlace) | Estado |
|---|---|---|
| Filtros cruzados | ![PENDIENTE captura filtros](./img/selfservice_filtros.png) | PENDIENTE |
| 6+ visualizaciones (incluir anomalías) | ![PENDIENTE captura dashboard](./img/selfservice_dashboard.png) | PENDIENTE |
| Pregunta nueva por país/capítulo SAC/aduana sin ingeniería | ![PENDIENTE captura pregunta nueva](./img/selfservice_pregunta_nueva.png) | PENDIENTE |

Notas:
- Si se usa Tableau Public, usar solo datos sintéticos y documentar actualización compatible con el flujo.
- Guardar exportación en `final/tableros/superset/` o carpeta equivalente y enlazar aquí.

## 3. Genie

- Espacio/room: <!-- nombre/enlace interno, sin token --> PENDIENTE
- Fuentes: metric views y tablas certificadas (`semantica.*`, `analitica.*` según corresponda).
- Fecha de configuración/capturas: <!-- DD/MM/AAAA --> PENDIENTE

| Evidencia | Captura/enlace | Estado |
|---|---|---|
| Configuración (instrucciones/sinónimos/ejemplos SQL) | ![PENDIENTE captura config](./img/genie_config.png) | PENDIENTE |
| Ronda 1 (20 preguntas) | `final/evaluacion/evaluacion_genie.csv` | Registrada (pendiente completar evidencia visual) |
| Ronda 2 (20 preguntas, después de ajustar instrucciones) | ![PENDIENTE captura ronda 2](./img/genie_ronda2.png) | PENDIENTE |

### Resultados de evaluación

| Ronda | Aciertos | Total | Exactitud (aciertos/20) |
|---|---:|---:|---:|
| Ronda 1 | <!-- contar TRUE en CSV --> PENDIENTE | 20 | PENDIENTE |
| Ronda 2 | PENDIENTE | 20 | PENDIENTE |

Notas:
- Q20 fijada en prod (`ss2_grupo13`, 2026): `meses_bajo_90 = 0` con SQL acotado a `< DATE '2027-01-01'`. Ene-nov sin cumplimiento comparable (NULL); dic 1372.61%.
- No inventar respuestas ni aciertos; registrar lo observado.

## 4. Checklist de seguridad

- [ ] Sin tokens/PAT en capturas o documentos.
- [ ] Sin contraseñas ni `.env`.
- [ ] Sin datos sensibles personales expuestos innecesariamente.
- [ ] Enlaces compartidos con permisos mínimos necesarios.
