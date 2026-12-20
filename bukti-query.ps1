# Bukti penyebab (EXPLAIN ANALYZE) untuk query yang diduga berat. Hasil: bukti-query.txt
#   .\bukti-query.ps1 -DataSize 50000
param([int]$DataSize = 50000,
  [string]$ComposeDir = (Join-Path $PSScriptRoot "..\joara-microservices"))
$compose = Join-Path $ComposeDir "docker-compose.yml"
docker compose -f $compose down -v 2>&1 | Out-Null
docker compose -f $compose up -d 2>&1 | Out-Null
Start-Sleep -Seconds 25
$so = (Get-Content (Join-Path $PSScriptRoot "seed-orders.sql") -Raw).Replace("__N__","$DataSize").Replace("__MEMBER__","member-uji")
$sp = (Get-Content (Join-Path $PSScriptRoot "seed-payments.sql") -Raw).Replace("__N__","$DataSize")
$so | docker compose -f $compose exec -T order-db psql -U joara -d joara_orders -q 2>&1 | Out-Null
$sp | docker compose -f $compose exec -T payment-db psql -U joara -d joara_payments -q 2>&1 | Out-Null
$out = Join-Path $PSScriptRoot "bukti-query.txt"
"Data: $DataSize baris orders dan payments`n" | Set-Content $out
function Q($svc, $db, $judul, $sql) {
  "=== $judul`n$sql" | Add-Content $out
  "EXPLAIN (ANALYZE) $sql;" | docker compose -f $compose exec -T $svc psql -U joara -d $db 2>&1 | Add-Content $out
  "" | Add-Content $out
}
Q order-db joara_orders "GET /orders (member)"      "SELECT * FROM orders WHERE member_id = 'member-uji' ORDER BY created_at DESC LIMIT 200"
Q order-db joara_orders "GET /orders (admin, per toko)" "SELECT * FROM orders WHERE store_id = 'store_joara' ORDER BY created_at DESC LIMIT 200"
Q order-db joara_orders "GET /orders (superadmin, semua)" "SELECT * FROM orders ORDER BY created_at DESC LIMIT 200"
Q order-db joara_orders "GET /orders/:id (pembanding, primary key)" "SELECT * FROM orders WHERE id = 'SEED777'"
Q payment-db joara_payments "POST /payments/decode: cari qr_string" "SELECT * FROM payments WHERE qr_string = '00020101021226SEEDQR0000049999' ORDER BY created_at DESC LIMIT 1"
Q payment-db joara_payments "expireOldPayments() global (dipanggil decode)" "UPDATE payments SET status='expired', updated_at=now() WHERE status='pending' AND expires_at <= now()"
Q payment-db joara_payments "GET /payments/order/:id (pembanding, ada index)" "SELECT * FROM payments WHERE order_id = 'SEED777' ORDER BY created_at DESC LIMIT 1"
Write-Host "Selesai: $out"
