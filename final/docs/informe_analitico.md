# Informe analítico — comercio exterior, Grupo 13
**Corte de pruebas:** 27–28 de diciembre de 2026 · **Entorno:** ss2_grupo13_dev  
Los resultados de este informe provienen de las pruebas de los notebooks del integrante 2. Son datos sintéticos del kit; no estadísticas oficiales de Guatemala. El último mes completo usado en el diagnóstico y entrenamiento es noviembre de 2026. El volumen de diciembre está afectado por el simulador y el periodo todavía no está cerrado.

## 1. Situación y pregunta de negocio

La dirección necesita conocer el FOB mensual de exportaciones frente a la meta, qué explica el cambio, qué capítulos tendrán mayor riesgo en el próximo trimestre y dónde investigar desviaciones.

La semántica centraliza los cálculos: seis metric views de Unity Catalog, con medidas de comercio, metas, calidad de declaraciones, frescura, tamaño histórico de empresa y contexto anual. Los resultados se validaron contra Gold mediante siete controles, incluido el acumulado de ventana. El FOB de importaciones no es una meta de exportación.

| Indicador en noviembre de 2026 | Referencia verificada en dev |
|---|---:|
| Exportaciones FOB | USD 27,826,908.96 |
| Importaciones FOB | USD 83,901,581.95 |
| Balanza comercial | USD -56,074,672.99 |

El saldo es negativo: se importó más de lo que se exportó. No se puede concluir que el país real se encuentre en esa situación; el kit es sintético. Las metas del kit comienzan en diciembre de 2026. Noviembre no debe mostrar un semáforo de cumplimiento como si tuviese un objetivo; su estado es sin evaluación. El cumplimiento se calcula sobre el FOB con meta positiva, dividido entre la suma de las metas positivas, no sumando porcentajes de capítulos. El notebook descriptivo devolvió 1,145 registros y comparaciones con meta, periodo previo y año anterior.

## 2. ¿Por qué cambió el FOB?
El análisis compara octubre y noviembre de 2026.

| Concepto | Variación o contribución USD |
|---|---:|
| FOB octubre | 22,525,581.69 |
| FOB noviembre | 27,826,908.96 |
| Cambio neto | +5,301,327.27 (+23.53%) |
| Efecto volumen | -4,730,844.73 |
| Efecto mezcla SAC | +10,906,848.35 |
| Efecto precio | -255,723.26 |
| FOB sin peso válido | -618,953.09 |

La mezcla de capítulos domina el aumento; el peso exportado y el precio se movieron en dirección desfavorable según la descomposición. El puente usa los kilogramos positivos, el FOB por kilogramo por capítulo y cambios de ponderación. Las líneas sin peso válido se separan del puente para no perder FOB. La suma se reconcilia con el cambio observado. El resultado GTQ fue +Q41,993,092.63; el efecto de tipo de cambio fue +Q1,029,294.30, el de cobertura de tasa 0 y el ajuste de redondeo -Q0.05. Las contribuciones son una descomposición contable dependiente del orden, no prueba de causalidad.

El segundo diagnóstico, por país, reconcilió el mismo incremento entre 20 países. Ordena por magnitud absoluta del aporte, calcula el porcentaje acumulado y señala el grupo que alcanza 80%. Las contribuciones negativas pueden compensar las positivas; por ello no se debe interpretar el acumulado absoluto como participación en el incremento neto.

Consulta para identificar países prioritarios en la exposición (no se inventan nombres ni aportes):
```sql
SELECT ranking, segmento AS pais_id, variacion_usd, acumulado_abs_pct
FROM ss2_grupo13_dev.analitica.diag_pareto
WHERE grupo_80pct ORDER BY ranking;
```

## 3. Desviaciones y perspectivas
La serie diaria usa una ventana móvil de 30 días previos, mínimo 14 observaciones, sin incluir el día evaluado; clasifica como alta la desviación de tres o más desviaciones estándar y como media desde 2.5. Días sin observación se conservan, no se imputan como cero. En la corrida de pruebas hubo 1,086 días, 42 anomalías (32 altas y 10 medias). Son indicios para investigar, no evidencia automática de error o fraude. La alerta operativa evalúa altas de los últimos siete días cada seis horas.

