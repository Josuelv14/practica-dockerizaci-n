$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ([System.Guid]::NewGuid().ToString())
New-Item -ItemType Directory -Force -Path $temp | Out-Null
try {
    git -C $root clone . (Join-Path $temp "repo")
    Set-Location (Join-Path $temp "repo")
    if (-not (Test-Path ".env.example") -and (Test-Path "sistema-pedidos-distribuidos-main\.env.example")) {
        Set-Location "sistema-pedidos-distribuidos-main"
    }
    if (-not (Test-Path ".env")) {
        Copy-Item ".env.example" ".env"
    }
    docker compose up -d --build
    docker compose ps
}
finally {
    Remove-Item -Recurse -Force $temp
}
