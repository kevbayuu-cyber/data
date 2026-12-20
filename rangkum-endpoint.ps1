# Merangkum hasil uji per endpoint menjadi ringkasan_endpoint.csv (satu baris per percobaan).
#   .\rangkum-endpoint.ps1
$data = Join-Path $PSScriptRoot "data"
function Get-MaxCpu($byC, $pattern) {
  $m = $byC | Where-Object { $_.c -like $pattern } | Sort-Object cpu -Descending | Select-Object -First 1
  if ($m) { return $m.cpu } else { return "" }
}
$rows = @()
foreach ($f in Get-ChildItem $data -Filter "ep_*.csv" | Where-Object { $_.Name -notlike "stats_*" }) {
  if ($f.BaseName -notmatch '^ep_(\w+)_(\d+)user_(\d+)_n(\d+)$') { continue }
  $ep = $Matches[1]; $users = [int]$Matches[2]; $rep = [int]$Matches[3]; $nData = [int]$Matches[4]
  $d = @(Import-Csv $f.FullName)
  if ($d.Count -eq 0) { continue }
  $t0 = ($d | ForEach-Object { [double]$_.timeStamp } | Measure-Object -Minimum).Minimum
  $t1 = ($d | ForEach-Object { [double]$_.timeStamp + [double]$_.elapsed } | Measure-Object -Maximum).Maximum
  $dur = ($t1 - $t0) / 1000

  $cpuUser = ""; $cpuOrder = ""; $cpuPay = ""; $cpuDb = ""; $ramTotal = ""
  $sf = Join-Path $data ("stats_" + $f.BaseName + ".csv")
  if (Test-Path $sf) {
    $s = @(Import-Csv $sf | ForEach-Object {
      $mem = ($_.mem -split " / ")[0]
      $mb = if ($mem -match '([\d\.]+)GiB') { [double]$Matches[1] * 1024 } elseif ($mem -match '([\d\.]+)MiB') { [double]$Matches[1] } elseif ($mem -match '([\d\.]+)KiB') { [double]$Matches[1] / 1024 } else { 0 }
      [pscustomobject]@{ c = $_.container; cpu = [double]($_.cpu -replace '%',''); mb = $mb }
    })
    $byC = @($s | Group-Object c | ForEach-Object {
      [pscustomobject]@{ c = $_.Name; cpu = ($_.Group | Measure-Object cpu -Maximum).Maximum; mb = ($_.Group | Measure-Object mb -Maximum).Maximum }
    })
    $cpuUser = Get-MaxCpu $byC "*user-service*"; $cpuOrder = Get-MaxCpu $byC "*order-service*"
    $cpuPay = Get-MaxCpu $byC "*payment-service*"; $cpuDb = Get-MaxCpu $byC "*-db-*"
    $ramTotal = [math]::Round(($byC | Measure-Object mb -Sum).Sum, 1)
  }
  $el = @($d | ForEach-Object { [double]$_.elapsed } | Sort-Object)
  $n = $el.Count
  $idx = [int]([math]::Min($n - 1, [math]::Ceiling(0.95 * $n) - 1))
  $fail = @($d | Where-Object { $_.success -ne "true" }).Count
  $bytes = ($d | ForEach-Object { [double]$_.bytes } | Measure-Object -Average).Average
  $rows += [pscustomobject]@{
    endpoint = $ep; label = $d[0].label; pengguna = $users; ulangan = $rep; data_baris = $nData
    request = $n
    avg_ms = [math]::Round(($el | Measure-Object -Average).Average, 1)
    p95_ms = $el[$idx]; max_ms = $el[-1]
    throughput_per_s = [math]::Round($n / $dur, 2)
    error_persen = [math]::Round(100 * $fail / $n, 2)
    respons_kb = [math]::Round($bytes / 1024, 2)
    cpu_user_service = $cpuUser; cpu_order_service = $cpuOrder; cpu_payment_service = $cpuPay
    cpu_db_maks = $cpuDb; ram_total_puncak_mb = $ramTotal
  }
}
$rows = $rows | Sort-Object endpoint, data_baris, pengguna, ulangan
$rows | Export-Csv (Join-Path $PSScriptRoot ("ringkasan_endpoint_" + (Get-Date -Format "yyyyMMdd_HHmm") + ".csv")) -NoTypeInformation -Encoding UTF8
$rows | Format-Table endpoint, pengguna, data_baris, ulangan, request, avg_ms, p95_ms, throughput_per_s, error_persen -AutoSize
Write-Host "Tersimpan: ringkasan_endpoint.csv"

