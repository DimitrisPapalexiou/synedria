# check-install.ps1 - shows what Synedria installed on this computer. Read only: it changes nothing.
# From ~/.claude/settings.json it reports only Synedria's own entries, never other values (they can hold tokens).
# ASCII only. Target: Windows PowerShell 5.1.
#   powershell -NoProfile -ExecutionPolicy Bypass -File C:/dev/synedria/tools/check-install.ps1
#   -NoNetwork  skips the comparison with GitHub.
param([switch]$NoNetwork)

$ErrorActionPreference = 'Stop'
$RepoDir = Split-Path -Parent $PSScriptRoot
foreach ($f in @(Get-ChildItem -Path (Join-Path $RepoDir 'app\lib') -Filter '*.ps1' | Sort-Object Name)) { . $f.FullName }
$ErrorActionPreference = 'Continue'
# Never wait for a password prompt.
$env:GIT_TERMINAL_PROMPT = '0'
$env:GCM_INTERACTIVE = 'Never'

$script:problems = 0
function Show([string]$state, [string]$label, [string]$value) {
  $mark = '    '; $color = 'Gray'
  switch ($state) {
    'ok' { $mark = '[OK]'; $color = 'Green' }
    'bad' { $mark = '[!!]'; $color = 'Red'; $script:problems++ }
    'warn' { $mark = '[..]'; $color = 'Yellow' }
  }
  Write-Host ('{0} {1,-28} {2}' -f $mark, $label, $value) -ForegroundColor $color
}
function Head([string]$text) { Write-Host ''; Write-Host $text -ForegroundColor Cyan }
function Get-Ago([datetime]$utc) {
  $m = ([DateTime]::UtcNow - $utc).TotalMinutes
  if ($m -lt 1) { return 'now' }
  if ($m -lt 90) { return ('{0:N0} min ago' -f $m) }
  return ('{0:N1} h ago' -f ($m / 60))
}
function Get-OrEmpty([string]$s) { if ($s) { return $s }; return '(empty)' }

Write-Host ('Synedria install check on ' + $env:COMPUTERNAME + ', ' + (Get-Date).ToString('yyyy-MM-dd HH:mm')) -ForegroundColor White
Write-Host 'Read only. Nothing is changed.'

# ---------- 1. Program ----------
Head '1. Program'
Show 'info' 'Folder' $RepoDir
Show 'info' 'Version' $script:SynVersion
$head = (Invoke-SynExe 'git' @('-C', $RepoDir, 'rev-parse', 'HEAD')).text.Trim()
$when = (Invoke-SynExe 'git' @('-C', $RepoDir, 'log', '-1', '--format=%cd', '--date=format:%Y-%m-%d %H:%M')).text.Trim()
if ($head) { Show 'info' 'Commit' ($head.Substring(0, 7) + '  ' + $when) } else { Show 'info' 'Commit' 'ZIP copy: not a git copy, no self-update' }
$origin = (Invoke-SynExe 'git' @('-C', $RepoDir, 'config', '--get', 'remote.origin.url')).text.Trim()
# Hide a user name or token written inside the URL.
$originShown = $origin -replace '//[^/@]+@', '//'
if ($origin) { Show 'info' 'Downloaded from' $originShown } elseif ($head) { Show 'bad' 'Downloaded from' 'no origin address' } else { Show 'info' 'Downloaded from' 'ZIP of a release' }
if (-not $NoNetwork -and $head -and $origin) {
  $ls = Invoke-SynExe 'git' @('-C', $RepoDir, 'ls-remote', 'origin', 'refs/heads/main')
  $remote = ''
  if ($ls.code -eq 0 -and $ls.text) { $remote = ($ls.text.Trim() -split '\s+')[0] }
  if (-not $remote) { Show 'warn' 'GitHub' 'could not reach GitHub' }
  elseif ($remote -eq $head) { Show 'ok' 'GitHub' 'up to date' }
  else {
    $anc = Invoke-SynExe 'git' @('-C', $RepoDir, 'merge-base', '--is-ancestor', $remote, $head)
    if ($anc.code -eq 0) { Show 'warn' 'GitHub' 'this copy has commits that are not on GitHub yet' }
    else { Show 'warn' 'GitHub' ('a newer version is on GitHub. Run: git -C ' + $RepoDir + ' pull') }
  }
}
$projId = ''
$dirs = $null
try { $dirs = Get-GitDirs $RepoDir } catch { $dirs = $null }
if ($dirs) { try { $projId = Get-ProjectIdFor $RepoDir $dirs.commonDir } catch { $projId = '' } }
if ($projId) { Show 'ok' 'Project id (presence)' $projId } elseif (-not $head) { Show 'info' 'Project id (presence)' 'not needed for a ZIP copy' } else { Show 'bad' 'Project id (presence)' 'none: no origin address and no .claude/project.json' }

