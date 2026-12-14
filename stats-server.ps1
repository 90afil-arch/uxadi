# sysstats web server: http://127.0.0.1:8791
#   /api/stats -> JSON (PC + server stats)
#   /         -> index.html (CanvasTTY card)
# Data comes from %TEMP%\opencode (written by the desktop widget collectors).
# If files are stale (>8s) the server spawns its own child collectors.
$ErrorActionPreference = 'Continue'
$dir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$dataDir = Join-Path $env:TEMP 'opencode'
if (-not (Test-Path $dataDir)) { New-Item -ItemType Directory -Path $dataDir | Out-Null }
$localF  = Join-Path $dataDir 'sysstats-local.txt'
$remoteF = Join-Path $dataDir 'sysstats-remote.txt'
$cpuF    = Join-Path $dataDir 'sysstats-cpu.txt'
$indexF  = Join-Path $dir 'index.html'
$Port    = 8791

# ---------- child collectors (same pattern as desktop widget) ----------
$localScript = @'
$f = '__F__'
while ($true) {
  try {
    $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).LoadPercentage
    $os  = Get-CimInstance Win32_OperatingSystem
    $gt = ''; $gu = ''
    $smi = & nvidia-smi --query-gpu=temperature.gpu,utilization.gpu --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($smi) { $p = $smi.Split(','); $gt = $p[0].Trim(); $gu = $p[1].Trim() }
    [System.IO.File]::WriteAllText($f, ("{0}|{1}|{2}|{3}|{4}" -f $cpu, [math]::Round($os.FreePhysicalMemory / 1MB, 1), [math]::Round($os.TotalVisibleMemorySize / 1MB, 1), $gt, $gu))
  } catch { }
  Start-Sleep -Milliseconds 500
}
'@
$localScript = $localScript.Replace('__F__', $localF)
$localB64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($localScript))

