# Databricks notebook source
# MAGIC %md
# MAGIC # Ejecutar un archivo SQL versionado (tarea del Job)
# MAGIC Se usa para reaplicar en cada corrida el gobierno de gold (comentarios, etiquetas y certificación), porque las tablas gold
# MAGIC de la Fase 2 se recrean con `CREATE OR REPLACE`. Las sentencias sobre objetos que todavía no existen se informan y se omiten.

# COMMAND ----------
dbutils.widgets.text("catalogo", "ss2_grupo13")
dbutils.widgets.text("archivo", "gobierno/01_comentarios_etiquetas_gold.sql")
C = dbutils.widgets.get("catalogo")
import json, os, re

# Raíz de los archivos del bundle: .../files (este notebook está en .../files/final/plataforma)
nb = dbutils.notebook.entry_point.getDbutils().notebook().getContext().notebookPath().get()
raiz_final = "/Workspace" + nb.split("/final/plataforma/")[0] + "/final"
ruta = f"{raiz_final}/{dbutils.widgets.get('archivo')}"
texto = open(ruta, encoding="utf-8").read().replace("ss2_grupo13.", f"{C}.")

ok, omitidas, sin_permiso = 0, [], []
for st in re.split(r";\s*\n", texto):
    st = "\n".join(l for l in st.splitlines() if not l.strip().startswith("--")).strip()
    if not st:
        continue
    try:
        spark.sql(st)
        ok += 1
    except Exception as e:
        msg = str(e)
        if "TABLE_OR_VIEW_NOT_FOUND" in msg or "does not exist" in msg:
            omitidas.append(st.split("\n")[0][:100])
        elif "system." in st and "tag policies" in msg:
            # Las etiquetas del sistema (system.certification_status) exigen el permiso ASSIGN sobre la
            # política de etiquetas, que concede un administrador de la cuenta. Sin él se informa y se sigue.
            sin_permiso.append(st.split("\n")[0][:100])
        else:
            raise
print(f"ejecutadas={ok}  omitidas={len(omitidas)}  sin_permiso={len(sin_permiso)}")
for s in sin_permiso:
    print("  SIN PERMISO:", s)
dbutils.notebook.exit(json.dumps({"archivo": ruta, "ejecutadas": ok, "omitidas": omitidas, "sin_permiso": sin_permiso}))
