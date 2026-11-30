#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
mkdir -p docs/evidencias
export API_REPLICAS=2
export PROXY_URL="http://localhost:8000"
python scripts/evidencia/06-caida-durante-pedidos.py
