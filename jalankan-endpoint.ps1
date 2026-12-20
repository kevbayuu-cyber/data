# Uji per endpoint Joara (GET / POST / PATCH) dengan JMeter. Taruh di folder yang sama dengan endpoint.jmx,
# seed-orders.sql, dan seed-payments.sql.
#
# Contoh:
#   .\jalankan-endpoint.ps1                                   # Fase 1: semua endpoint, 50 pengguna, 3 ulangan
#   .\jalankan-endpoint.ps1 -Endpoints register,orders_super,pay_decode -Users 10,100,200      # Fase 2
#   .\jalankan-endpoint.ps1 -Endpoints orders_super,orders_admin,pay_decode,pay_order -Users 50 -DataSize 1000,10000,50000   # Fase 3
param(
  [string[]]$Endpoints = @("me","login","register","orders_member","orders_id","orders_admin","orders_super","pay_order","pay_decode","patch_status","patch_markpaid","patch_paystatus"),
  [int[]]$Users    = @(50),
  [int[]]$DataSize = @(10000),
  [int]$Reps       = 3,
  [int]$Duration   = 60,
  [string]$ComposeDir = (Join-Path $PSScriptRoot "..\joara-microservices"),
  [string]$Jmeter     = "C:\apache-jmeter-5.6.3\bin\jmeter.bat"
)
$compose = Join-Path $ComposeDir "docker-compose.yml"
$jmx  = Join-Path $PSScriptRoot "endpoint.jmx"
$data = Join-Path $PSScriptRoot "data"
New-Item -ItemType Directory -Force $data | Out-Null
foreach ($f in @($jmx, $compose, $Jmeter, (Join-Path $PSScriptRoot "seed-orders.sql"), (Join-Path $PSScriptRoot "seed-payments.sql"))) {
  if (-not (Test-Path $f)) { throw "File tidak ditemukan: $f" }
}
if (($DataSize | Measure-Object -Minimum).Minimum -lt 300) { throw "DataSize minimal 300" }

function Wait-Health($port) {
  for ($i = 0; $i -lt 60; $i++) {
    try { $r = Invoke-WebRequest -Uri "http://localhost:$port/health" -UseBasicParsing -TimeoutSec 3; if ($r.StatusCode -eq 200) { return $true } } catch { }
    Start-Sleep -Seconds 3
  }
  return $false
}
function Post($url, $obj, $headers = @{}) {
  Invoke-RestMethod -Uri $url -Method Post -ContentType "application/json" -Headers $headers -Body ($obj | ConvertTo-Json -Depth 5) -ErrorAction Stop
}