### Pronóstico de enero–marzo de 2027
Los cinco capítulos se seleccionaron a partir de los 12 meses de entrenamiento, sin seleccionar con datos de prueba. Se utilizó un backtest de un origen y cuatro pasos hasta noviembre y se comparó una ingenua estacional con Holt de tendencia amortiguada. Se selecciona Holt solo cuando mejora WAPE, calculado como suma de errores absolutos entre suma de reales absolutos. Los intervalos del 90% se calibran con errores históricos por horizonte; no garantizan cobertura futura. Diciembre se excluyó por estar abierto; enero es horizonte 2 y marzo horizonte 4.

| Capítulo | WAPE ingenuo | WAPE Holt | Decisión |
|---|---:|---:|---|
| 61 Prendas de punto | 58.69% | 53.90% | Holt |
| 30 Productos farmacéuticos | 60.53% | 56.77% | Holt |
| 09 Café, té y especias | 39.64% | 36.43% | Holt |
| 08 Frutas | 42.70% | 12.13% | Holt |
| 21 Preparaciones diversas | 36.71% | 20.85% | Holt |

Se verificaron 15 predicciones (5 × 3) y 40 evaluaciones de backtest (5 × 4 × 2). Todos los capítulos mejoraron respecto a la línea base en esta prueba. No obstante, 53.90% y 56.77% de WAPE siguen siendo errores altos: no deben prescribirse decisiones basadas solo en el punto estimado.

Para incorporar los importes reales calculados y metas del trimestre al informe y tablero, ejecutar:
```sql
SELECT capitulo, mes, ROUND(valor_pronosticado,2) AS fob_usd,
       ROUND(limite_inferior,2) AS inferior_usd,
       ROUND(limite_superior,2) AS superior_usd,
       meta_fob_usd, cumplimiento_pronosticado_pct, modelo
FROM ss2_grupo13_dev.analitica.pronostico
ORDER BY capitulo, mes;
```
El pronóstico agregado para los cinco capítulos principales durante el primer trimestre de 2027 asciende a USD 69,636,591.59, frente a una meta de USD 74,364,200.00. Esto representa un cumplimiento proyectado del 93.64% y una brecha negativa de USD 4,727,608.41. Los capítulos farmacéuticos y prendas de punto concentran las mayores brechas proyectadas. Estos resultados corresponden a estimaciones puntuales y no garantizan el cumplimiento futuro.

## 4. Recomendaciones con impacto estimado
1. **Investigar los capítulos y destinos que impulsaron la mezcla.** Si una política comercial consigue conservar el 10% del efecto positivo de mezcla observado, el escenario equivale a aproximadamente USD 1.09 millones de FOB. Validar por capítulo y país antes de tomar una decisión. No es una predicción causal ni una meta aprobada.
2. **Investigar la disminución del volumen.** Una recuperación hipotética del 10% de la magnitud de la contribución negativa de volumen equivale a unos USD 473 mil, manteniendo el resto constante. Priorizar los destinos del Pareto de magnitudes y validar peso y capacidad logística.
3. **Vigilar el riesgo del pronóstico y el cambio de moneda.** En frutas, el WAPE histórico disminuyó 30.57 puntos porcentuales, pero en prendas de punto y farmacéuticos los errores siguen elevados. Revisar las predicciones contra sus intervalos y reaccionar a las 32 anomalías altas observadas. Un cambio hipotético de +5% de GTQ/USD aumenta en 5% el FOB en quetzales valorado a tasa válida, manteniendo el FOB USD constante; no implica mayor volumen ni mayor exportación real. El importe monetario se calcula desde Gold con la consulta what-if de la entrega al integrante 3.

## 5. Limitaciones, reproducibilidad y estado
- Datos sintéticos, cambios por CDC y fechas abiertas; los conteos y resultados pueden variar entre ejecuciones. Este documento registra la prueba en dev, no certifica producción.
- Validación de metric views y notebooks 01–05 observada con resultado OK. Los nuevos controles de consolidación, materializaciones, gobierno, Job y dashboard se deben ejecutar antes de afirmar su éxito.
- Una sola separación temporal de backtest no garantiza generalización. Reportar error por capítulo y revisar cobertura con nuevos meses completos.
- Las consultas y metodología están versionadas en semantica/, analitica/ y docs/. No hay cálculos manuales destinados a sustituir el KPI del tablero.
