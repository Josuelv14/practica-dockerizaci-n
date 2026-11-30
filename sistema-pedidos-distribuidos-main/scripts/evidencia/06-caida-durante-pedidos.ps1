$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root
$env:API_REPLICAS = "2"
$env:PROXY_URL = "http://localhost:8000"
python "scripts/evidencia/06-caida-durante-pedidos.py"
