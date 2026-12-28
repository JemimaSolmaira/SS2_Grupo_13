# Pronóstico de exportaciones FOB por capítulo SAC

## Pregunta de negocio
¿Cuál es el FOB de exportación esperado para los próximos tres meses del siguiente trimestre calendario, en los cinco capítulos SAC más importantes, y qué incertidumbre debe considerarse?

## Selección y horizonte
El notebook `final/analitica/05_pronostico.py` consulta `semantica.mv_comercio_exterior` mediante MEASURE(exportaciones_usd), por mes y capítulo. Excluye el mes corriente, porque no está completo. No completa meses calendario sin registros; si existen huecos globales, se detiene. Si un capítulo no tiene exportaciones en un mes observado, el valor es cero.

Se reserva la cantidad H de meses equivalente al horizonte más largo necesario para llegar al cierre del trimestre objetivo. Para el corte inicial de noviembre 2026, el siguiente trimestre es enero-marzo de 2027 y se requieren cuatro pasos: diciembre (paso intermedio), enero, febrero y marzo. El resultado publicado contiene solamente enero-marzo. El tramo agosto-noviembre se reserva en el backtest si el último mes completo es noviembre. El código calcula los meses automáticamente.

Para evitar sesgo de selección en la evaluación, los cinco capítulos se ordenan por suma de FOB en los últimos 12 meses **del conjunto de entrenamiento anterior al holdout**; se excluye el capítulo nulo. Este es el criterio de importancia histórica, no una afirmación sobre cuáles liderarán el próximo trimestre.

## Modelos y evaluación temporal
- Línea base ingenua estacional: pronostica el valor del mismo mes del año previo.
- Modelo candidato: Holt con tendencia aditiva amortiguada de statsmodels (`ExponentialSmoothing` sin estacionalidad), ajustado sobre una escala normalizada. Se corta en cero porque FOB no puede ser negativo.
- Backtest: un corte temporal, entrenar sobre los meses anteriores y proyectar H pasos sin observar el holdout. Ambos modelos se evalúan sobre exactamente las mismas fechas y mismos valores observados.
- WAPE = 100 × suma(|observado − pronosticado|) / suma(|observado|). Si el denominador es cero, la métrica se deja nula y no se elige el candidato.
- Selección independiente por capítulo. Holt solo se usa cuando WAPE es estrictamente menor; en empate, fallo de ajuste, refit o calibración insuficiente se conserva la línea base. Se guardan ambos pronósticos de validación, aunque el candidato no supere la línea base. Si Holt no se puede ajustar, se identifica el estado y no se inventa un error.
- Tras seleccionar, se vuelve a ajustar el método ganador usando los datos históricos completos disponibles al corte, sin observar el mes corriente ni los meses objetivo.

## Intervalos
Se generan errores absolutos de origen rodante sobre el tramo previo al holdout. Para cada horizonte h se emplea el cuantil empírico superior de nivel 0.90 de esos errores y se construye el intervalo no negativo [max(0, predicción − cuantil), predicción + cuantil]. Se necesitan al menos cinco errores; si un horizonte tiene menos, se agrupan los errores de los diferentes horizontes y se registra el método. Si no hay suficientes residuos para el modelo, se utiliza la línea base; si tampoco es posible para ella, se detiene.

Estos son intervalos empíricos orientativos de nivel nominal 90%, no garantías de cobertura futura; hay pocos años históricos, posibles cambios estructurales y datos sintéticos. No se deben sumar los límites mensuales para afirmar un intervalo trimestral conjunto de 90% sin modelar la dependencia entre errores.

## Tablas de salida

| Objeto | Granularidad | Uso |
|---|---|---|
| `analitica.pronostico` | capítulo × mes objetivo (15 filas) | rolling forecast, meta original y brecha pronosticada; punto, límites y modelo elegido |
| `analitica.backtest_pronostico` | capítulo × mes reservado × modelo (5 × H × 2 filas) | demostrar WAPE, error absoluto, método seleccionado y fecha de corte |

WAPE es un porcentaje repetido para cada fila del mismo capítulo y modelo de backtest, no se suma. Los resultados no se redactan hasta ejecutar el notebook con datos del grupo. Si hay meta disponible, se toma de `semantica.mv_meta_exportaciones` por capítulo y mes; no se imputan metas. Para la predicción trimestral por capítulo se suman los tres valores puntuales mensuales.

Consulta de referencia:

```sql
SELECT capitulo, mes, modelo, valor_pronosticado,
       limite_inferior, limite_superior, meta_fob_usd
FROM ss2_grupo13_dev.analitica.pronostico
ORDER BY capitulo, mes;

SELECT capitulo, modelo, MAX(wape_pct) AS wape_pct,
       MAX(CAST(seleccionado AS INT)) AS seleccionado
FROM ss2_grupo13_dev.analitica.backtest_pronostico
GROUP BY capitulo, modelo
ORDER BY capitulo, modelo;
```

## Limitaciones
El modelo captura una tendencia sencilla, no explica cambios de política, choques de precio o eventos comerciales. La línea base estacional puede superar al modelo si la estacionalidad predomina. Los datos de comercio son sintéticos, por lo que las predicciones no sirven para tomar decisiones reales de inversión o política. Se debe recalcular con cada nuevo mes completo y revisar errores.

## Resultados verificados en desarrollo

| Capitulo SAC | WAPE baseline (%) | WAPE Holt (%) |
|---|---:|---:|
| 61 - Prendas de punto | 58.69 | 53.90 |
| 30 - Productos farmaceuticos | 60.53 | 56.77 |
| 09 - Cafe, te y especias | 39.64 | 36.43 |
| 08 - Frutas | 42.70 | 12.13 |
| 21 - Preparaciones diversas | 36.71 | 20.85 |

Los cinco capitulos seleccionaron Holt amortiguado.
Corte: noviembre de 2026.
Pronostico: enero, febrero y marzo de 2027.
Registros de pronostico: 15.
Registros de backtesting: 40.
