$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root
$output = Join-Path $root "docs\evidencias\05-escala.txt"
New-Item -ItemType Directory -Force -Path (Split-Path $output) | Out-Null

Start-Transcript -Path $output -Force | Out-Null
try {
    foreach ($replicas in 2, 3) {
        Write-Output "=== Escala: $replicas replicas ==="
        $env:API_REPLICAS = "$replicas"
        docker compose up -d --scale api=$replicas
        $publishedPort = docker compose port proxy 8080
        $proxyPort = ($publishedPort -split ":")[-1]
        for ($attempt = 1; $attempt -le 30; $attempt++) {
            $response = Invoke-WebRequest -Uri "http://localhost:$proxyPort/health" -UseBasicParsing
            $upstream = $response.Headers["X-Upstream-Addr"]
            Write-Output "peticion=$attempt x-upstream-addr=$upstream"
        }
    }
}
finally { Stop-Transcript | Out-Null }
