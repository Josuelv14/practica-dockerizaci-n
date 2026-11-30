#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
mkdir -p docs/evidencias
OUTPUT="docs/evidencias/05-escala.txt"

run_scale() {
  local replicas="$1"
  echo "=== Escala: $replicas replicas ==="
  API_REPLICAS="$replicas" docker compose up -d --scale api="$replicas"
  local proxy_port
  proxy_port="$(docker compose port proxy 8080 | python -c 'import sys; print(sys.stdin.read().strip().rsplit(":", 1)[-1])')"
  for attempt in $(seq 1 30); do
    headers="$(curl -sS -D - -o /dev/null "http://localhost:$proxy_port/health")"
    upstream="$(printf '%s' "$headers" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-upstream-addr"{print $2}')"
    echo "peticion=$attempt x-upstream-addr=$upstream"
  done
}

{
  run_scale 2
  run_scale 3
} 2>&1 | tee "$OUTPUT"
