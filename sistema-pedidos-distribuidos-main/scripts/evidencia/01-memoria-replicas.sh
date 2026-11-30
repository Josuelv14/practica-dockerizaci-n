#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
mkdir -p docs/evidencias
OUTPUT="docs/evidencias/01-memoria-replicas.txt"

{
  echo "=== Levantamiento con 2 replicas API ==="
  API_REPLICAS=2 docker compose up -d --build --scale api=2

  echo "=== Creacion y consultas repetidas ==="
  proxy_port="$(docker compose port proxy 8080 | python -c 'import sys; print(sys.stdin.read().strip().rsplit(":", 1)[-1])')"
  PROXY_PORT="$proxy_port" python - <<'PY'
import json
import time
import urllib.error
import urllib.request

base = "http://localhost:" + __import__("os").environ.get("PROXY_PORT", "8000")
orders = []

def request(method, path, body=None, headers=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(base + path, data=data, headers=headers or {}, method=method)
    try:
        response = urllib.request.urlopen(req, timeout=10)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        payload = response.read()
        upstream = response.headers.get("X-Upstream-Addr", "(sin encabezado)")
        return response.status, upstream, payload

for index in range(12):
    status, upstream, payload = request(
        "POST",
        "/orders/",
        {"product": "Prueba memoria", "quantity": 1, "unit_price": "1.00"},
        {"Content-Type": "application/json", "X-Idempotency-Key": f"memoria-{index}-{index:08d}"},
    )
    order_id = json.loads(payload)["id"]
    orders.append(order_id)
    print(f"POST clave=memoria-{index} id={order_id} status={status} upstream={upstream}")

counts = {}
upstream_counts = {}
for order_id in orders:
    for attempt in range(20):
        time.sleep(0.3)
        status, upstream, _ = request("GET", f"/orders/{order_id}")
        counts[status] = counts.get(status, 0) + 1
        key = (status, upstream)
        upstream_counts[key] = upstream_counts.get(key, 0) + 1
        print(f"GET id={order_id} intento={attempt + 1} status={status} upstream={upstream}")

print("=== Totales GET ===")
for status, count in sorted(counts.items()):
    print(f"HTTP {status}: {count}")
print("=== Totales por replica ===")
for (status, upstream), count in sorted(upstream_counts.items()):
    print(f"HTTP {status} upstream={upstream}: {count}")
PY
} 2>&1 | tee "$OUTPUT"
