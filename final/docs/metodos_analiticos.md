# Métodos analíticos — Comercio exterior

## Descriptiva

`analitica.descriptiva_kpi` obtiene los valores con MEASURE() de las seis metric views. El grano es periodo × vista × KPI × dimensión × segmento. En series mensuales, se comparan los periodos calendario exactos t−1 y t−12; en el contexto anual se compara con el año anterior. No se compara con la fila inmediatamente anterior si existen huecos. La variación relativa es 100 × (actual − referencia) / |referencia|; es nula cuando no existe referencia o es cero.

Los indicadores sin metas oficiales conservan la meta nula. Para FOB total, la meta se presenta solo cuando el real completo corresponde a capítulos con meta positiva. El FOB comparable y el cumplimiento usan únicamente los pares mes × capítulo con una meta positiva. El objetivo del cumplimiento es 100%. Para la brecha monetaria, objetivo 0 USD y variación relativa nula. La latencia máxima contrasta con el SLA de 2,700 segundos por lote. No se presenta como cerrado el mes corriente ni el año corriente; se identifican los periodos abiertos. Los semáforos para FOB son los propuestos en el diccionario y se deben confirmar.

## Diagnóstico de variación de FOB

Se seleccionan los dos últimos meses calendario completos consecutivos que tienen exportaciones. El mes corriente (diciembre de 2026 según el contrato inicial) se excluye, porque el simulador distorsiona los valores de un mes abierto. Si un mes carece de volumen positivo o los meses no son consecutivos, el notebook falla en vez de inventar un resultado.

Sea Q el peso positivo total de exportación, q_i los kg del capítulo i, w_i=q_i/Q y p_i=FOB de líneas de peso positivo del capítulo / q_i. Se utiliza una sustitución secuencial **volumen → mezcla → precio**, expresada en USD:

- Volumen = (Q1 − Q0) × Σ(w0_i × p0_i).
- Mezcla = Q1 × Σ((w1_i − w0_i) × p0_i).
- Precio = Q1 × Σ(w1_i × (p1_i − p0_i)).
- FOB sin peso válido = diferencia de FOB de las líneas con peso nulo o no positivo.

Para capítulos nuevos se igualan p0_i y p1_i (la aparición se atribuye a mezcla); para capítulos desaparecidos se conserva p1_i=p0_i y su participación actual es cero. El total de los efectos debe coincidir con el cambio observado de FOB USD. El orden elegido es una convención; otro orden reparte interacciones de forma diferente.

Para convertir el puente a GTQ, se usa U_t = FOB USD de líneas con tasa vigente y T_t = Σ(FOB USD × tasa) / U_t. Cada efecto USD se multiplica por T0. Se suman tres ajustes adicionales:

- Cobertura de tasa = [(U1 − U0) − (FOB1 − FOB0)] × T0.
- Efecto tipo de cambio = U1 × (T1 − T0).
- Redondeo GTQ = (GTQ1 − U1 × T1) − (GTQ0 − U0 × T0); GTQ utiliza los importes de Gold redondeados por línea.

Así se reconcilia el cambio observado en GTQ sin confundir ausencia de tasa con movimiento monetario. La tasa ponderada incorpora la composición del comercio, por lo que su efecto no debe interpretarse como causalidad pura de mercado.

En `analitica.diag_variacion_fob`, los siete efectos son aditivos; **no sumar** los valores de FOB, kg y tasas base/actual repetidos en las filas, que son referencias de la misma comparación.

## Segundo diagnóstico: Pareto de países

`analitica.diag_pareto` compara el FOB de exportación por país con MEASURE() para los mismos periodos. La suma de las contribuciones (actual menos anterior) es la variación total. Se conserva el signo de cada contribución y se ordena por su valor absoluto. La cuota absoluta es |variación país| / Σ|variación países|. El grupo 80% incluye el elemento que cruza el umbral. Si el cambio total es cero no se divide por cero: el porcentaje firmado queda nulo. Los ID de país se pueden enriquecer mediante el catálogo de países autorizado al consumirlos; no se inventan nombres.
 
## Anomalías FOB diarias

Para cada día completo se calcula la media y desviación estándar muestral de las observaciones en los 30 días calendario anteriores, sin incluir el propio día. Se requieren al menos 14 observaciones y se utiliza z=(observado−esperado)/desviación. Severidad alta si |z|≥3; media si 2.5≤|z|<3. Si desviación cero, se marca alta únicamente si la diferencia absoluta supera 0.01 USD. No es un modelo causal; estacionalidad, días sin actividad y el simulador pueden generar falsos positivos.

Los días con comercio válido pero sin exportaciones son cero. Los días sin registro son nulos (no se confunden con cero). La tabla `serie_diaria_control` conserva fechas, valores, bandas, tamaño de ventana y estado. `anomalias` contiene únicamente severidad media/alta. La alerta de operación, que se integra en el siguiente bloque, leerá las anomalías altas recientes.

Los umbrales son decisiones técnicas propuestas para este proyecto, no metas económicas aprobadas. Los resultados numéricos y recomendaciones se incorporarán al informe cuando se ejecuten los notebooks en Databricks.

## Resultados validados en desarrollo

- Descriptiva: 1145 registros.
- FOB octubre 2026: USD 22525581.69.
- FOB noviembre 2026: USD 27826908.96.
- Variacion: USD 5301327.27.
- Efecto volumen: USD -4730844.73.
- Efecto mezcla SAC: USD 10906848.35.
- Efecto precio: USD -255723.26.
- Efecto FOB sin peso valido: USD -618953.09.
- Variacion GTQ: Q41993092.63.
- Diagnostico Pareto: 20 paises.
- Serie diaria: 1086 dias.
- Anomalias: 42 en total, de las cuales 32 son altas.
