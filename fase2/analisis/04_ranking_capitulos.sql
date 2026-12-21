-- Pregunta: ¿qué capítulos SAC sostienen las exportaciones y cómo se mueven en el ranking?
-- Fuente:   gold.avance_meta_sac (mes x capítulo).
-- Ventanas: DENSE_RANK por mes, SUM por mes (participación) y LAG del puesto anterior.
-- cambio_puesto > 0: subió; < 0: bajó; NULL: no exportó el mes anterior.
-- cumplimiento_pct es NULL cuando el capítulo no tiene meta (sin_meta = true).
WITH r AS (
  SELECT
    mes,
    capitulo,
    real_fob_usd,
    meta_fob_usd,
    cumplimiento_pct,
    sin_meta,
    DENSE_RANK() OVER (PARTITION BY mes ORDER BY real_fob_usd DESC) AS puesto,
    round(100 * real_fob_usd
          / NULLIF(SUM(real_fob_usd) OVER (PARTITION BY mes), 0), 2) AS participacion_pct
  FROM ss2_grupo13.gold.avance_meta_sac
  WHERE real_fob_usd > 0
),
c AS (
  SELECT
    r.*,
    LAG(puesto) OVER (PARTITION BY capitulo ORDER BY mes) AS puesto_previo,
    LAG(mes)    OVER (PARTITION BY capitulo ORDER BY mes) AS mes_previo
  FROM r
)
SELECT
  mes,
  puesto,
  capitulo,
  real_fob_usd,
  participacion_pct,
  CASE WHEN mes_previo = add_months(mes, -1) THEN puesto_previo - puesto END AS cambio_puesto,
  meta_fob_usd,
  cumplimiento_pct,
  sin_meta
FROM c
ORDER BY mes DESC, puesto;
