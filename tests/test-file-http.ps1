# test-file-http.ps1 - the real server (app\server.ps1) on a free port with FAKE folders: who may call the
# routes of "Save to a file" and "Open a file", and an upload that goes to the disk and not into memory.
# Never touches your real ~/.claude, Claude Desktop data, Downloads or a Synedria that is running.
# ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-file-http.ps1

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-file-http'))

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script:fail = 0
$script:pass = 0
function Check([bool]$cond, [string]$what) {
  if ($cond) { $script:pass++; Write-Host "  PASS  $what" -ForegroundColor Green }
  else { $script:fail++; Write-Host "  FAIL  $what" -ForegroundColor Red }
}
if (Test-Path -LiteralPath $Work) {
  if ((Split-Path -Leaf $Work) -notmatch 'synedria-test') { throw "Refusing to clean $Work" }
  Remove-Item -LiteralPath $Work -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$Work = (Get-Item -LiteralPath $Work).FullName
$env:SYNEDRIA_HOME = Join-Path $Work 'home'
$env:SYNEDRIA_PROJECTS_ROOT = Join-Path $Work 'projects'
$env:SYNEDRIA_DESKTOP_DIR = Join-Path $Work 'desktop'
$env:SYNEDRIA_DOWNLOADS_DIR = Join-Path $Work 'Downloads'
$env:SYNEDRIA_SKIP_RUNNING_CHECK = '1'
$code = Join-Path $Work 'code\demo'
$tmp = Join-Path $env:SYNEDRIA_HOME 'tmp'
$left = Join-Path $tmp ('upload-' + ('c' * 32))
$folder = $code -replace '[^A-Za-z0-9]', '-'
New-Item -ItemType Directory -Force -Path $code, $left, (Join-Path $env:SYNEDRIA_PROJECTS_ROOT $folder) | Out-Null
[System.IO.File]::WriteAllText((Join-Path $left 'upload.zip'), 'left by a Synedria that was stopped')
$sid = 'cccccccc-0000-4000-8000-000000000001'
[System.IO.File]::WriteAllText((Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder\$sid.jsonl"),
  '{"type":"user","sessionId":"' + $sid + '","cwd":"' + $code.Replace('\', '\\') + '","timestamp":"2026-12-01T10:00:00.000Z","message":{"role":"user","content":"hello file"}}' + "`n")
function Get-TmpCount { return @(Get-ChildItem -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue).Count }

# A free port.
$l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$l.Start()
$port = $l.LocalEndpoint.Port
$l.Stop()
$base = "http://localhost:$port"
$server = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $repo 'app\server.ps1') + '" -Port ' + $port + ' -NoBrowser')

# One request. $source: a file to send as a stream, or $text. Returns status and the answer (JSON) or text.
function Send-Request([string]$method, [string]$route, $headers, [string]$text, [string]$source, [string]$type) {
  $q = [System.Net.HttpWebRequest]::Create($base + $route)
  $q.Method = $method
  $q.Proxy = $null
  $q.Timeout = 300000
  $q.ReadWriteTimeout = 300000
  foreach ($k in $headers.Keys) { $q.Headers.Add($k, $headers[$k]) }
  $out = @{ status = 0; body = $null }
  $res = $null
  try {
    if ($method -ne 'GET') {
      $q.ContentType = $type
      if ($source) {
        $q.AllowWriteStreamBuffering = $false
        $fs = [System.IO.File]::OpenRead($source)
        try {
          $q.ContentLength = $fs.Length
          $st = $q.GetRequestStream()
          try { $fs.CopyTo($st, 1048576) } finally { $st.Close() }
        } finally { $fs.Close() }
      } else {
        $b = [System.Text.Encoding]::UTF8.GetBytes($text)
        $q.ContentLength = $b.Length
        $st = $q.GetRequestStream()
        try { $st.Write($b, 0, $b.Length) } finally { $st.Close() }
      }
    }
    $res = $q.GetResponse()
  } catch {
    $we = $_.Exception.GetBaseException()
    if ($we -is [System.Net.WebException]) { $res = $we.Response }
    if (-not $res) { $out.body = [pscustomobject]@{ error = $we.Message }; return $out }
  }
  $out.status = [int]$res.StatusCode
  $sr = New-Object System.IO.StreamReader($res.GetResponseStream(), [System.Text.Encoding]::UTF8)
  try { $answer = $sr.ReadToEnd() } finally { $sr.Close(); $res.Close() }
  try { $out.body = ConvertFrom-Json -InputObject $answer } catch { $out.body = $answer }
  return $out
}
$ours = @{ 'X-Synedria' = '1'; 'Origin' = $base; 'Sec-Fetch-Site' = 'same-origin' }
$bin = 'application/octet-stream'
$json = 'application/json'

try {
  $up = $false
  for ($i = 0; $i -lt 120 -and -not $up; $i++) {
    Start-Sleep -Milliseconds 500
    $up = ((Send-Request 'GET' '/api/ping' @{} '' '' '').status -eq 200)
  }
  Check $up 'the server started'
  if (-not $up) { throw 'the server did not start' }
  Check (-not (Test-Path -LiteralPath $left)) 'start: the temporary file of a stopped Synedria is removed'

  $second = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'app\server.ps1') -Port $port -NoBrowser | Out-String)
  Check ($LASTEXITCODE -eq 0 -and $second -match 'already running') 'a second start: Synedria is already running'

  # ---------- who may call ----------
  $bad = [ordered]@{
    'no X-Synedria header'       = @{ 'Origin' = $base }
    'no Origin'                  = @{ 'X-Synedria' = '1' }
    'the Origin of a web page'   = @{ 'X-Synedria' = '1'; 'Origin' = 'https://example.invalid' }
    'the Origin of another port' = @{ 'X-Synedria' = '1'; 'Origin' = 'http://localhost:1' }
    'Sec-Fetch-Site: cross-site' = @{ 'X-Synedria' = '1'; 'Origin' = $base; 'Sec-Fetch-Site' = 'cross-site' }
  }
  foreach ($route in '/api/file/open', '/api/file/save', '/api/file/plan', '/api/file/import', '/api/file/close', '/api/file/readable', '/api/file/check') {
    $codes = @($bad.Keys | ForEach-Object { (Send-Request 'POST' $route $bad[$_] '{}' '' $json).status })
    Check (@($codes | Where-Object { $_ -ne 403 }).Count -eq 0) "$route refuses: $($bad.Keys -join ', ') ($($codes -join ','))"
    $g = Send-Request 'GET' $route $ours '' '' ''
    Check ($g.status -eq 404) "$route has no GET ($($g.status))"
  }
  Check ((Get-TmpCount) -eq 0) 'a refused request writes no temporary file'
  $r = Send-Request 'POST' '/api/file/open' $ours 'x' '' $json
  Check ($r.status -eq 200 -and -not $r.body.ok -and (Get-TmpCount) -eq 0) 'open: only application/octet-stream'

  # ---------- save, open, import ----------
  $r = Send-Request 'POST' '/api/file/save' $ours ('{"sessions":[{"project":"' + $folder + '","id":"' + $sid + '"}]}') '' $json
  Check ($r.body.ok -and (Test-Path -LiteralPath $r.body.path) -and $r.body.file -like 'Synedria - hello file - *.zip') "save: one file in Downloads ($($r.body.file))"
  $saved = [string]$r.body.path
  $c = Send-Request 'POST' '/api/file/check' $ours ('{"sessions":[{"project":"' + $folder + '","id":"' + $sid + '"}]}') '' $json
  Check ($c.status -eq 200 -and $c.body.ok -and $c.body.complete -and @($c.body.found).Count -eq 0) "check for keys: nothing found ($($c.status))"
  $h = Send-Request 'POST' '/api/file/readable' $ours ('{"project":"' + $folder + '","id":"' + $sid + '","language":"el"}') '' $json
  Check ($h.body.ok -and (Test-Path -LiteralPath $h.body.path) -and $h.body.file -like 'Synedria - hello file - *.html') "readable copy: one page in Downloads ($($h.body.file))"
  [System.IO.File]::Move((Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder\$sid.jsonl"), (Join-Path $Work 'moved.jsonl'))
  $r = Send-Request 'POST' '/api/file/open' $ours '' $saved $bin
  Check ($r.body.ok -and @($r.body.conversations).Count -eq 1 -and $r.body.conversations[0].state -eq 'new' -and $r.body.id -match '^[0-9a-f]{32}$') 'open: the plan comes back'
  $x = Send-Request 'POST' '/api/file/import' $ours ('{"id":"' + $r.body.id + '","items":[{"n":1,"targetCwd":"","force":false}]}') '' $json
  Check ($x.body.ok -and $x.body.applied -and (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder\$sid.jsonl")) -and (Get-TmpCount) -eq 0) 'import: the conversation is here, no temporary file left'
  $u = Send-Request 'POST' '/api/transfer/undo' $ours ('{"manifest":"' + $x.body.manifest + '"}') '' $json
  Check ($u.body.ok -and -not (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder\$sid.jsonl"))) 'undo: the conversation is gone again'

  # ---------- a large file goes to the disk, not into memory ----------
  $big = Join-Path $Work 'big.zip'
  $fs = New-Object System.IO.FileStream($big, [System.IO.FileMode]::Create)
  try { $fs.SetLength(400MB) } finally { $fs.Close() }
  $server.Refresh()
  $before = $server.PeakWorkingSet64
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $r = Send-Request 'POST' '/api/file/open' $ours '' $big $bin
  $server.Refresh()
  $more = [math]::Round(($server.PeakWorkingSet64 - $before) / 1MB)
  Check ($r.status -eq 200 -and $r.body.message.key -eq 'file.err.bad' -and (Get-TmpCount) -eq 0) "400 MB that are not a zip: refused after $([math]::Round($sw.Elapsed.TotalSeconds, 1)) s, no temporary file left ($($r.body.message.key) $($r.body.error))"
  Check ($more -lt 150) "400 MB: the memory of the server grew by $more MB"

  # ---------- an upload that breaks ----------
  $q = [System.Net.HttpWebRequest]::Create($base + '/api/file/open')
  $q.Method = 'POST'; $q.Proxy = $null; $q.ContentType = $bin; $q.AllowWriteStreamBuffering = $false; $q.ContentLength = 50MB
  foreach ($k in $ours.Keys) { $q.Headers.Add($k, $ours[$k]) }
  $st = $q.GetRequestStream()
  $part = New-Object byte[] 1048576
  $st.Write($part, 0, $part.Length)
  # While the server is busy with it, a second start of Synedria.
  $second = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'app\server.ps1') -Port $port -NoBrowser | Out-String)
  Check ($LASTEXITCODE -eq 1 -and $second -match 'busy with a long job' -and $second -notmatch 'Another program') "a second start while a long job runs: says that Synedria is busy, not that another program has the port ($($second.Trim() -replace '\s+', ' '))"
  $q.Abort()
  $ok = $false
  for ($i = 0; $i -lt 60 -and -not $ok; $i++) {
    Start-Sleep -Milliseconds 500
    $ok = ((Send-Request 'GET' '/api/ping' @{} '' '' '').status -eq 200) -and ((Get-TmpCount) -eq 0)
  }
  Check $ok 'an upload that breaks: the server goes on, no temporary file left'

  # ---------- stop ----------
  $r = Send-Request 'POST' '/api/file/open' $ours '' $saved $bin
  Check ($r.body.ok -and (Get-TmpCount) -gt 0) 'a file is open'
  $null = Send-Request 'POST' '/api/shutdown' @{ 'X-Synedria' = '1' } '{}' '' $json
  Check ($server.WaitForExit(20000) -and (Get-TmpCount) -eq 0) 'stop: the open file is removed'
} finally {
  if (-not $server.HasExited) { $server.Kill() }
  $env:SYNEDRIA_SKIP_RUNNING_CHECK = ''
  $env:SYNEDRIA_DOWNLOADS_DIR = ''
}
Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
