# Merangkum hasil di folder data menjadi ringkasan_per_layanan.csv (satu baris per endpoint per percobaan).
# Jalankan:  .\rangkum-hasil.ps1
$data = Join-Path $PSScriptRoot "data"

function Get-MaxCpu($byC, $pattern) {
  $m = $byC | Where-Object { $_.c -like $pattern } | Sort-Object cpu -Descending | Select-Object -First 1
  if ($m) { return $m.cpu } else { return "" }
}

$rows = @()
foreach ($f in Get-ChildItem $data -Filter "*user_*.csv" | Where-Object { $_.Name -notlike "stats_*" }) {
  if ($f.BaseName -notmatch '^(login|alur)_(\d+)user_(\d+)$') { continue }
  $skenario = $Matches[1]; $users = [int]$Matches[2]; $rep = [int]$Matches[3]
  $d = @(Import-Csv $f.FullName)
  if ($d.Count -eq 0) { continue }

  $t0 = ($d | ForEach-Object { [double]$_.timeStamp } | Measure-Object -Minimum).Minimum
  $t1 = ($d | ForEach-Object { [double]$_.timeStamp + [double]$_.elapsed } | Measure-Object -Maximum).Maximum
  $dur = ($t1 - $t0) / 1000

  # CPU dan RAM dari docker stats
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
    $cpuUser  = Get-MaxCpu $byC "*user-service*"
    $cpuOrder = Get-MaxCpu $byC "*order-service*"
    $cpuPay   = Get-MaxCpu $byC "*payment-service*"
    $cpuDb    = Get-MaxCpu $byC "*-db-*"
    $ramTotal = [math]::Round(($byC | Measure-Object mb -Sum).Sum, 1)
  }

  foreach ($g in ($d | Group-Object label)) {
    $el = @($g.Group | ForEach-Object { [double]$_.elapsed } | Sort-Object)
    $n = $el.Count
    $idx = [int]([math]::Min($n - 1, [math]::Ceiling(0.95 * $n) - 1))
    $fail = @($g.Group | Where-Object { $_.success -ne "true" }).Count
    $rows += [pscustomobject]@{
      skenario = $skenario; pengguna = $users; ulangan = $rep; endpoint = $g.Name
      request = $n
      avg_ms = [math]::Round(($el | Measure-Object -Average).Average, 1)
      p95_ms = $el[$idx]; max_ms = $el[-1]
      throughput_per_s = [math]::Round($n / $dur, 2)
      error_persen = [math]::Round(100 * $fail / $n, 2)
      cpu_user_service = $cpuUser; cpu_order_service = $cpuOrder; cpu_payment_service = $cpuPay
      cpu_db_maks = $cpuDb; ram_total_puncak_mb = $ramTotal
    }
  }
}
$rows = $rows | Sort-Object skenario, endpoint, pengguna, ulangan
$rows | Export-Csv (Join-Path $PSScriptRoot "ringkasan_per_layanan.csv") -NoTypeInformation -Encoding UTF8
$rows | Format-Table skenario, pengguna, ulangan, endpoint, request, avg_ms, p95_ms, throughput_per_s, error_persen -AutoSize
Write-Host "Tersimpan: ringkasan_per_layanan.csv (buka di Excel untuk kolom CPU dan RAM)"