function Setup-Sekali($n, $propFile) {
  Write-Host "  Reset database, jalankan ulang layanan..."
  docker compose -f $compose down -v 2>&1 | Out-Null
  docker compose -f $compose up -d 2>&1 | Out-Null
  foreach ($p in 3001, 3002, 3003) { if (-not (Wait-Health $p)) { throw "Layanan port $p tidak sehat. Cek: docker compose ps" } }
  Start-Sleep -Seconds 5

  # baca kunci rahasia asli dari container (nilainya bisa beda dari default)
  $appKey   = (docker compose -f $compose exec -T user-service printenv APP_KEY | Out-String).Trim()
  $intKey   = (docker compose -f $compose exec -T order-service printenv INTERNAL_KEY | Out-String).Trim()
  if (-not $appKey -or -not $intKey) { throw "Gagal membaca APP_KEY / INTERNAL_KEY dari container" }

  # akun & token
  Post "http://localhost:3001/auth/register" @{ name="Uji"; email="uji@demo.com"; phone="081111111111"; password="demo123" } | Out-Null
  $m = Post "http://localhost:3001/auth/login" @{ email="uji@demo.com"; password="demo123" }
  $k = Post "http://localhost:3001/auth/login" @{ email="kurir@demo.com"; password="demo123" }
  $key = @{ "x-app-key" = $appKey }
  $a = Post "http://localhost:3001/auth/staff-sync" @{ role="admin"; username="admin"; password="demo123"; storeId="store_joara" } $key
  $s = Post "http://localhost:3001/auth/staff-sync" @{ role="superadmin"; username="root"; password="demo123" } $key

  # satu order + QRIS asli (untuk uji /payments/decode)
  $auth = @{ Authorization = "Bearer $($m.token)" }
  $o = Post "http://localhost:3002/orders" @{ storeId="store_joara"; storeName="Mie Pedas Djora"; deliveryAddress="Jl. Raya Bungah 46"; paymentMethod="qris"; deliveryFee=6206;
        items=@(@{ menuId="m1"; menuName="Mie Pedas Level 1"; price=15000; quantity=1 }) } $auth
  if (-not $o.orderId) { throw "Order uji gagal dibuat" }
  $q = Post "http://localhost:3003/payments/qris" @{ orderId=$o.orderId } $auth
  if (-not $q.qrString) { throw "QRIS uji gagal dibuat" }

  # seed data volume (SQL langsung ke database, jauh lebih cepat dari lewat API)
  $so = (Get-Content (Join-Path $PSScriptRoot "seed-orders.sql") -Raw).Replace("__N__","$n").Replace("__MEMBER__",$m.user.id)
  $sp = (Get-Content (Join-Path $PSScriptRoot "seed-payments.sql") -Raw).Replace("__N__","$n")
  $so | docker compose -f $compose exec -T order-db psql -U joara -d joara_orders -q 2>&1 | Out-Null
  $sp | docker compose -f $compose exec -T payment-db psql -U joara -d joara_payments -q 2>&1 | Out-Null

  @(
    "tokenMember=$($m.token)", "tokenKurir=$($k.token)", "tokenAdmin=$($a.token)", "tokenSuper=$($s.token)",
    "qrString=$($q.qrString)", "internalKey=$intKey"
  ) | Set-Content -Path $propFile -Encoding ASCII
}

function Reset-Dan-Siapkan($n, $propFile) {
  for ($try = 1; $try -le 3; $try++) {
    try { Setup-Sekali $n $propFile; return $true }
    catch { Write-Host "  Setup gagal (percobaan $try dari 3): $($_.Exception.Message)"; Start-Sleep -Seconds 10 }
  }
  return $false
}

$total = $Endpoints.Count * $Users.Count * $DataSize.Count * $Reps
$i = 0
foreach ($n in $DataSize) { foreach ($u in $Users) { foreach ($ep in $Endpoints) { for ($r = 1; $r -le $Reps; $r++) {
  $i++
  $name = "ep_${ep}_${u}user_${r}_n${n}"
  Write-Host "[$i/$total] $name"
  $propFile = Join-Path $data "props_$name.properties"
  if (-not (Reset-Dan-Siapkan $n $propFile)) { Write-Host "  DILEWATI: setup gagal 3 kali. Ulangi percobaan ini nanti." ; continue }

  $statsFile = Join-Path $data "stats_$name.csv"
  $jmFile    = Join-Path $data "$name.csv"
  if (Test-Path $jmFile) { Remove-Item $jmFile }
  Set-Content -Path $statsFile -Value "time,container,cpu,mem"
  $job = Start-Job -ArgumentList $statsFile -ScriptBlock {
    param($f)
    while ($true) {
      $t = Get-Date -Format o
      docker stats --no-stream --format "{{.Name}},{{.CPUPerc}},{{.MemUsage}}" | ForEach-Object { "$t,$_" } | Add-Content -Path $f
    }
  }
  $out = & $Jmeter -n -t $jmx -q $propFile "-Jendpoint=$ep" "-Jthreads=$u" "-Jrampup=10" "-Jduration=$Duration" -l $jmFile
  Stop-Job $job; Remove-Job $job -Force
  Remove-Item $propFile -ErrorAction SilentlyContinue   # berisi token, jangan ikut terkirim
  Write-Host ("  " + ($out | Select-String "summary =" | Select-Object -Last 1))
} } } }
Write-Host "Selesai. Hasil mentah ada di: $data"
