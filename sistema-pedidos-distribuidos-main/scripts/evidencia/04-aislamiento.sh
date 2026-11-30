#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
mkdir -p docs/evidencias
OUTPUT="docs/evidencias/04-aislamiento.txt"

{
  echo "=== Levantamiento con 2 replicas ==="
  API_REPLICAS=2 docker compose up -d --build --scale api=2
  docker compose ps

  echo "=== Puertos desde el host ==="
  python - <<'PY'
import socket
for port in (50051, 50052, 5432):
    sock = socket.socket()
    sock.settimeout(1)
    try:
        sock.connect(("127.0.0.1", port))
        print(f"host localhost:{port} -> ALCANZABLE")
    except OSError as exc:
        print(f"host localhost:{port} -> NO alcanzable ({exc.__class__.__name__})")
    finally:
        sock.close()
PY

  echo "=== Alcance desde contenedor api ==="
  docker compose exec -T api python - <<'PY'
import socket
for host, port in (("billing", 50051), ("kitchen", 50052), ("db", 5432)):
    sock = socket.socket()
    sock.settimeout(2)
    try:
        sock.connect((host, port))
        print(f"api -> {host}:{port} -> ALCANZABLE")
    except OSError as exc:
        print(f"api -> {host}:{port} -> NO alcanzable ({exc.__class__.__name__})")
    finally:
        sock.close()
PY

  echo "=== Usuarios de los procesos propios ==="
  for service in api billing kitchen db proxy; do
    echo "--- $service"
    docker compose exec -T "$service" id 2>&1 || true
  done
} 2>&1 | tee "$OUTPUT"
