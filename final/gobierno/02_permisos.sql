-- Permisos por rol. Grupos: ver 00_grupos.sh.
--   ss2_ejecutivo: solo lee la capa semántica (metric views).
--   ss2_analista:  lee gold, semantica y analitica.
--   ss2_equipo:    escribe en todo el catálogo (los integrantes y el usuario que corre el Job).

GRANT USE CATALOG ON CATALOG ss2_grupo13 TO `ss2_ejecutivo`;
GRANT USE SCHEMA, SELECT ON SCHEMA ss2_grupo13.semantica TO `ss2_ejecutivo`;

GRANT USE CATALOG ON CATALOG ss2_grupo13 TO `ss2_analista`;
GRANT USE SCHEMA, SELECT ON SCHEMA ss2_grupo13.gold      TO `ss2_analista`;
GRANT USE SCHEMA, SELECT ON SCHEMA ss2_grupo13.semantica TO `ss2_analista`;
GRANT USE SCHEMA, SELECT ON SCHEMA ss2_grupo13.analitica TO `ss2_analista`;

GRANT ALL PRIVILEGES ON CATALOG ss2_grupo13 TO `ss2_equipo`;

-- Comprobación (capturar para la evidencia)
SHOW GRANTS ON CATALOG ss2_grupo13;
SHOW GRANTS ON SCHEMA ss2_grupo13.semantica;
SHOW GRANTS ON SCHEMA ss2_grupo13.gold;
SHOW GRANTS `ss2_ejecutivo` ON SCHEMA ss2_grupo13.gold;   -- vacío: el ejecutivo no lee gold