# ---------- 2. Page ----------
Head '2. Synedria page'
$cfg = Get-SynConfig
$url = 'http://localhost:' + $cfg.port + '/'
try {
  $r = Invoke-WebRequest -UseBasicParsing -Uri ($url + 'api/ping') -TimeoutSec 3
  $v = ''
  if ($r.Content -match '"version"\s*:\s*"([^"]+)"') { $v = $Matches[1] }
  Show 'ok' 'Page' ($url + ' answers, version ' + $v)
} catch {
  Show 'warn' 'Page' 'not running now. To start it: double-click Synedria.cmd'
}

# ---------- 3. Setup ----------
Head '3. Setup (Synedria settings)'
$cfgPath = Get-SynConfigPath
if (Test-Path -LiteralPath $cfgPath) { Show 'ok' 'Settings file' $cfgPath } else { Show 'bad' 'Settings file' 'missing. Run the setup on the page.' }
if (Test-SynConfigBroken) { Show 'bad' 'Settings file' 'cannot be read (not valid JSON). Synedria saves nothing over it. In a path, write every \ as \\.' }
# Claude Desktop is an MSIX app. When it starts Synedria (for example an AI agent ran Start-Process), every
# NEW file that Synedria writes under %LOCALAPPDATA% can go to a private folder of the Claude app:
# Packages\Claude_*\LocalCache\Local\Synedria. Only the Claude app sees it, and Windows deletes it when
# Claude is uninstalled or reset (also the backups in it). A double-click on Synedria.cmd avoids it.
$privCopies = @()
$pkgRoot = Join-Path $env:LOCALAPPDATA 'Packages'
if (Test-Path -LiteralPath $pkgRoot) {
  foreach ($d in @(Get-ChildItem -LiteralPath $pkgRoot -Directory -Filter 'Claude_*' -ErrorAction SilentlyContinue)) {
    $pc = Join-Path $d.FullName 'LocalCache\Local\Synedria'
    if (Test-Path -LiteralPath $pc) { $privCopies += $pc }
  }
}
if ($privCopies.Count -eq 0) { Show 'ok' 'Private copy (Claude app)' 'none' }
foreach ($pc in $privCopies) {
  Show 'bad' 'Private copy (Claude app)' ($pc + '  Synedria wrote settings or backups here, inside the Claude app. Only Claude sees this folder, and Windows deletes it when Claude is uninstalled or reset. Close Synedria, start it with a double-click on Synedria.cmd, and copy the backups folder from here to a safe place.')
}
Show 'info' 'Name' (Get-OrEmpty ([string]$cfg.personName))
Show 'info' 'Language' (Get-OrEmpty ([string]$cfg.language))
Show 'info' 'Work mode' (Get-OrEmpty ([string]$cfg.workMode))
if ($cfg.wizardDone -eq $true) { Show 'ok' 'Setup finished' 'yes' } else { Show 'warn' 'Setup finished' 'no' }
$pd = [string]$cfg.presenceDir
if (Test-Path -LiteralPath $pd) { Show 'ok' 'Shared folder' $pd } else { Show 'bad' 'Shared folder' ($pd + '  (not found)') }

# ---------- 4. Presence check ----------
Head '4. Presence check (hooks in Claude Code)'
$hs = Get-SynPresenceHookState
Show 'info' 'Claude Code settings' $hs.settingsPath
if (-not $hs.settingsValid) { Show 'bad' 'settings.json' 'cannot be read (not valid JSON)' }
foreach ($ev in @($hs.events.Keys)) {
  if ($hs.events[$ev]) { Show 'ok' ('Hook ' + $ev) 'installed' } else { Show 'bad' ('Hook ' + $ev) 'missing. Presence tab > Install the presence check.' }
}
$hp = Get-SynHookScriptPath
if ($hs.scriptPresent) {
  if ($hs.scriptCurrent) { Show 'ok' 'Hook script' $hp }
  else { Show 'warn' 'Hook script' ($hp + '  (older copy. Install the presence check again.)') }
} else { Show 'bad' 'Hook script' ($hp + '  (missing)') }
Show 'info' 'Other hooks (not ours)' ([string]$hs.otherHooks + ', not touched')
$rc = Get-SynRemoteControlState
$rcv = 'not set'
if ($null -ne $rc.value) { $rcv = [string]$rc.value }
Show 'info' 'Remote Control at start' $rcv

