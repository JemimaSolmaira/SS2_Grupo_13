MERGE INTO marts.fact_tipo_cambio f
USING (
  SELECT to_char(fecha, 'YYYYMMDD')::int AS fecha_sk,
         fecha,
         tasa_referencia,
         actualizado_en
  FROM staging.stg_tipo_cambio
) s ON f.fecha_sk = s.fecha_sk
WHEN MATCHED AND (
  f.tasa_referencia IS DISTINCT FROM s.tasa_referencia OR
  f.actualizado_en  IS DISTINCT FROM s.actualizado_en
) THEN UPDATE SET
  tasa_referencia = s.tasa_referencia,
  actualizado_en  = s.actualizado_en
WHEN NOT MATCHED THEN INSERT (fecha_sk, fecha, tasa_referencia, actualizado_en)
  VALUES (s.fecha_sk, s.fecha, s.tasa_referencia, s.actualizado_en);

-- fact_operacion_comercio (1 fila por línea de DUA)
-- Escritura incremental por comparación de atributos; MERGE por linea_id.
MERGE INTO marts.fact_operacion_comercio f
USING (
  SELECT l.linea_id,
         to_char(d.fecha_aceptacion,'YYYYMMDD')::int AS fecha_sk,
         g.geografia_sk,
         p.pais_sk,
         e.empresa_sk,
         pr.producto_sk,
         a.aduana_sk,
         t.transporte_sk,
         d.numero_dua,
         l.numero_linea,
         d.tipo_operacion,
         d.regimen,
         d.estado,
         l.valor_fob_usd,
         l.flete_usd,
         l.seguro_usd,
         l.peso_neto_kg,
         tc.tasa_referencia AS tasa_cambio,
         round(l.valor_fob_usd * tc.tasa_referencia, 2) AS valor_fob_gtq,
         GREATEST(l.actualizado_en, d.actualizado_en) AS actualizado_origen
  FROM staging.stg_declaracion_linea l
  JOIN staging.stg_declaracion d ON d.declaracion_id = l.declaracion_id
  JOIN marts.dim_empresa e  ON e.empresa_id = d.empresa_id
       AND d.fecha_aceptacion >= e.vigente_desde AND d.fecha_aceptacion < e.vigente_hasta
  JOIN marts.dim_pais p     ON p.pais_id = d.pais_id
       AND d.fecha_aceptacion >= p.vigente_desde AND d.fecha_aceptacion < p.vigente_hasta
  JOIN staging.stg_empresa se ON se.empresa_id = d.empresa_id
  JOIN marts.dim_geografia g  ON g.municipio_id = se.municipio_id
  JOIN marts.dim_producto_sac pr ON pr.producto_id = l.producto_id
  JOIN marts.dim_aduana a     ON a.aduana_id = d.aduana_id
  JOIN marts.dim_medio_transporte t ON t.medio_transporte = d.medio_transporte
  LEFT JOIN LATERAL (
     SELECT x.tasa_referencia
     FROM staging.stg_tipo_cambio x
     WHERE x.fecha <= d.fecha_aceptacion
     ORDER BY x.fecha DESC
     LIMIT 1
  ) tc ON true
) s ON f.linea_id = s.linea_id
WHEN MATCHED AND (
   f.fecha_sk IS DISTINCT FROM s.fecha_sk OR
   f.geografia_sk IS DISTINCT FROM s.geografia_sk OR
   f.pais_sk IS DISTINCT FROM s.pais_sk OR
   f.empresa_sk IS DISTINCT FROM s.empresa_sk OR
   f.producto_sk IS DISTINCT FROM s.producto_sk OR
   f.aduana_sk IS DISTINCT FROM s.aduana_sk OR
   f.transporte_sk IS DISTINCT FROM s.transporte_sk OR
   f.numero_dua IS DISTINCT FROM s.numero_dua OR
   f.numero_linea IS DISTINCT FROM s.numero_linea OR
   f.tipo_operacion IS DISTINCT FROM s.tipo_operacion OR
   f.regimen IS DISTINCT FROM s.regimen OR
   f.estado IS DISTINCT FROM s.estado OR
   f.valor_fob_usd IS DISTINCT FROM s.valor_fob_usd OR
   f.flete_usd IS DISTINCT FROM s.flete_usd OR
   f.seguro_usd IS DISTINCT FROM s.seguro_usd OR
   f.peso_neto_kg IS DISTINCT FROM s.peso_neto_kg OR
   f.tasa_cambio IS DISTINCT FROM s.tasa_cambio OR
   f.valor_fob_gtq IS DISTINCT FROM s.valor_fob_gtq OR
   f.actualizado_origen IS DISTINCT FROM s.actualizado_origen
) THEN UPDATE SET
   fecha_sk = s.fecha_sk,
   geografia_sk = s.geografia_sk,
   pais_sk = s.pais_sk,
   empresa_sk = s.empresa_sk,
   producto_sk = s.producto_sk,
   aduana_sk = s.aduana_sk,
   transporte_sk = s.transporte_sk,
   numero_dua = s.numero_dua,
   numero_linea = s.numero_linea,
   tipo_operacion = s.tipo_operacion,
   regimen = s.regimen,
   estado = s.estado,
   valor_fob_usd = s.valor_fob_usd,
   flete_usd = s.flete_usd,
   seguro_usd = s.seguro_usd,
   peso_neto_kg = s.peso_neto_kg,
   tasa_cambio = s.tasa_cambio,
   valor_fob_gtq = s.valor_fob_gtq,
   actualizado_origen = s.actualizado_origen
WHEN NOT MATCHED THEN INSERT (
   linea_id, fecha_sk, geografia_sk, pais_sk, empresa_sk, producto_sk,
   aduana_sk, transporte_sk, numero_dua, numero_linea, tipo_operacion, regimen, estado,
   valor_fob_usd, flete_usd, seguro_usd, peso_neto_kg, tasa_cambio, valor_fob_gtq, actualizado_origen
) VALUES (
   s.linea_id, s.fecha_sk, s.geografia_sk, s.pais_sk, s.empresa_sk, s.producto_sk,
   s.aduana_sk, s.transporte_sk, s.numero_dua, s.numero_linea, s.tipo_operacion, s.regimen,
   s.estado, s.valor_fob_usd, s.flete_usd, s.seguro_usd, s.peso_neto_kg, s.tasa_cambio,
   s.valor_fob_gtq, s.actualizado_origen
);
