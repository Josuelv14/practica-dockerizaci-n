#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
mkdir -p docs/evidencias
OUTPUT="docs/evidencias/02-persistencia.txt"

{
  echo "=== Levantamiento inicial con 2 replicas API ==="
  API_REPLICAS=2 docker compose up -d --build --scale api=2
  docker compose ps

  proxy_port="$(docker compose port proxy 8080 | python -c 'import sys; print(sys.stdin.read().strip().rsplit(":", 1)[-1])')"
  export PROXY_URL="http://localhost:${proxy_port}"

  python - <<'PY'
import json
import os
import urllib.request

base = os.environ["PROXY_URL"]
body = json.dumps({"product": "Persistencia evidenciada", "quantity": 1, "unit_price": "4.25"}).encode()
request = urllib.request.Request(
    base + "/orders/",
    data=body,
    headers={"Content-Type": "application/json", "X-Idempotency-Key": "persistencia-evidencia"},
    method="POST",
)
with urllib.request.urlopen(request, timeout=15) as response:
    order = json.loads(response.read())
    print(f"POST creado id={order['id']} status={order['status']} http={response.status}")
open("/tmp/persistencia-order-id", "w").write(order["id"])
PY
ORDER_ID="$(cat /tmp/persistencia-order-id)"

  echo "=== Reinicio SIN -v: docker compose down && up ==="
  docker compose down
  API_REPLICAS=2 docker compose up -d --scale api=2

  echo "=== Consultas GET despues del reinicio sin eliminar volumen ==="
  ok=0
  for attempt in $(seq 1 20); do
    code="$(curl -sS -o /dev/null -w '%{http_code}' "$PROXY_URL/orders/$ORDER_ID" || true)"
    echo "GET id=$ORDER_ID intento=$attempt status=$code"
    if [ "$code" = "200" ]; then ok=$((ok + 1)); fi
  done
  echo "GET 200 totales=$ok/20"

  echo "=== Reinicio con -v: docker compose down -v && up ==="
  docker compose down -v
  API_REPLICAS=2 docker compose up -d --scale api=2
  code="$(curl -sS -o /dev/null -w '%{http_code}' "$PROXY_URL/orders/$ORDER_ID" || true)"
  echo "GET id=$ORDER_ID despues de down -v status=$code"
} 2>&1 | tee "$OUTPUT"
