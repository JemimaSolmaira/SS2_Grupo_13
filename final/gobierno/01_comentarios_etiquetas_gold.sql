-- Documentación y etiquetas de gold: cada tabla y cada columna que leen los tableros o Genie.
-- Etiquetas: dominio, pii (sí/no) y nivel_agregacion.

-- ===== Tablas gold de la Fase 2 =====
COMMENT ON TABLE ss2_grupo13.gold.comercio_diario IS 'Exportaciones, importaciones y balanza por día de aceptación (USD y GTQ). Solo líneas activas, válidas y con FOB > 0.';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN fecha COMMENT 'Día de aceptación de la DUA.';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN exportaciones_usd COMMENT 'Suma del FOB de exportación en USD.';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN importaciones_usd COMMENT 'Suma del FOB de importación en USD.';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN balanza_usd COMMENT 'Exportaciones menos importaciones en USD.';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN exportaciones_gtq COMMENT 'FOB de exportación en GTQ (tasa vigente por línea).';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN importaciones_gtq COMMENT 'FOB de importación en GTQ.';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN balanza_gtq COMMENT 'Balanza en GTQ.';
ALTER TABLE ss2_grupo13.gold.comercio_diario ALTER COLUMN lineas_sin_tasa COMMENT 'Líneas sin tipo de cambio; su GTQ no se incluye.';

COMMENT ON TABLE ss2_grupo13.gold.comercio_mensual IS 'Exportaciones, importaciones y balanza por mes (USD y GTQ).';
ALTER TABLE ss2_grupo13.gold.comercio_mensual ALTER COLUMN mes COMMENT 'Primer día del mes de aceptación.';
ALTER TABLE ss2_grupo13.gold.comercio_mensual ALTER COLUMN exportaciones_usd COMMENT 'Suma del FOB de exportación en USD.';
ALTER TABLE ss2_grupo13.gold.comercio_mensual ALTER COLUMN importaciones_usd COMMENT 'Suma del FOB de importación en USD.';
ALTER TABLE ss2_grupo13.gold.comercio_mensual ALTER COLUMN balanza_usd COMMENT 'Exportaciones menos importaciones en USD.';

COMMENT ON TABLE ss2_grupo13.gold.avance_meta_sac IS 'Exportaciones FOB reales contra la meta mensual por capítulo SAC (datos/metas.csv).';
ALTER TABLE ss2_grupo13.gold.avance_meta_sac ALTER COLUMN mes COMMENT 'Primer día del mes.';
ALTER TABLE ss2_grupo13.gold.avance_meta_sac ALTER COLUMN capitulo COMMENT 'Capítulo SAC (formato initcap).';
ALTER TABLE ss2_grupo13.gold.avance_meta_sac ALTER COLUMN real_fob_usd COMMENT 'Exportaciones FOB del mes; 0 si no hubo.';
ALTER TABLE ss2_grupo13.gold.avance_meta_sac ALTER COLUMN meta_fob_usd COMMENT 'Meta del mes; nula si no hay meta.';
ALTER TABLE ss2_grupo13.gold.avance_meta_sac ALTER COLUMN cumplimiento_pct COMMENT '100 × real / meta; nulo sin meta. No se suma ni se promedia.';
ALTER TABLE ss2_grupo13.gold.avance_meta_sac ALTER COLUMN sin_meta COMMENT 'Verdadero si el mes y capítulo no tienen meta.';

COMMENT ON TABLE ss2_grupo13.gold.cambios_dua IS 'DUA anuladas y rectificaciones de FOB capturadas por CDC, por día del cambio (hora de Guatemala).';
ALTER TABLE ss2_grupo13.gold.cambios_dua ALTER COLUMN fecha_evento COMMENT 'Día en que ocurrió el cambio en la fuente.';
ALTER TABLE ss2_grupo13.gold.cambios_dua ALTER COLUMN dua_anuladas COMMENT 'DUA distintas con evento d.';
ALTER TABLE ss2_grupo13.gold.cambios_dua ALTER COLUMN rectificaciones COMMENT 'Updates válidos de FOB.';
ALTER TABLE ss2_grupo13.gold.cambios_dua ALTER COLUMN fob_rectificado_neto_usd COMMENT 'Suma de FOB después − FOB antes.';
ALTER TABLE ss2_grupo13.gold.cambios_dua ALTER COLUMN fob_rectificado_abs_usd COMMENT 'Suma de la magnitud absoluta de las rectificaciones.';

COMMENT ON TABLE ss2_grupo13.gold.frescura IS 'Frescura por lote de CDC: del cambio en la fuente a la llegada a gold.';
ALTER TABLE ss2_grupo13.gold.frescura ALTER COLUMN lote COMMENT 'Identificador del lote de Kafka.';
ALTER TABLE ss2_grupo13.gold.frescura ALTER COLUMN latencia_seg COMMENT 'Segundos entre el último cambio del lote y su llegada a gold.';
ALTER TABLE ss2_grupo13.gold.frescura ALTER COLUMN llegada_gold COMMENT 'Instante en que gold procesó el lote.';

