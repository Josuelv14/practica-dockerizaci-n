$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root
$evidenceDir = Join-Path $root "docs\evidencias"
New-Item -ItemType Directory -Force -Path $evidenceDir | Out-Null
$output = Join-Path $evidenceDir "01-memoria-replicas.txt"

Start-Transcript -Path $output -Force | Out-Null
try {
    Write-Output "=== Levantamiento con 2 replicas API ==="
    $env:API_REPLICAS = "2"
    docker compose up -d --build --scale api=2

    $publishedPort = docker compose port proxy 8080
    if ($LASTEXITCODE -ne 0) { throw "No se pudo consultar el puerto publicado del proxy" }
    $proxyPort = ($publishedPort -split ":")[-1]
    $base = "http://localhost:$proxyPort"
    $orders = @()
    Write-Output "=== Creacion y consultas repetidas ==="

    for ($index = 0; $index -lt 12; $index++) {
        $key = "memoria-$index-$('{0:D8}' -f $index)"
        $body = @{ product = "Prueba memoria"; quantity = 1; unit_price = "1.00" } | ConvertTo-Json -Compress
        $response = Invoke-WebRequest -Uri "$base/orders/" -Method Post `
            -Headers @{ "X-Idempotency-Key" = $key } -ContentType "application/json" `
            -Body $body -UseBasicParsing -TimeoutSec 10
        $order = $response.Content | ConvertFrom-Json
        $orders += $order.id
        Write-Output "POST clave=$key id=$($order.id) status=$([int]$response.StatusCode) upstream=$($response.Headers['X-Upstream-Addr'])"
    }

    $counts = @{}
    $upstreamCounts = @{}
    foreach ($orderId in $orders) {
        for ($attempt = 1; $attempt -le 20; $attempt++) {
            Start-Sleep -Milliseconds 300
            try {
                $response = Invoke-WebRequest -Uri "$base/orders/$orderId" -Method Get -UseBasicParsing -TimeoutSec 10
                $status = [int]$response.StatusCode
                $upstream = $response.Headers["X-Upstream-Addr"]
            }
            catch {
                $errorResponse = $_.Exception.Response
                if ($null -eq $errorResponse) { throw }
                $status = [int]$errorResponse.StatusCode
                $upstream = $errorResponse.Headers["X-Upstream-Addr"]
            }
            if (-not $counts.ContainsKey($status)) { $counts[$status] = 0 }
            $counts[$status]++
            $groupKey = "$status|$upstream"
            if (-not $upstreamCounts.ContainsKey($groupKey)) { $upstreamCounts[$groupKey] = 0 }
            $upstreamCounts[$groupKey]++
            Write-Output "GET id=$orderId intento=$attempt status=$status upstream=$upstream"
        }
    }

    Write-Output "=== Totales GET ==="
    foreach ($status in ($counts.Keys | Sort-Object)) {
        Write-Output "HTTP $status`: $($counts[$status])"
    }
    Write-Output "=== Totales por replica ==="
    foreach ($groupKey in ($upstreamCounts.Keys | Sort-Object)) {
        Write-Output "HTTP $groupKey`: $($upstreamCounts[$groupKey])"
    }
}
finally {
    Stop-Transcript | Out-Null
}
