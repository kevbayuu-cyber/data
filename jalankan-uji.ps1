# Menjalankan semua percobaan load test secara otomatis.
# Letakkan file ini di folder yang sama dengan login.jmx dan alur.jmx.
#   .\jalankan-uji.ps1                      -> skenario login (default)
#   .\jalankan-uji.ps1 -Skenario alur       -> skenario order + pembayaran
param(
  [ValidateSet("login","alur")][string]$Skenario = "login",
  [string]$ComposeDir = (Join-Path $PSScriptRoot "..\joara-microservices"),
  [string]$Jmeter     = "C:\apache-jmeter-5.6.3\bin\jmeter.bat",
  [int[]]$Users       = @(10, 50, 100, 200),
  [int]$Reps          = 3,
  [int]$Duration      = 60
)

$compose = Join-Path $ComposeDir "docker-compose.yml"
$jmx     = Join-Path $PSScriptRoot "$Skenario.jmx"
$data    = Join-Path $PSScriptRoot "data"
New-Item -ItemType Directory -Force $data | Out-Null

if (-not (Test-Path $jmx))     { throw "$Skenario.jmx tidak ditemukan di $PSScriptRoot" }
if (-not (Test-Path $compose)) { throw "docker-compose.yml tidak ditemukan di $ComposeDir" }
if (-not (Test-Path $Jmeter))  { throw "jmeter.bat tidak ditemukan di $Jmeter" }

function Wait-Health($port) {
  for ($i = 0; $i -lt 60; $i++) {
    try {
      $r = Invoke-WebRequest -Uri "http://localhost:$port/health" -UseBasicParsing -TimeoutSec 3
      if ($r.StatusCode -eq 200) { return $true }
    } catch { }
    Start-Sleep -Seconds 3
  }
  return $false
}

function Reset-Backend {
  Write-Host "  Reset database dan jalankan ulang layanan..."
  docker compose -f $compose down -v 2>&1 | Out-Null
  docker compose -f $compose up -d 2>&1 | Out-Null
  foreach ($p in 3001, 3002, 3003) {
    if (-not (Wait-Health $p)) { throw "Layanan di port $p tidak sehat setelah 3 menit. Cek: docker compose ps" }
  }
  Start-Sleep -Seconds 5
  $body = @{ name = "Uji"; email = "uji@demo.com"; phone = "081111111111"; password = "demo123" } | ConvertTo-Json
  Invoke-RestMethod -Uri "http://localhost:3001/auth/register" -Method Post -ContentType "application/json" -Body $body | Out-Null
}

$total = $Users.Count * $Reps
$n = 0
foreach ($u in $Users) {
  for ($r = 1; $r -le $Reps; $r++) {
    $n++
    $name = "${Skenario}_${u}user_$r"
    Write-Host "[$n/$total] $name"
    Reset-Backend

    $statsFile = Join-Path $data "stats_$name.csv"
    $jmFile    = Join-Path $data "$name.csv"
    if (Test-Path $jmFile) { Remove-Item $jmFile }
    Set-Content -Path $statsFile -Value "time,container,cpu,mem"

    $job = Start-Job -ArgumentList $statsFile -ScriptBlock {
      param($f)
      while ($true) {
        $t = Get-Date -Format o
        docker stats --no-stream --format "{{.Name}},{{.CPUPerc}},{{.MemUsage}}" |
          ForEach-Object { "$t,$_" } | Add-Content -Path $f
      }
    }

    $out = & $Jmeter -n -t $jmx "-Jthreads=$u" "-Jrampup=10" "-Jduration=$Duration" -l $jmFile
    Stop-Job $job; Remove-Job $job -Force

    $line = $out | Select-String "summary =" | Select-Object -Last 1
    Write-Host "  $line"
  }
}
Write-Host "Selesai. Hasil mentah ada di: $data"
