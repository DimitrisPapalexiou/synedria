# server.ps1 - Synedria local web app.
# Serves app/web and a JSON API on http://localhost:4747/ (localhost only).
# ASCII only. Target: Windows PowerShell 5.1.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File app\server.ps1 [-Port 4747] [-NoBrowser]

param(
  [int]$Port = 0,
  [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
# Read the output of powercfg, git etc. as UTF-8 (Greek plan names, paths).
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$AppDir = $PSScriptRoot
$RepoDir = Split-Path -Parent $AppDir
$WebDir = Join-Path $AppDir 'web'
$LocalesDir = Join-Path $RepoDir 'locales'

foreach ($f in Get-ChildItem -LiteralPath (Join-Path $AppDir 'lib') -Filter '*.ps1' | Sort-Object Name) {
  . $f.FullName
}

$cfg = Get-SynConfig
if (-not $Port) { $Port = [int]$cfg.port }

# The commit of the code that runs now (read once from .git, without git): shown next to the version,
# so that the person sees that "git pull" and a restart took effect.
$script:SynCommit = ''
try {
  $gitDir = Join-Path $RepoDir '.git'
  $head = ([System.IO.File]::ReadAllText((Join-Path $gitDir 'HEAD'))).Trim()
  if ($head -match '^ref:\s*(\S+)$') {
    $ref = $Matches[1]
    $refPath = Join-Path $gitDir ($ref.Replace('/', '\'))
    $head = ''
    if (Test-Path -LiteralPath $refPath) { $head = ([System.IO.File]::ReadAllText($refPath)).Trim() }
    elseif (Test-Path -LiteralPath (Join-Path $gitDir 'packed-refs')) {
      foreach ($pl in [System.IO.File]::ReadAllLines((Join-Path $gitDir 'packed-refs'))) { if ($pl.EndsWith(' ' + $ref)) { $head = $pl.Substring(0, 40) } }
    }
  }
  if ($head -match '^[0-9a-f]{40}$') { $script:SynCommit = $head.Substring(0, 7) }
} catch { $script:SynCommit = '' }

# The hook reads its texts from the copy of the locales in the Synedria home folder.
# Refresh that copy at every start, so new or changed texts reach the hook without a reinstall.
if (Test-Path -LiteralPath (Join-Path (Get-SynHome) 'locales')) {
  try { Copy-SynHookFiles -RepoDir $RepoDir -LocalesOnly } catch { Write-SynLog 'server.log' ('locale copy failed: ' + $_.Exception.Message) }
}
$BaseUrl = "http://localhost:$Port/"

# ---------- start or reuse ----------

# Who has the port: 'synedria' (it answers), 'busy' (it runs, but one long job holds it: it does one thing at a
# time) or 'other' (another program). $code: the error of the listener. 183 = the same address is registered
# with the same Windows service (HTTP.sys), and only a Synedria registers this address.
function Get-SynPortState([int]$code) {
  try {
    $r = Invoke-WebRequest -Uri ($BaseUrl + 'api/ping') -UseBasicParsing -TimeoutSec 4
    if ($r.Content -match 'synedria') { return 'synedria' }
  } catch {
    $we = $_.Exception
    if ($code -eq 183 -and $we -is [System.Net.WebException] -and $we.Status -eq [System.Net.WebExceptionStatus]::Timeout) { return 'busy' }
  }
  return 'other'
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($BaseUrl)
try {
  $listener.Start()
} catch {
  $why = $_.Exception
  $code = 0
  if ($why.InnerException -is [System.Net.HttpListenerException]) { $code = $why.InnerException.ErrorCode }
  $state = Get-SynPortState $code
  if ($state -eq 'busy') {
    Write-Host "Synedria is already running and it is busy with a long job (a save, an import or a transfer)." -ForegroundColor Yellow
    Write-Host "Wait until it finishes. Then open $BaseUrl. Do not close the other Synedria window."
    # 1: Synedria.cmd keeps the window open, so that the person can read this.
    exit 1
  }
  if ($state -eq 'synedria') {
    Write-Host "Synedria is already running: $BaseUrl" -ForegroundColor Green
    if (-not $NoBrowser) { Start-Process $BaseUrl }
    exit 0
  }
  Write-Host "Cannot listen on $BaseUrl : $($why.Message)" -ForegroundColor Red
  Write-Host "Another program uses port $Port. Set another port in %LOCALAPPDATA%\Synedria\config.json (key: port)."
  exit 1
}

# ---------- helpers ----------

$script:StopRequested = $false

$MimeTypes = @{
  '.html' = 'text/html; charset=utf-8'
  '.js'   = 'text/javascript; charset=utf-8'
  '.css'  = 'text/css; charset=utf-8'
  '.json' = 'application/json; charset=utf-8'
  '.svg'  = 'image/svg+xml'
  '.png'  = 'image/png'
  '.ico'  = 'image/x-icon'
}

function Send-Bytes($ctx, [int]$status, [string]$type, [byte[]]$bytes) {
  $res = $ctx.Response
  $res.StatusCode = $status
  $res.ContentType = $type
  $res.Headers['Cache-Control'] = 'no-store'
  $res.Headers['X-Content-Type-Options'] = 'nosniff'
  $res.Headers['X-Frame-Options'] = 'DENY'
  $res.ContentLength64 = $bytes.Length
  $res.OutputStream.Write($bytes, 0, $bytes.Length)
}

function Send-Json($ctx, [int]$status, $obj) {
  $text = ConvertTo-SynJson $obj -Compress -AsciiOnly
  Send-Bytes $ctx $status 'application/json; charset=utf-8' ([System.Text.Encoding]::UTF8.GetBytes($text))
}

function Send-File($ctx, [string]$path) {
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
    Send-Json $ctx 404 @{ ok = $false; error = 'not found' }
    return
  }
  $ext = [System.IO.Path]::GetExtension($path).ToLower()
  $type = $MimeTypes[$ext]
  if (-not $type) { $type = 'application/octet-stream' }
  Send-Bytes $ctx 200 $type ([System.IO.File]::ReadAllBytes($path))
}

function Read-Body($ctx) {
  $req = $ctx.Request
  if (-not $req.HasEntityBody) { return [pscustomobject]@{} }
  $sr = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
  try { $t = $sr.ReadToEnd() } finally { $sr.Close() }
  if (-not $t.Trim()) { return [pscustomobject]@{} }
  return (ConvertFrom-Json -InputObject $t)
}

# Only this computer, only our own page.
function Test-RequestAllowed($ctx) {
  $req = $ctx.Request
  if (-not $req.IsLocal) { return 'not local' }
  $hostHeader = [string]$req.Headers['Host']
  $okHosts = @("localhost:$Port", "127.0.0.1:$Port", "[::1]:$Port")
  if ($okHosts -notcontains $hostHeader.ToLower()) { return 'bad host' }
  $origin = [string]$req.Headers['Origin']
  if ($origin) {
    $okOrigins = @("http://localhost:$Port", "http://127.0.0.1:$Port", "http://[::1]:$Port")
    if ($okOrigins -notcontains $origin.ToLower()) { return 'bad origin' }
  }
  # Files with whole conversations: stricter. A browser always sends Origin with a POST of our page.
  if ($req.Url.AbsolutePath.StartsWith('/api/file/', [System.StringComparison]::OrdinalIgnoreCase)) {
    if (-not $origin) { return 'missing origin' }
    $site = [string]$req.Headers['Sec-Fetch-Site']
    if ($site -and $site -ne 'same-origin') { return 'other site' }
  }
  if ($req.HttpMethod -ne 'GET' -and $req.HttpMethod -ne 'HEAD') {
    # A custom header cannot be sent cross-site without a CORS preflight, which we never accept.
    if ([string]$req.Headers['X-Synedria'] -ne '1') { return 'missing header' }
  }
  return ''
}

# ---------- routes ----------

$Routes = @{}

$Routes['GET /api/ping'] = { param($ctx, $body, $q) @{ ok = $true; app = 'synedria'; version = $script:SynVersion; commit = $script:SynCommit } }
$Routes['GET /api/languages'] = { param($ctx, $body, $q) Get-SynLanguages $LocalesDir }

$Routes['POST /api/shutdown'] = {
  param($ctx, $body, $q)
  $script:StopRequested = $true
  @{ ok = $true }
}

$Routes['GET /api/config'] = {
  param($ctx, $body, $q)
  # configBroken: config.json cannot be read. The page saves nothing and says where the file and its copy are.
  $broken = Test-SynConfigBroken
  $bk = ''
  if ($broken) { $bk = Backup-SynBrokenConfig }
  @{ ok = $true; config = (Get-SynConfig); home = (Get-SynHome); configBroken = $broken; configPath = (Get-SynConfigPath); configBackup = $bk }
}

$Routes['POST /api/config'] = {
  param($ctx, $body, $q)
  # Set-SynConfigFromBody is in app\lib\common.ps1 (the tests call it without a server).
  $r = Set-SynConfigFromBody $body
  if ($r.broken) { return @{ ok = $false; config = $r.config; rejected = @($r.rejected); message = (Get-SynConfigBrokenMessage) } }
  @{ ok = $true; config = $r.config; rejected = @($r.rejected) }
}

$Routes['GET /api/status'] = { param($ctx, $body, $q) Get-SynStatus }

# Asks GitHub only when the person clicks (app\lib\newversion.ps1).
$Routes['POST /api/version/check'] = { param($ctx, $body, $q) Get-SynNewVersion $RepoDir }

# Automatic deletion of old conversations (app\lib\retention.ps1).
$Routes['GET /api/retention'] = { param($ctx, $body, $q) Get-SynRetention }
$Routes['POST /api/retention'] = {
  param($ctx, $body, $q)
  switch ([string](Get-SynProp $body 'action' '')) {
    'raise' { Set-SynKeepLonger }
    'undo' { Undo-SynKeepLonger }
    default { @{ ok = $false; error = 'unknown action' } }
  }
}

$Routes['POST /api/sleep'] = { param($ctx, $body, $q) Invoke-SynSleep ([string](Get-SynProp $body 'mode' '')) }

$Routes['POST /api/remote-control'] = { param($ctx, $body, $q) Set-SynRemoteControl ([bool](Get-SynProp $body 'enabled' $false)) }

$Routes['GET /api/sessions'] = { param($ctx, $body, $q) Get-SynSessions -Refresh:($q['refresh'] -eq '1') }

$Routes['GET /api/presence'] = { param($ctx, $body, $q) Get-SynPresence }

$Routes['POST /api/presence/install'] = {
  param($ctx, $body, $q)
  # The hook writes its messages in config.language. Take the language of the page if the config has none yet.
  $lang = [string](Get-SynProp $body 'language' '')
  if (Test-SynLanguageCode $lang) {
    $c = Get-SynConfig
    if (-not $c.language) { $c.language = $lang; Save-SynConfig $c }
  }
  Install-SynPresenceHooks -RepoDir $RepoDir
}

$Routes['POST /api/presence/uninstall'] = { param($ctx, $body, $q) Uninstall-SynPresenceHooks }

$Routes['POST /api/move'] = {
  param($ctx, $body, $q)
  Invoke-SynMove -From ([string](Get-SynProp $body 'from' '')) -To ([string](Get-SynProp $body 'to' '')) -Apply:([bool](Get-SynProp $body 'apply' $false))
}

$Routes['GET /api/move/history'] = { param($ctx, $body, $q) Get-SynMoveHistory }

$Routes['POST /api/move/undo'] = { param($ctx, $body, $q) Undo-SynMove ([string](Get-SynProp $body 'manifest' '')) }

# Transfer of one conversation to another computer (one zip file in the transfer folder).
$Routes['GET /api/transfer'] = { param($ctx, $body, $q) Get-SynTransferList }

# Light check: is Claude open? The transfer card asks every few seconds while it shows "Claude is open".
$Routes['GET /api/claude-running'] = { param($ctx, $body, $q) @{ ok = $true; claudeRunning = [bool](Test-SynMoveBlocked) } }

$Routes['POST /api/transfer/export'] = {
  param($ctx, $body, $q)
  Export-SynSession -Project ([string](Get-SynProp $body 'project' '')) -Id ([string](Get-SynProp $body 'id' ''))
}

$Routes['POST /api/transfer/import'] = {
  param($ctx, $body, $q)
  Invoke-SynTransferImport -Package ([string](Get-SynProp $body 'package' '')) -TargetCwd ([string](Get-SynProp $body 'targetCwd' '')) `
    -Apply:((Get-SynProp $body 'apply' $false) -eq $true) -Force:((Get-SynProp $body 'force' $false) -eq $true)
}

$Routes['POST /api/transfer/undo'] = {
  param($ctx, $body, $q)
  $mf = [string](Get-SynProp $body 'manifest' '')
  # check: what the person must know before the Undo. Nothing changes.
  if ((Get-SynProp $body 'check' $false) -eq $true) { return (Get-SynUndoInfo $mf) }
  Undo-SynTransferImport $mf
}

# Save conversations to one file, open such a file (app\lib\sessionfile.ps1). No shared folder.
$Routes['POST /api/file/save'] = { param($ctx, $body, $q) Save-SynSessionsFile (Get-SynProp $body 'sessions' @()) }
$Routes['POST /api/file/plan'] = { param($ctx, $body, $q) Get-SynFilePlan ([string](Get-SynProp $body 'id' '')) (Get-SynProp $body 'items' @()) }
$Routes['POST /api/file/import'] = { param($ctx, $body, $q) Invoke-SynFileImport ([string](Get-SynProp $body 'id' '')) (Get-SynProp $body 'items' @()) }
$Routes['POST /api/file/close'] = {
  param($ctx, $body, $q)
  if (Test-SynFileOpen ([string](Get-SynProp $body 'id' ''))) { Close-SynFile }
  @{ ok = $true }
}
# A readable copy of one conversation (app\lib\readable.ps1), and the search for keys and passwords
# before a conversation goes into a file (app\lib\secrets.ps1). Both only read the conversations.
$Routes['POST /api/file/readable'] = { param($ctx, $body, $q) Save-SynReadableFile ([string](Get-SynProp $body 'project' '')) ([string](Get-SynProp $body 'id' '')) ([string](Get-SynProp $body 'language' '')) $LocalesDir }
$Routes['POST /api/file/check'] = { param($ctx, $body, $q) Find-SynSecrets (Get-SynProp $body 'sessions' @()) }
# The body of this one is the file itself. It is read as a stream (see $StreamRoutes).
$Routes['POST /api/file/open'] = {
  param($ctx, $body, $q)
  $req = $ctx.Request
  if ([string]$req.ContentType -notmatch '^application/octet-stream') { return @{ ok = $false; error = 'wrong content type' } }
  Receive-SynFile $req.InputStream $req.ContentLength64
}
$StreamRoutes = @('POST /api/file/open')

# Move to the server (app\lib\servermove.ps1). Long steps run in app\tools\server-job.ps1.
$Routes['GET /api/server'] = {
  param($ctx, $body, $q)
  [ordered]@{ ok = $true; settings = (Get-SynServerSettings); sources = @(Get-SynServerSources); sourceRoot = [string](Get-SynConfig).codeRoot; sshFound = [bool]((Get-SynSshExe 'ssh') -and (Get-SynSshExe 'scp')) }
}
$Routes['POST /api/server/settings'] = { param($ctx, $body, $q) Set-SynServerSettings $body }
$Routes['POST /api/server/test'] = {
  param($ctx, $body, $q)
  $h = [string](Get-SynProp $body 'host' '')
  $set = Get-SynServerSettings
  if (-not $h) { $h = [string]$set.host }
  $x = Test-SynServer $h ([string]$set.codeRoot) -Claude
  # The second source (a cloud drive folder): is it there, and may the SSH session read it?
  if ($x.ok -and $set.source2 -and $set.target2) {
    $y = Test-SynServer $h ([string]$set.target2)
    $x['second'] = [ordered]@{ ok = [bool]$y.ok; root = [string]$y.root; rootExists = [bool]$y.rootExists; rootDenied = [bool]$y.rootDenied; dirs = $(if ($y.ok) { @($y.dirs).Count } else { 0 }); source = [string]$set.source2 }
  }
  $x
}
$Routes['GET /api/server/job'] = { param($ctx, $body, $q) Get-SynServerJobView ([string]$q['id']) }
$Routes['POST /api/server/scan'] = { param($ctx, $body, $q) Start-SynServerJob 'scan' $body }
$Routes['POST /api/server/prepare'] = { param($ctx, $body, $q) Start-SynServerJob 'prepare' $body }
$Routes['POST /api/server/apply'] = { param($ctx, $body, $q) Start-SynServerJob 'apply' $body }
$Routes['POST /api/server/cancel'] = { param($ctx, $body, $q) Start-SynServerJob 'cancel' $body }
$Routes['POST /api/server/verify'] = { param($ctx, $body, $q) Start-SynServerJob 'verify' $body }
$Routes['POST /api/server/files'] = { param($ctx, $body, $q) Start-SynServerJob 'files' $body }

$Routes['POST /api/shortcut'] = { param($ctx, $body, $q) New-SynShortcut -RepoDir $RepoDir }

$Routes['POST /api/open-folder'] = { param($ctx, $body, $q) Open-SynFolder ([string](Get-SynProp $body 'which' '')) }

# Folders directly under the code folder (Move tab: choose the new path). Read only.
$Routes['GET /api/folders'] = {
  param($ctx, $body, $q)
  $code = Get-SynCodeFolders
  @{ ok = $true; root = $code.root; folders = @($code.folders) }
}

# First-run setup wizard: detected folders, suggested name, current state (read only).
$Routes['GET /api/wizard'] = { param($ctx, $body, $q) Get-SynWizardInfo }

# Wizard: create (if missing) and write-test the shared presence folder, then save it in the config.
$Routes['POST /api/wizard/folder'] = {
  param($ctx, $body, $q)
  Test-SynPresenceFolder ([string](Get-SynProp $body 'path' '')) ([bool](Get-SynProp $body 'save' $true))
}

function Open-SynFolder([string]$which) {
  if ($which -eq 'saved') {
    # The file that "Save to a file" made last, selected in its folder.
    $f = $script:SynSavedFile
    if (-not $f -or -not (Test-Path -LiteralPath $f -PathType Leaf)) { return @{ ok = $false; error = 'file not found'; path = $f } }
    Start-Process explorer.exe -ArgumentList ('/select,"' + $f + '"')
    return @{ ok = $true; path = $f }
  }
  $map = @{
    home     = (Get-SynHome)
    backups  = (Get-SynSubDir 'backups')
    logs     = (Get-SynSubDir 'logs')
    presence = ([string](Get-SynConfig).presenceDir)
    transfer = (Get-SynTransferDir)
    projects = (Get-ClaudeProjectsRoot)
  }
  $p = $map[$which]
  if (-not $p) { return @{ ok = $false; error = 'unknown folder' } }
  if (-not (Test-Path -LiteralPath $p)) { return @{ ok = $false; error = 'folder not found'; path = $p } }
  Start-Process explorer.exe -ArgumentList ('"' + $p + '"')
  return @{ ok = $true; path = $p }
}

function Get-QueryMap($req) {
  $m = @{}
  $qs = $req.QueryString
  foreach ($k in $qs.AllKeys) { if ($k) { $m[$k] = $qs[$k] } }
  return $m
}

function Invoke-SynRequest($ctx) {
  $req = $ctx.Request
  $path = $req.Url.AbsolutePath
  $deny = Test-RequestAllowed $ctx
  if ($deny) { Send-Json $ctx 403 @{ ok = $false; error = $deny }; return 403 }

  if ($path.StartsWith('/api/')) {
    $key = $req.HttpMethod + ' ' + $path
    $handler = $Routes[$key]
    if (-not $handler) { Send-Json $ctx 404 @{ ok = $false; error = 'no such endpoint' }; return 404 }
    $body = [pscustomobject]@{}
    if ($req.HttpMethod -eq 'POST' -and $StreamRoutes -notcontains $key) { $body = Read-Body $ctx }
    $result = & $handler $ctx $body (Get-QueryMap $req)
    Send-Json $ctx 200 $result
    return 200
  }

  if ($req.HttpMethod -ne 'GET' -and $req.HttpMethod -ne 'HEAD') { Send-Json $ctx 405 @{ ok = $false; error = 'method' }; return 405 }

  if ($path -eq '/' -or $path -eq '/index.html') { Send-File $ctx (Join-Path $WebDir 'index.html'); return 200 }
  if ($path -cmatch '^/locales/([a-z]{2,3}(-([A-Z]{2}|[A-Z][a-z]{3}))?)\.json$') { Send-File $ctx (Join-Path $LocalesDir ($Matches[1] + '.json')); return 200 }
  if ($path -match '^/([A-Za-z0-9_-]+\.(js|css|svg|png|ico))$') { Send-File $ctx (Join-Path $WebDir $Matches[1]); return 200 }
  # Flags of the language list (app/web/flags, two-letter country codes).
  if ($path -cmatch '^/flags/([a-z]{2})\.svg$') { Send-File $ctx (Join-Path (Join-Path $WebDir 'flags') ($Matches[1] + '.svg')); return 200 }
  Send-Json $ctx 404 @{ ok = $false; error = 'not found' }
  return 404
}

# ---------- main loop ----------

# Files of a save or an open file that a stopped Synedria left behind.
Clear-SynTempFiles

Write-Host ''
Write-Host "  Synedria $script:SynVersion $script:SynCommit" -ForegroundColor Cyan
Write-Host "  $BaseUrl"
Write-Host '  Keep this window open while you use Synedria. Close it (or press Ctrl+C) to stop.'
Write-Host ''
if (-not $NoBrowser) { Start-Process $BaseUrl }

try {
  while ($listener.IsListening -and -not $script:StopRequested) {
    $ar = $listener.BeginGetContext($null, $null)
    while (-not $ar.AsyncWaitHandle.WaitOne(250)) { }
    $ctx = $listener.EndGetContext($ar)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $code = 500
    try {
      $code = Invoke-SynRequest $ctx
    } catch {
      $msg = $_.Exception.Message
      Write-Host ("  ERROR " + $ctx.Request.Url.AbsolutePath + ': ' + $msg) -ForegroundColor Red
      Write-SynLog 'server.log' ('ERROR ' + $ctx.Request.HttpMethod + ' ' + $ctx.Request.Url.AbsolutePath + ': ' + $msg + ' @ ' + $_.InvocationInfo.PositionMessage)
      try { Send-Json $ctx 500 @{ ok = $false; error = $msg } } catch { }
    } finally {
      try { $ctx.Response.Close() } catch { }
    }
    $line = '  {0} {1} {2} {3}ms' -f (Get-Date).ToString('HH:mm:ss'), $ctx.Request.HttpMethod, $ctx.Request.Url.PathAndQuery, $sw.ElapsedMilliseconds
    if ($code -ge 400) { Write-Host ($line + " [$code]") -ForegroundColor Yellow }
    # The transfer card asks "is Claude open?" every 4 seconds while its box is on the screen. These lines
    # are not printed: they pushed the real lines (and the ERROR lines) out of the window.
    elseif (@('/api/claude-running', '/api/server/job') -notcontains $ctx.Request.Url.AbsolutePath) { Write-Host $line -ForegroundColor DarkGray }
  }
} finally {
  $listener.Stop()
  $listener.Close()
  Clear-SynTempFiles
  Write-Host 'Synedria stopped.'
}
