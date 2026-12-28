#!/usr/bin/env bash
# Crea los grupos de los tres roles como grupos DE CUENTA (lo ejecuta un administrador del workspace, una sola vez).
# Unity Catalog solo acepta grupos de cuenta en un GRANT: un grupo local del workspace (databricks groups create)
# da PRINCIPAL_DOES_NOT_EXIST. Por eso se usa el proxy SCIM de cuenta del workspace (/api/2.0/account/scim/v2).
# Uso: PERFIL=ss2-prod ./00_grupos.sh <correo_integrante_1> <correo_integrante_2> <correo_integrante_3>
set -euo pipefail
PERFIL="${PERFIL:-ss2-prod}"
SCIM=/api/2.0/account/scim/v2

id_grupo() {
  databricks api get "$SCIM/Groups?filter=displayName%20eq%20%22$1%22" -p "$PERFIL" -o json 2>/dev/null |
    python3 -c 'import sys,json; r=json.load(sys.stdin).get("Resources") or []; print(r[0]["id"] if r else "")'
}

for g in ss2_ejecutivo ss2_analista ss2_equipo; do
  if [ -n "$(id_grupo "$g")" ]; then
    echo "ya existe $g"
  else
    databricks api post "$SCIM/Groups" -p "$PERFIL" --json "{\"displayName\":\"$g\",\"schemas\":[\"urn:ietf:params:scim:schemas:core:2.0:Group\"]}" >/dev/null
    echo "creado $g"
  fi
done

id_equipo=$(id_grupo ss2_equipo)
for correo in "$@"; do
  id_usuario=$(databricks users list -p "$PERFIL" --filter "userName eq \"$correo\"" -o json | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["id"])')
  databricks api patch "$SCIM/Groups/$id_equipo" -p "$PERFIL" --json "{\"schemas\":[\"urn:ietf:params:scim:api:messages:2.0:PatchOp\"],\"Operations\":[{\"op\":\"add\",\"path\":\"members\",\"value\":[{\"value\":\"$id_usuario\"}]}]}" >/dev/null
  echo "agregado $correo a ss2_equipo"
done
