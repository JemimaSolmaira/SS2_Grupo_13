-- Esquemas del proyecto final. Los crea el dueño del catálogo (una sola vez).
-- Idempotente: se puede volver a ejecutar sin efecto.
CREATE SCHEMA IF NOT EXISTS ss2_grupo13.semantica
  COMMENT 'Capa semántica: metric views de Unity Catalog. Cada KPI se define una sola vez aquí.';
CREATE SCHEMA IF NOT EXISTS ss2_grupo13.analitica
  COMMENT 'Resultados de analítica descriptiva, diagnóstica, anomalías y pronósticos. Los actualiza el Job.';
