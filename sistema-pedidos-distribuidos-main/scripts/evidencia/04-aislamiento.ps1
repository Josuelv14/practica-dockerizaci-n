$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $root
$output = Join-Path $root "docs\evidencias\04-aislamiento.txt"
New-Item -ItemType Directory -Force -Path (Split-Path $output) | Out-Null

Start-Transcript -Path $output -Force | Out-Null
try {
    Write-Output "=== Levantamiento con 2 replicas ==="
    $env:API_REPLICAS = "2"
    docker compose up -d --build --scale api=2
    docker compose ps

    Write-Output "=== Puertos desde el host ==="
    foreach ($port in 50051, 50052, 5432) {
        $client = New-Object System.Net.Sockets.TcpClient
        try {
            $result = $client.BeginConnect("127.0.0.1", $port, $null, $null)
            if (-not $result.AsyncWaitHandle.WaitOne(1000)) { throw "timeout" }
            $client.EndConnect($result)
            Write-Output "host localhost:$port -> ALCANZABLE"
        }
        catch { Write-Output "host localhost:$port -> NO alcanzable" }
        finally { $client.Dispose() }
    }

    Write-Output "=== Alcance desde contenedor api ==="
    docker compose exec -T api python -c "import socket; ports=[('billing',50051),('kitchen',50052),('db',5432)]; [(print(f'api -> {h}:{p} -> ALCANZABLE') if (lambda s: (s.settimeout(2), s.connect((h,p)), s.close()))(socket.socket()) else None) for h,p in ports]"

    Write-Output "=== Usuarios de los procesos propios ==="
    foreach ($service in "api", "billing", "kitchen", "db", "proxy") {
        Write-Output "--- $service"
        docker compose exec -T $service id
    }
}
finally { Stop-Transcript | Out-Null }