COMMENT ON TABLE ss2_grupo13.gold.exportaciones_tamano IS 'Exportaciones por mes y tamaño de empresa vigente al declarar (historia SCD2).';
COMMENT ON TABLE ss2_grupo13.gold.comercio_contexto_anual IS 'Comercio sintético anual con indicadores del Banco Mundial (variante dlt).';
COMMENT ON VIEW  ss2_grupo13.gold.v_lineas IS 'Vista base: una fila por línea de DUA activa y válida, con capítulo, tasa y FOB en GTQ. Fuente de la metric view principal.';

-- Bitácoras del DAG de Airflow (Fase 2): las escribe el Job ss2_fase2_bitacora_gold.
COMMENT ON TABLE ss2_grupo13.gold.bitacora_ingesta IS 'Bitácora de ingesta del DAG de CDC: una fila por lote y tópico depositado en el volumen, con conteos por operación, duración y estado.';
COMMENT ON TABLE ss2_grupo13.gold.bitacora_cdc IS 'Bitácora de CDC por lote y tópico: eventos por operación (insert, update, delete, snapshot, tombstone), latencia y resultado del Job.';

-- ===== Etiquetas =====
ALTER SCHEMA ss2_grupo13.gold SET TAGS ('dominio' = 'comercio_exterior', 'capa' = 'gold');
ALTER TABLE ss2_grupo13.gold.comercio_diario         SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'dia');
ALTER TABLE ss2_grupo13.gold.comercio_mensual        SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'mes');
ALTER TABLE ss2_grupo13.gold.avance_meta_sac         SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'mes_capitulo');
ALTER TABLE ss2_grupo13.gold.cambios_dua             SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'dia');
ALTER TABLE ss2_grupo13.gold.frescura                SET TAGS ('dominio' = 'operacion', 'pii' = 'no', 'nivel_agregacion' = 'lote');
ALTER TABLE ss2_grupo13.gold.exportaciones_tamano    SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'mes_tamano');
ALTER TABLE ss2_grupo13.gold.comercio_contexto_anual SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'anio');
ALTER VIEW  ss2_grupo13.gold.v_lineas                SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'linea_dua');
ALTER TABLE ss2_grupo13.gold.fact_operacion_comercio SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'no', 'nivel_agregacion' = 'linea_dua', 'origen' = 'fase1');
ALTER TABLE ss2_grupo13.gold.dim_empresa             SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'si', 'nivel_agregacion' = 'empresa_version', 'scd' = 'tipo2');
ALTER TABLE ss2_grupo13.gold.operacion_lotes         SET TAGS ('dominio' = 'operacion', 'pii' = 'no', 'nivel_agregacion' = 'lote');
ALTER TABLE ss2_grupo13.gold.operacion_sla           SET TAGS ('dominio' = 'operacion', 'pii' = 'no', 'nivel_agregacion' = 'corrida');
ALTER TABLE ss2_grupo13.gold.operacion_tareas        SET TAGS ('dominio' = 'operacion', 'pii' = 'no', 'nivel_agregacion' = 'corrida_tarea');
ALTER TABLE ss2_grupo13.gold.bitacora_ingesta        SET TAGS ('dominio' = 'operacion', 'pii' = 'no', 'nivel_agregacion' = 'lote_topico');
ALTER TABLE ss2_grupo13.gold.bitacora_cdc            SET TAGS ('dominio' = 'operacion', 'pii' = 'no', 'nivel_agregacion' = 'lote_topico');

-- Datos de empresa: la razón social identifica a una persona jurídica.
ALTER TABLE ss2_grupo13.silver.empresa SET TAGS ('dominio' = 'comercio_exterior', 'pii' = 'si');
ALTER TABLE ss2_grupo13.silver.empresa ALTER COLUMN razon_social SET TAGS ('pii' = 'si', 'tipo_dato' = 'nombre_empresa');

-- ===== Certificación (tablas y vistas que usan los tableros y Genie) =====
ALTER TABLE ss2_grupo13.gold.comercio_diario         SET TAGS ('system.certification_status' = 'certified');
ALTER TABLE ss2_grupo13.gold.comercio_mensual        SET TAGS ('system.certification_status' = 'certified');
ALTER TABLE ss2_grupo13.gold.avance_meta_sac         SET TAGS ('system.certification_status' = 'certified');
ALTER TABLE ss2_grupo13.gold.cambios_dua             SET TAGS ('system.certification_status' = 'certified');
ALTER TABLE ss2_grupo13.gold.frescura                SET TAGS ('system.certification_status' = 'certified');
ALTER VIEW  ss2_grupo13.gold.v_lineas                SET TAGS ('system.certification_status' = 'certified');
ALTER TABLE ss2_grupo13.gold.fact_operacion_comercio SET TAGS ('system.certification_status' = 'certified');
