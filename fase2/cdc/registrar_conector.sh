
#!/usr/bin/env bash

set -euo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ -f "$BASE_DIR/.env" ]; then
    set -a
    source "$BASE_DIR/.env"
    set +a
fi

: "${FUENTE_PASSWORD:?Debe configurar FUENTE_PASSWORD}"

CONNECT_URL="${CONNECT_URL:-http://localhost:8083}"
CONNECTOR_NAME="ss2-comercio-exterior"

echo "Registrando conector Debezium..."

python -c '
import json
import os
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    config = json.load(f)["config"]

config["database.password"] = os.environ["FUENTE_PASSWORD"]

print(json.dumps(config))
' "$BASE_DIR/cdc/conector.json" |
curl --fail-with-body --silent --show-error \
    -X PUT \
    -H "Content-Type: application/json" \
    --data-binary @- \
    "$CONNECT_URL/connectors/$CONNECTOR_NAME/config"

echo
echo "Conector registrado."
