$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root
$evidenceDir = Join-Path $root "docs\evidencias"
New-Item -ItemType Directory -Force -Path $evidenceDir | Out-Null
$output = Join-Path $evidenceDir "02-persistencia.txt"

Start-Transcript -Path $output -Force | Out-Null
try {
    Write-Output "=== Levantamiento inicial con 2 replicas API ==="
    $env:API_REPLICAS = "2"
    docker compose up -d --build --scale api=2
    docker compose ps

    $publishedPort = docker compose port proxy 8080
    $proxyPort = ($publishedPort -split ":")[-1]
    $base = "http://localhost:$proxyPort"

    $body = @{ product = "Persistencia evidenciada"; quantity = 1; unit_price = "4.25" } | ConvertTo-Json -Compress
    $response = Invoke-RestMethod -Uri "$base/orders/" -Method Post `
        -Headers @{ "X-Idempotency-Key" = "persistencia-evidencia" } `
        -ContentType "application/json" -Body $body -TimeoutSec 15
    $orderId = $response.id
    Write-Output "POST creado id=$orderId status=$($response.status)"

    Write-Output "=== Reinicio SIN -v: docker compose down && up ==="
    docker compose down
    docker compose up -d --scale api=2

    Write-Output "=== Consultas GET despues del reinicio sin eliminar volumen ==="
    $ok = 0
    for ($attempt = 1; $attempt -le 20; $attempt++) {
        try {
            $get = Invoke-WebRequest -Uri "$base/orders/$orderId" -Method Get -UseBasicParsing -TimeoutSec 10
            $code = [int]$get.StatusCode
            if ($code -eq 200) { $ok++ }
        }
        catch {
            $code = [int]$_.Exception.Response.StatusCode
        }
        Write-Output "GET id=$orderId intento=$attempt status=$code"
    }
    Write-Output "GET 200 totales=$ok/20"

    Write-Output "=== Reinicio con -v: docker compose down -v && up ==="
    docker compose down -v
    docker compose up -d --scale api=2
    try {
        $get = Invoke-WebRequest -Uri "$base/orders/$orderId" -Method Get -UseBasicParsing -TimeoutSec 10
        $code = [int]$get.StatusCode
    }
    catch {
        $code = [int]$_.Exception.Response.StatusCode
    }
    Write-Output "GET id=$orderId despues de down -v status=$code"
}
finally {
    Stop-Transcript | Out-Null
}
