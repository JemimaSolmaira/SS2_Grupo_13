#!/usr/bin/env bash
# Crea los grupos de los tres roles (lo ejecuta un administrador del workspace, una sola vez).
# Uso: PERFIL=ss2-prod ./00_grupos.sh <correo_integrante_1> <correo_integrante_2> <correo_integrante_3>
set -euo pipefail
PERFIL="${PERFIL:-ss2-prod}"
for g in ss2_ejecutivo ss2_analista ss2_equipo; do
  databricks groups create --display-name "$g" -p "$PERFIL" >/dev/null 2>&1 && echo "creado $g" || echo "ya existe $g"
done
id_equipo=$(databricks groups list -p "$PERFIL" --filter 'displayName eq "ss2_equipo"' -o json | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["id"])')
for correo in "$@"; do
  id_usuario=$(databricks users list -p "$PERFIL" --filter "userName eq \"$correo\"" -o json | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["id"])')
  databricks groups patch "$id_equipo" -p "$PERFIL" --json "{\"Operations\":[{\"op\":\"add\",\"path\":\"members\",\"value\":[{\"value\":\"$id_usuario\"}]}],\"schemas\":[\"urn:ietf:params:scim:api:messages:2.0:PatchOp\"]}"
  echo "agregado $correo a ss2_equipo"
done
