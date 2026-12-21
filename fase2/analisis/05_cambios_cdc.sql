-- Pregunta: ¿cuánto se anula y se corrige después de aceptada la declaración?
-- Fuente:   gold.cambios_dua (una fila por día del EVENTO, hora de Guatemala).
-- Solo existe gracias al CDC: la marca de agua de la Fase 1 no ve los borrados y solo
-- conoce el último valor de una línea, no cuánto cambió.
-- Ventana:  acumulado del mes. Neto y absoluto van separados: correcciones de signo
--           contrario se cancelan en el neto.
SELECT
  fecha_evento,
  dua_anuladas,
  SUM(dua_anuladas) OVER w AS dua_anuladas_acum_mes,
  rectificaciones,
  fob_rectificado_neto_usd,
  fob_rectificado_abs_usd,
  SUM(fob_rectificado_neto_usd) OVER w AS neto_acum_mes_usd,
  SUM(fob_rectificado_abs_usd)  OVER w AS abs_acum_mes_usd,
  round(fob_rectificado_abs_usd / NULLIF(rectificaciones, 0), 2) AS correccion_promedio_usd
FROM ss2_grupo13.gold.cambios_dua
WINDOW w AS (PARTITION BY trunc(fecha_evento, 'MM') ORDER BY fecha_evento
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
ORDER BY fecha_evento DESC;