# ---------- 5. Backups ----------
Head '5. Backups made by Synedria'
$bd = Join-Path (Get-SynHome) 'backups'
if (Test-Path -LiteralPath $bd) {
  $items = @(Get-ChildItem -LiteralPath $bd | Sort-Object LastWriteTime -Descending)
  Show 'ok' 'Backup folder' ($bd + '  (' + $items.Count + ' items)')
  foreach ($i in @($items | Select-Object -First 6)) { Show 'info' ($i.LastWriteTime.ToString('yyyy-MM-dd HH:mm')) $i.Name }
} else {
  Show 'info' 'Backup folder' 'none yet (nothing was changed)'
}

# ---------- 6. Shortcut ----------
Head '6. Desktop shortcut'
$lnk = Get-SynShortcutPath
if (Test-Path -LiteralPath $lnk) {
  $sh = New-Object -ComObject WScript.Shell
  $s = $sh.CreateShortcut($lnk)
  Show 'ok' 'Shortcut' $lnk
  Show 'info' 'Starts' (([string]$s.TargetPath) + ' ' + ([string]$s.Arguments)).Trim()
  if (([string]$s.IconLocation) -match '(?i)synedria\.ico') { Show 'ok' 'Icon' 'Synedria logo' } else { Show 'warn' 'Icon' ([string]$s.IconLocation) }
} else {
  Show 'warn' 'Shortcut' 'none on the desktop'
}

# ---------- 7. Shared folder ----------
Head '7. Shared folder: who works on this project'
if ($projId -and (Test-Path -LiteralPath $pd)) {
  $pdir = Join-Path $pd $projId
  $recs = @()
  if (Test-Path -LiteralPath $pdir) { $recs = @(Get-ChildItem -LiteralPath $pdir -Filter '*.json' -File) }
  if ($recs.Count -eq 0) { Show 'warn' 'Records' 'none yet. Open a Code session in this project folder.' }
  foreach ($f in $recs) {
    $o = $null
    try { $o = Read-SynJson $f.FullName } catch { $o = $null }
    $h = ''; $n = ''; $seen = $f.LastWriteTimeUtc
    if ($o) {
      $h = [string](Get-SynProp $o 'host' '')
      $n = [string](Get-SynProp $o 'name' '')
      try { $seen = ([DateTimeOffset]::Parse([string](Get-SynProp $o 'lastSeen' ''), [Globalization.CultureInfo]::InvariantCulture)).UtcDateTime } catch { }
    }
    $label = $h
    if ($h -eq $env:COMPUTERNAME) { $label = $h + ' (this PC)' }
    Show 'info' $label ((Get-OrEmpty $n) + ', last activity ' + (Get-Ago $seen))
  }
} else {
  Show 'warn' 'Records' 'cannot read: no project id or no shared folder'
}
$td = Get-SynTransferDir
if (Test-Path -LiteralPath $td) {
  $z = @(Get-ChildItem -LiteralPath $td -Filter '*.zip' -File)
  Show 'info' 'Transfer folder' ($td + '  (' + $z.Count + ' packages)')
} else {
  Show 'info' 'Transfer folder' ($td + '  (not created yet)')
}

# ---------- 8. Hook log ----------
Head '8. Last lines of hook.log'
$log = Join-Path (Get-SynHome) 'logs\hook.log'
if (Test-Path -LiteralPath $log) {
  foreach ($line in @(Get-Content -LiteralPath $log -Tail 5)) { Write-Host ('     ' + $line) -ForegroundColor Gray }
} else {
  Show 'info' 'hook.log' 'none yet'
}

Write-Host ''
if ($script:problems -eq 0) { Write-Host 'RESULT: no problems found.' -ForegroundColor Green }
else { Write-Host ('RESULT: ' + $script:problems + ' problem(s). See the lines marked [!!].') -ForegroundColor Red }
exit 0