$remoteShell = 'while true; do echo "GPU:$(nvidia-smi --query-gpu=index,temperature.gpu,power.draw,utilization.gpu --format=csv,noheader,nounits | tr "\n" ";" | tr -d " ")|LA:$(cut -d" " -f1 /proc/loadavg)|CT:$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -rn | head -1)"; sleep 1; done'
$remoteB64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($remoteShell))
$sshScript = "ssh -o BatchMode=yes -o ConnectTimeout=6 -o ServerAliveInterval=10 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new llmsrv `"echo $remoteB64 | base64 -d | bash`" 2>`$null | ForEach-Object { try { [System.IO.File]::WriteAllText('$remoteF', `$_) } catch {} }"
$sshB64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($sshScript))

function Start-Child([string]$b64) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'powershell.exe'
  $psi.Arguments = "-NoProfile -NonInteractive -EncodedCommand $b64"
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  return [System.Diagnostics.Process]::Start($psi)
}

$script:localProc = $null
$script:sshProc = $null
$script:lastLaunch = [datetime]::MinValue

function Ensure-Collectors {
  $now = Get-Date
  if ($now -lt $script:lastLaunch.AddSeconds(10)) { return }
  $localFresh = (Test-Path $localF) -and ((Get-Item $localF).LastWriteTime -gt $now.AddSeconds(-8))
  $remoteFresh = (Test-Path $remoteF) -and ((Get-Item $remoteF).LastWriteTime -gt $now.AddSeconds(-8))
  if ($localFresh -and $remoteFresh) { return }
  if (-not $localFresh -and (-not $script:localProc -or $script:localProc.HasExited)) {
    try { $script:localProc = Start-Child $localB64 } catch { }
  }
  if (-not $remoteFresh -and (-not $script:sshProc -or $script:sshProc.HasExited)) {
    try { $script:sshProc = Start-Child $sshB64 } catch { }
  }
  $script:lastLaunch = $now
}

# ---------- helpers ----------
# robust double parse: handles comma decimals (ru culture) and empty
function D($v) {
  if ($null -eq $v) { return $null }
  $s = ([string]$v).Trim()
  if (-not $s) { return $null }
  try { return [double]$s.Replace(',', '.') } catch { return $null }
}

function Num($v) { if ($null -eq $v) { return 'null' }; return ([string]$v).Replace(',', '.') }

# ---------- JSON ----------
function Get-StatsJson {
  $now = Get-Date
  $ts = [int][DateTimeOffset]::Now.ToUnixTimeSeconds()
  $pcOn = $false; $cpu = $null; $ru = $null; $rt = $null; $gt = $null; $gu = $null; $ct = $null
  if (Test-Path $localF) {
    $fi = Get-Item $localF
    if ($now -lt $fi.LastWriteTime.AddSeconds(8)) {
      $a = [System.IO.File]::ReadAllText($localF).Trim().Split('|')
      if ($a.Count -ge 3 -and $a[0] -match '^\d') {
        $pcOn = $true
        $cpu = D $a[0]
        $rt  = D $a[2]
        $fr  = D $a[1]
        if ($null -ne $rt -and $null -ne $fr) { $ru = [math]::Round($rt - $fr, 1) }
        if ($a.Count -ge 5) { $gt = D $a[3]; $gu = D $a[4] }
      }
    }
  }
  if (Test-Path $cpuF) {
    $fi = Get-Item $cpuF
    if ($now -lt $fi.LastWriteTime.AddSeconds(10)) {
      $c = [System.IO.File]::ReadAllText($cpuF).Trim().Split('|')
      if ($c.Count -ge 2 -and $c[0] -eq 'cpuTemp' -and $c[1] -and $c[1] -ne 'NA') { $ct = D $c[1] }
    }
  }
  $svOn = $false; $gpuRows = '[]'; $la = $null; $svt = $null
  if (Test-Path $remoteF) {
    $fi = Get-Item $remoteF
    if ($now -lt $fi.LastWriteTime.AddSeconds(8)) {
      $raw = [System.IO.File]::ReadAllText($remoteF).Trim()
      if ($raw -like 'GPU:*') {
        $parts = $raw.Split('|')
        $rows = New-Object System.Collections.Generic.List[string]
        foreach ($row in $parts[0].Substring(4).Split(';')) {
          if (-not $row) { continue }
          $f = $row.Split(',')
          if ($f.Count -ge 4) {
            $w = D $f[2]
            $wv = 'null'
            if ($null -ne $w) { $wv = [int]$w }
            $rows.Add('{"i":' + $f[0] + ',"t":' + $f[1] + ',"w":' + $wv + ',"u":' + $f[3] + '}')
          }
        }
        foreach ($p2 in $parts) {
          if ($p2.StartsWith('LA:')) { $la = $p2.Substring(3) }
          if ($p2.StartsWith('CT:') -and $p2.Length -gt 3) { $svt = D $p2.Substring(3); if ($null -ne $svt) { $svt = [math]::Round($svt / 1000, 0) } }
        }
        if ($rows.Count -gt 0) { $svOn = $true; $gpuRows = '[' + ($rows -join ',') + ']' }
      }
    }
  }
  $laJson = 'null'
  if ($la) { $laJson = '"' + $la + '"' }
  $s = '{' +
       '"ts":' + $ts + ',' +
       '"pc":{"online":' + ($pcOn.ToString().ToLowerInvariant()) + ',' +
       '"cpu":' + (Num $cpu) + ',' +
       '"ramUsedGB":' + (Num $ru) + ',' +
       '"ramTotalGB":' + (Num $rt) + ',' +
       '"gpuTemp":' + (Num $gt) + ',' +
       '"gpuUtil":' + (Num $gu) + ',' +
       '"cpuTemp":' + (Num $ct) + '},' +
       '"srv":{"online":' + ($svOn.ToString().ToLowerInvariant()) + ',' +
       '"gpus":' + $gpuRows + ',' +
       '"loadavg":' + $laJson + ',' +
       '"cpuTemp":' + (Num $svt) + '}' +
       '}'
  return $s
}

# ---------- HTTP ----------
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
try { $listener.Start() } catch { Write-Host "port $Port busy: $($_.Exception.Message)"; exit 1 }
Write-Host "sysstats: http://127.0.0.1:$Port  (Ctrl+C to stop)"

function Send($resp, [string]$type, [string]$body, [string]$origin) {
  if ($origin) {
    $resp.AddHeader('Access-Control-Allow-Origin', $origin)
    $resp.AddHeader('Access-Control-Allow-Methods', 'GET, OPTIONS')
    $resp.AddHeader('Access-Control-Allow-Headers', 'Content-Type')
  }
  $resp.ContentType = $type
  $bytes = [Text.Encoding]::UTF8.GetBytes($body)
  $resp.ContentLength64 = $bytes.Length
  $resp.OutputStream.Write($bytes, 0, $bytes.Length)
  $resp.Close()
}

try {
  while ($listener.IsListening) {
    $ctx = $listener.GetContext()
    try {
      $rq = $ctx.Request
      try { [System.IO.File]::AppendAllText((Join-Path $dataDir 'sysstats-server-access.log'), ((Get-Date).ToString('HH:mm:ss.fff') + ' ' + $rq.HttpMethod + ' ' + $rq.Url.AbsolutePath + ' origin=' + ([string]$rq.Headers['Origin']) + ' ua=' + ([string]$rq.Headers['User-Agent']) + "`n")) } catch {}
      $origin = $ctx.Request.Headers['Origin']
      $path = $ctx.Request.Url.AbsolutePath
      if ($ctx.Request.HttpMethod -eq 'OPTIONS') { Send $ctx.Response 'text/plain' '' $origin; continue }
      if ($path -eq '/api/stats') {
        Ensure-Collectors
        Send $ctx.Response 'application/json; charset=utf-8' (Get-StatsJson) $origin
      }
      elseif ($path -eq '/' -or $path -eq '/index.html') {
        if (Test-Path $indexF) { $body = [System.IO.File]::ReadAllText($indexF) } else { $body = 'index.html not found next to server' }
        Send $ctx.Response 'text/html; charset=utf-8' $body $origin
      }
      else { Send $ctx.Response 'text/plain; charset=utf-8' 'not found' $origin }
    }
    catch {
      try { $ctx.Response.StatusCode = 500; $ctx.Response.Close() } catch { }
      try { [System.IO.File]::AppendAllText((Join-Path $dataDir 'sysstats-server-error.log'), ("`n" + $_.Exception.ToString())) } catch { }
    }
  }
}
finally {
  foreach ($p in @($script:localProc, $script:sshProc)) {
    if ($p -and -not $p.HasExited) { try { $p.Kill() } catch { } }
  }
  $listener.Stop()
  Write-Host 'sysstats: stopped'
}
