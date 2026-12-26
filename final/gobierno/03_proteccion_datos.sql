-- Protección de datos.
-- 1) Máscara de columna: la razón social de las empresas solo la ve el equipo; los demás ven un código.
-- 2) Filtro por región con una vista dinámica: un usuario regional solo ve las aduanas de su región.

CREATE SCHEMA IF NOT EXISTS ss2_grupo13.gobierno COMMENT 'Funciones y tablas de gobierno: máscaras, filtros y accesos.';

-- ===== 1. Máscara de columna =====
CREATE OR REPLACE FUNCTION ss2_grupo13.gobierno.mascara_razon_social(razon_social STRING, codigo STRING)
RETURNS STRING
COMMENT 'Muestra la razón social solo a ss2_equipo; a los demás les muestra el código de la empresa.'
RETURN CASE WHEN is_account_group_member('ss2_equipo') THEN razon_social ELSE concat('Empresa ', codigo) END;

ALTER TABLE ss2_grupo13.silver.empresa
  ALTER COLUMN razon_social SET MASK ss2_grupo13.gobierno.mascara_razon_social USING COLUMNS (codigo);

-- ===== 2. Filtro de filas por región (vista dinámica) =====
CREATE TABLE IF NOT EXISTS ss2_grupo13.gobierno.acceso_regional (
  usuario STRING COMMENT 'Correo del usuario regional.',
  region  STRING COMMENT 'Región de los departamentos que puede ver (silver.departamento.region).'
) COMMENT 'Usuarios regionales y la región que pueden consultar.';

CREATE OR REPLACE VIEW ss2_grupo13.gold.v_comercio_regional
COMMENT 'Comercio por línea con filtro de filas: ss2_equipo y ss2_analista ven todo; un usuario de gobierno.acceso_regional solo ve las aduanas de su región.'
AS
SELECT l.*, dep.region AS region_aduana, dep.nombre AS departamento_aduana
FROM ss2_grupo13.gold.v_lineas l
JOIN ss2_grupo13.silver.aduana a ON a.id = l.aduana_id
JOIN ss2_grupo13.silver.departamento dep ON dep.id = a.departamento_id
WHERE is_account_group_member('ss2_equipo')
   OR is_account_group_member('ss2_analista')
   OR dep.region IN (SELECT region FROM ss2_grupo13.gobierno.acceso_regional WHERE usuario = current_user());

-- Ejemplo de usuario regional (cambiar el correo por un usuario de prueba):
-- INSERT INTO ss2_grupo13.gobierno.acceso_regional VALUES ('usuario.regional@ejemplo.com', 'Suroccidente');

-- Comprobación: como integrante del equipo se ven todas las regiones.
SELECT region_aduana, count(*) FROM ss2_grupo13.gold.v_comercio_regional GROUP BY 1 ORDER BY 1;
SELECT codigo, razon_social FROM ss2_grupo13.silver.empresa LIMIT 3;
