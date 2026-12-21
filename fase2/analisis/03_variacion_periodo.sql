-- Pregunta: ¿cuánto cambió el comercio respecto al mes anterior?
-- Fuente:   gold.comercio_mensual.
-- Ventana:  LAG sobre el mes. NULLIF evita dividir entre cero.
-- Lectura:  el último mes con datos puede estar en curso (mes_en_curso = true); su
--           variación compara un mes parcial con uno completo y no debe leerse como cierre.
-- La balanza se reporta como diferencia en USD, no en %: puede cambiar de signo y un
-- porcentaje sobre una base negativa no se interpreta.
WITH m AS (
  SELECT
    mes,
    exportaciones_usd,
    importaciones_usd,
    balanza_usd,
    LAG(exportaciones_usd) OVER (ORDER BY mes) AS exportaciones_mes_ant_usd,
    LAG(importaciones_usd) OVER (ORDER BY mes) AS importaciones_mes_ant_usd,
    LAG(balanza_usd)       OVER (ORDER BY mes) AS balanza_mes_ant_usd
  FROM ss2_grupo13.gold.comercio_mensual
)
SELECT
  mes,
  exportaciones_usd,
  exportaciones_mes_ant_usd,
  round(100 * (exportaciones_usd - exportaciones_mes_ant_usd)
        / NULLIF(exportaciones_mes_ant_usd, 0), 2) AS var_exportaciones_pct,
  importaciones_usd,
  round(100 * (importaciones_usd - importaciones_mes_ant_usd)
        / NULLIF(importaciones_mes_ant_usd, 0), 2) AS var_importaciones_pct,
  balanza_usd,
  balanza_usd - balanza_mes_ant_usd AS cambio_balanza_usd,
  mes = trunc(to_date(from_utc_timestamp(current_timestamp(), 'America/Guatemala')), 'MM') AS mes_en_curso
FROM m
ORDER BY mes DESC;
