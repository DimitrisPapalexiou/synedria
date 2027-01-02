# server-job.ps1 - worker of "Move to the server" (see app\lib\servermove.ps1).
# Started hidden by the web server: powershell -File server-job.ps1 -JobId <id>
# It reads status.json of the job, does ONE phase (scan, prepare, apply, verify, files, cancel) and writes the state
# back after every step. ASCII only. Target: Windows PowerShell 5.1.

param([Parameter(Mandatory = $true)][string]$JobId)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$AppDir = Split-Path -Parent $PSScriptRoot
$RepoDir = Split-Path -Parent $AppDir
foreach ($n in @('common.ps1', 'status.ps1', 'sessions.ps1', 'quietlines.ps1', 'servermove.ps1', 'extrafiles.ps1')) { . (Join-Path (Join-Path $AppDir 'lib') $n) }

$Exporter = Join-Path $RepoDir 'scripts\windows\export-for-mac.ps1'
$Importer = Join-Path $RepoDir 'scripts\mac\import-from-windows.py'
$Verifier = Join-Path $RepoDir 'scripts\mac\verify-transfer.py'
$Receiver = Join-Path $RepoDir 'scripts\mac\receive-files.py'

if (-not (Test-SynJobId $JobId)) { exit 1 }
$JobDir = Get-SynJobDir $JobId
$LogPath = Join-Path $JobDir 'job.log'
$job = ConvertTo-SynJobTable (Read-SynJob $JobId)
if (-not $job.Count) { exit 1 }
$job['pid'] = $PID

function Log([string]$msg) {
  for ($i = 0; $i -lt 3; $i++) {
    try { [System.IO.File]::AppendAllText($LogPath, ((Get-Date).ToString('HH:mm:ss') + ' ' + $msg + "`r`n"), $script:Utf8NoBom); return }
    catch { Start-Sleep -Milliseconds 100 }
  }
}

function Step([string]$name) {
  $job['step'] = $name
  Write-SynJob $job
  Log ('--- ' + $name)
}

# Ends the job. $key is a locale key for the page, $detail plain text for the "details" box.
function Finish([string]$state, [string]$key, [string]$detail) {
  $job['state'] = $state
  $job['error'] = $key
  if ($detail) {
    if ($detail.Length -gt 4000) { $detail = $detail.Substring($detail.Length - 4000) }
    $job['detail'] = $detail
  }
  $job['endedAt'] = Get-SynNowIso
  Write-SynJob $job
  Log ('=== ' + $state + ' ' + $key)
  exit 0
}

# One argument for powershell.exe -File. A trailing backslash would escape the closing quote.
function Quote([string]$s) {
  $s = $s.Replace('"', '')
  if ($s.EndsWith('\')) { $s += '\' }
  return '"' + $s + '"'
}

# Runs the exporter in its own powershell.exe (it calls exit). Output goes to the log.
function Invoke-Exporter([string[]]$extra) {
  $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Quote $Exporter)) + $extra
  $outF = Join-Path $JobDir 'exporter.out'
  $errF = Join-Path $JobDir 'exporter.err'
  Log ('exporter ' + ($extra -join ' '))
  $p = Start-Process -FilePath $psExe -ArgumentList ($a -join ' ') -NoNewWindow -PassThru -RedirectStandardOutput $outF -RedirectStandardError $errF
  $null = $p.Handle   # without this, ExitCode can stay empty in Windows PowerShell 5.1
  $p.WaitForExit()
  $code = $p.ExitCode
  # The redirected output of powershell.exe is in the OEM code page of the console (Greek names).
  $oem = [System.Text.Encoding]::Default
  try { $oem = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage) } catch { }
  foreach ($f in @($outF, $errF)) {
    if (Test-Path -LiteralPath $f) { try { Log ([System.IO.File]::ReadAllText($f, $oem)) } catch { } }
  }
  Log ('exporter exit ' + $code)
  return $code
}

# Git Bash of Git for Windows (bin\bash.exe next to the folder of git.exe, or in the usual places).
function Find-GitBash {
  $cands = New-Object System.Collections.Generic.List[string]
  $gitCmd = Get-Command git.exe -ErrorAction SilentlyContinue
  if ($gitCmd) {
    $gitDir = Split-Path -Parent ([string]$gitCmd.Source)
    $gitHome = Split-Path -Parent $gitDir
    $cands.Add((Join-Path $gitHome 'bin\bash.exe'))
    $cands.Add((Join-Path (Split-Path -Parent $gitHome) 'bin\bash.exe'))
  }
  foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) {
    if ($pf) {
      $cands.Add((Join-Path $pf 'Git\bin\bash.exe'))
      $cands.Add((Join-Path $pf 'Programs\Git\bin\bash.exe'))
    }
  }
  foreach ($cand in $cands) { if ($cand -and (Test-Path -LiteralPath $cand)) { return $cand } }
  return ''
}

# Work that is only on this computer (commits not pushed, files without commit in the project folder and
# in its worktrees) goes to GitHub, to branches transfer/<computer>-<date>-<time>/... (never main), with
# scripts\transfer\push-transfer-branches.sh run by Git Bash. Only when the person checked the box on the
# page (job.push); without it the same script runs as a dry run, so the page can say what did NOT go.
# A branch with a .env file inside its commits is never pushed (RESULT blocked). A problem here never
# stops the move of the conversations: the page shows it (job.pushError) next to what was pushed.
# $real: push for real. $outName: the output file in the job folder. $prefix: the job keys
# ('push' for the real or dry run of prepare, 'pushPlan' for the list of the scan).
function Invoke-PushStep([bool]$real, [string]$outName, [string]$prefix) {
  $bashExe = Find-GitBash
  if (-not $bashExe) { $job[$prefix + 'Error'] = 'server.push.noBash'; Log 'push: Git Bash not found'; return }
  $pushSh = (Join-Path $RepoDir 'scripts\transfer\push-transfer-branches.sh').Replace('\', '/')
  $comp = (([string]$env:COMPUTERNAME).ToLowerInvariant()) -replace '[^a-z0-9-]', '-'
  if (-not $comp) { $comp = 'pc' }
  $tag = 'transfer/' + $comp + '-' + (Get-Date).ToString('yyyyMMdd-HHmm')
  if ($real) { $job['pushTag'] = $tag }
  $srcRoot = ([string]$job['sourceRoot']).Replace('\', '/').TrimEnd('/')
  $argList = @((Quote $pushSh))
  # The real run gets the list that the person saw on the page (the dry run of the scan): the script
  # uploads nothing that has a file outside that list (RESULT changed).
  if ($real) {
    $approved = Join-Path $JobDir 'push-approved.out'
    if (-not (Test-Path -LiteralPath $approved)) { $job[$prefix + 'Error'] = 'server.push.noList'; Log 'push: no list of the scan, nothing uploaded'; return }
    $argList += @('--execute', '--approved', (Quote ($approved.Replace('\', '/'))))
  }
  $argList += @('--tag', $tag, '--root', (Quote $srcRoot))
  foreach ($n in @($job['projects'])) { if ([string]$n) { $argList += (Quote ([string]$n)) } }
  $outF = Join-Path $JobDir $outName
  $errF = Join-Path $JobDir ($outName + '.err')
  # No password window and no question: a push that needs one fails and the page says so.
  $env:GIT_TERMINAL_PROMPT = '0'
  $env:GCM_INTERACTIVE = 'never'
  if (-not $env:GIT_SSH_COMMAND) { $env:GIT_SSH_COMMAND = 'ssh -o BatchMode=yes' }
  Log ('push (' + $prefix + ', real ' + $real + '): ' + $bashExe + ' ' + ($argList -join ' '))
  $proc = Start-Process -FilePath $bashExe -ArgumentList ($argList -join ' ') -NoNewWindow -PassThru -RedirectStandardOutput $outF -RedirectStandardError $errF
  $null = $proc.Handle   # without this, ExitCode can stay empty in Windows PowerShell 5.1
  if (-not $proc.WaitForExit(900000)) {
    # The whole tree: Git\bin\bash.exe is only a launcher; bash, git and ssh run below it.
    try { & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /PID $proc.Id /T /F 2>$null | Out-Null } catch { }
    $job[$prefix + 'Error'] = 'server.push.timeout'
    Log 'push: stopped after 15 minutes'
  }
  $text = ''
  if (Test-Path -LiteralPath $outF) { try { $text = [string](Read-SynSharedText $outF) } catch { $text = '' } }
  if (Test-Path -LiteralPath $errF) { try { Log ('push stderr: ' + [string](Read-SynSharedText $errF)) } catch { } }
  $pushedN = 0; $keptN = 0; $failedN = 0; $blockedN = 0; $skippedN = 0; $listN = 0; $changedN = 0; $unreachN = 0
  $short = New-Object System.Collections.Generic.List[string]
  foreach ($ln in ($text -split "`n")) {
    # The list can be long: it stays in its own file, not in the log.
    if ($ln.StartsWith("LIST`t")) { $listN++; continue }
    $short.Add($ln)
    if ($ln.StartsWith('RESULT pushed ')) { $pushedN++ }
    elseif ($ln.StartsWith('RESULT kept ')) { $keptN++ }
    elseif ($ln.StartsWith('RESULT failed ')) { $failedN++ }
    elseif ($ln.StartsWith('RESULT blocked ')) { $blockedN++ }
    elseif ($ln.StartsWith('RESULT skipped ')) { $skippedN++ }
    elseif ($ln.StartsWith('RESULT changed ')) { $changedN++ }
    elseif ($ln.StartsWith('RESULT unreachable ') -or $ln.StartsWith('RESULT behind ')) { $unreachN++ }
  }
  Log ($short.ToArray() -join "`n")
  if ($real) {
    $job['pushed'] = $pushedN
    $job['pushKept'] = $keptN
    $job['pushFailed'] = $failedN
  }
  $job[$prefix + 'Blocked'] = $blockedN
  $job[$prefix + 'Skipped'] = $skippedN
  $job[$prefix + 'Listed'] = $listN
  $job[$prefix + 'Changed'] = $changedN
  $job[$prefix + 'Unreachable'] = $unreachN
  # In the list of the scan a project whose server did not answer (or whose newer commits could not be
  # downloaded) is only named (it has no list, so
  # nothing of it can go up); in the real upload it is a failure.
  if ($real) { $failedN += $unreachN }
  if (-not $job[$prefix + 'Error']) {
    if ($failedN -gt 0 -or -not $text.Contains('tag: ' + $tag)) { $job[$prefix + 'Error'] = 'server.push.failed' }
  }
  Log ('push: pushed ' + $pushedN + ', kept ' + $keptN + ', failed ' + $failedN + ', blocked ' + $blockedN + ', changed ' + $changedN + ', skipped ' + $skippedN + ', files listed ' + $listN)
}

# Connects and keeps what the server said in server.json. Ends the job when it fails.
function Connect-Server {
  Step 'connect'
  # The folder of the projects on the server for the source of this job (older jobs: the code root).
  $root = [string]$job['codeRoot']
  if ($job.Contains('targetRoot')) { $root = [string]$job['targetRoot'] }
  $info = Test-SynServer ([string]$job['host']) $root
  if (-not $info.ok) { Finish 'failed' ([string]$info.message.key) ([string]$info.detail) }
  if (-not $info.homeOk) { Finish 'failed' 'server.err.home' ([string]$info.home) }
  if (-not $info.pythonOk) { Finish 'failed' 'server.err.python' ([string]$info.python) }
  Write-SynJson (Join-Path $JobDir 'server.json') $info
  Log ('server ' + $info.user + '@' + $info.name + ' home ' + $info.home + ' python ' + $info.python + ' root ' + $info.root)
  return $info
}

function Get-TargetArgs($info) {
  $root = [string]$info.root
  if (-not $root.StartsWith('/') -or -not (Test-SynRemoteRoot $root)) { Finish 'failed' 'server.err.root' $root }
  $os = 'macos'
  if ([string]$info.os -eq 'Linux') { $os = 'linux' }
  $a = @('-TargetOs', $os, '-TargetUser', (Quote ([string]$info.user)), '-TargetHome', (Quote ([string]$info.home)), '-TargetRoot', (Quote $root), '-SourceRoot', (Quote ([string]$job['sourceRoot'])))
  # A cloud drive folder: the same folder names, and no .env (the cloud drive has them already).
  if ($job['cloud'] -eq $true) { $a += @('-KeepNames', '-NoEnv') }
  return $a
}

# Runs the importer on the server (dry run or real). Returns its exit code; its report and output are
# fetched into the job folder.
function Invoke-RemoteImport([string]$mode) {
  $rd = [string]$job['remoteDir']
  $flag = ''
  if ($mode -eq 'execute') { $flag = ' --execute' }
  if ($job['cloud'] -eq $true) { $flag += ' --no-env' }
  $script = @(
    'umask 077',
    ("cd '" + $rd + "' || exit 90"),
    ("rm -f 'import-" + $mode + ".md' 'import-" + $mode + ".json'"),
    # --summary: what did NOT arrive (conversations the server has with other content, .env files that
    # are not placed), for the section "What was NOT transferred" of the page.
    ("python3 import-from-windows.py pkg --backup projects --report 'import-" + $mode + ".md' --summary 'import-" + $mode + ".json'" + $flag + " < /dev/null > 'import-" + $mode + ".out' 2>&1"),
    'echo "exit=$?"'
  ) -join "`n"
  $r = Invoke-SynSsh ([string]$job['host']) $script
  Log $r.text
  $code = -1
  foreach ($l in $r.lines) { if ($l -match '^exit=(\d+)$') { $code = [int]$Matches[1] } }
  foreach ($n in @(('import-' + $mode + '.md'), ('import-' + $mode + '.out'), ('import-' + $mode + '.json'))) {
    $local = Join-Path $JobDir $n
    $c = Invoke-SynScp @(([string]$job['host'] + ':' + $rd + '/' + $n), $local)
    if ($c.code -ne 0) { Log ('fetch ' + $n + ' failed: ' + $c.text) }
  }
  return $code
}

# Removes the clear copy on this computer. Long paths (\\?\) and a few tries (an antivirus or the
# indexer can hold a file for a moment). True when the folder is gone.
# Checks on the server that every conversation of the job is there and readable
# (scripts/mac/verify-transfer.py, read only). Keeps verify.json in the job folder.
function Invoke-RemoteVerify([bool]$withPackage) {
  $rd = [string]$job['remoteDir']
  $m = $null
  try { $m = Read-SynJson (Join-Path $JobDir 'manifest.json') } catch { $m = $null }
  $ids = @()
  if ($m) {
    foreach ($f in @($m.files)) {
      if (-not $f -or [string]$f.kind -ne 'transcript') { continue }
      $parts = ([string]$f.path).Split('/')
      if ($parts.Length -eq 3) { $ids += [System.IO.Path]::GetFileNameWithoutExtension($parts[2]) }
    }
  }
  foreach ($i in $ids) { if ($i -cnotmatch '^[0-9a-fA-F-]{8,64}$') { Log ('bad id ' + $i); return $false } }
  $info = $null
  try { $info = Read-SynJson (Join-Path $JobDir 'server.json') } catch { $info = $null }
  $root = ''
  if ($info) { $root = [string]$info.root }
  if (-not $ids.Count -or -not $root.StartsWith('/') -or -not (Test-SynRemoteRoot $root) -or -not (Test-SynRemotePath $rd)) { Log 'verify: nothing to check'; return $false }
  $r = Invoke-SynSsh ([string]$job['host']) ("umask 077 && mkdir -p -m 700 '" + $rd + "' && echo made")
  if ($r.code -ne 0) { Log $r.text; return $false }
  $c = Invoke-SynScp @($Verifier, ([string]$job['host'] + ':' + $rd + '/verify-transfer.py'))
  if ($c.code -ne 0) { Log ('verify: copy failed ' + $c.text); return $false }
  # --package pkg: each conversation is also compared with its copy in the package, while the package is
  # still there (right after the import). A conversation that the server had already from an earlier move
  # keeps its old copy (the importer never writes over a file): "not updated".
  $pkgArg = ''
  if ($withPackage) { $pkgArg = ' --package pkg' }
  $script = @(
    'umask 077',
    ("cd '" + $rd + "' || exit 90"),
    ("python3 verify-transfer.py --root '" + $root + "' --ids '" + ($ids -join ',') + "'" + $pkgArg + " < /dev/null > verify.json 2> verify.err"),
    'echo "exit=$?"',
    'rm -f verify-transfer.py'
  ) -join "`n"
  $r = Invoke-SynSsh ([string]$job['host']) $script
  Log $r.text
  $local = Join-Path $JobDir 'verify.json'
  # The answer of an earlier check must never be read as the answer of this one.
  Remove-Item -LiteralPath $local -Force -ErrorAction SilentlyContinue
  $c = Invoke-SynScp @(([string]$job['host'] + ':' + $rd + '/verify.json'), $local)
  if ($c.code -ne 0) { Log ('verify: fetch failed ' + $c.text); return $false }
  $v = $null
  try { $v = Read-SynJson $local } catch { $v = $null }
  $job['verifiedAt'] = Get-SynNowIso
  $job['verifyOk'] = [bool]($v -and $v.ok -eq $true)
  # Kept in the job: a later check runs without the package and cannot see it again.
  if ($v -and $v.compared -eq $true) {
    $job['compared'] = $true
    $job['notUpdated'] = @($v.notUpdated | Where-Object { $_ } | ForEach-Object { [string]$_ })
  }
  Log ('verify ok: ' + $job['verifyOk'] + ', not updated: ' + (@($job['notUpdated']) -join ','))
  return $true
}

# Keeps in the job the ids of the conversations that changed on this computer after the package was made
# (Get-SynGrownSessions in servermove.ps1). The page shows them as "not updated".
function Set-GrownSessions {
  $m = $null
  try { $m = Read-SynJson (Join-Path $JobDir 'manifest.json') } catch { $m = $null }
  $job['grown'] = @(Get-SynGrownSessions $m)
  Log ('changed on this computer after the package was made: ' + (@($job['grown']) -join ','))
}

# The local copies: pkg (conversations, .env) and files (files outside git, one file per index).
function Remove-LocalPackage {
  $all = $true
  foreach ($sub in @('pkg', 'files')) {
    $pkg = Join-Path $JobDir $sub
    $gone = $false
    for ($i = 0; $i -lt 5; $i++) {
      if (-not (Test-Path -LiteralPath $pkg)) { $gone = $true; break }
      try { [System.IO.Directory]::Delete(('\\?\' + $pkg), $true) }
      catch { Log ('local copy not removed yet: ' + $_.Exception.Message); Start-Sleep -Milliseconds (400 * ($i + 1)) }
    }
    if (-not $gone -and (Test-Path -LiteralPath $pkg)) { $all = $false; Log ('local copy NOT removed: ' + $pkg) }
  }
  $job['localLeft'] = (-not $all)
  if ($all) { Log 'local copies removed' }
  return $all
}

function Remove-RemoteDir([string]$sub) {
  $rd = [string]$job['remoteDir']
  if (-not $rd -or -not (Test-SynRemotePath $rd) -or -not $rd.EndsWith('/' + $JobId)) { return $false }
  $target = $rd
  if ($sub) { $target = $rd + '/' + $sub }
  $r = Invoke-SynSsh ([string]$job['host']) ("rm -rf '" + $target + "' && echo removed")
  Log $r.text
  return ($r.code -eq 0)
}

# Files outside git (not for a cloud source). The list with SHA-256 is made here, the server compares
# it with the project folders (receive-files.py plan). With $place, the files the server lacks are copied
# (one file per index, so no path and no non-ASCII name travels) and placed (receive-files.py place):
# never over a file of the server. Problems are kept in the job (filesOk, filesError) and do not stop
# the move of the conversations. Both copies of the files are removed at the end.
# Names: PowerShell does not tell $L from $l. The list of files is $flist (a loop over lines once
# overwrote it, and the server got no copy).
function Invoke-FilesStep([bool]$place) {
  $job['filesOk'] = $false
  $job['filesError'] = ''
  $rd = [string]$job['remoteDir']
  # The answers of an earlier run must never be read as the answers of this one.
  foreach ($n in @('files-local.json', 'files-plan.json', 'files-need.txt', 'files-plan.out', 'files-result.json', 'files-place.out')) {
    Remove-Item -LiteralPath (Join-Path $JobDir $n) -Force -ErrorAction SilentlyContinue
  }
  $info = $null
  $plan = $null
  try { $info = Read-SynJson (Join-Path $JobDir 'server.json') } catch { $info = $null }
  try { $plan = Read-SynJson (Join-Path $JobDir 'plan.json') } catch { $plan = $null }
  if (-not $info -or -not $plan -or -not (Test-SynRemotePath $rd)) { $job['filesError'] = 'server.err.files'; Log 'files: no plan or no server info'; return }
  # Other versions go to a side folder; each copy run has its own (a second run never meets the first).
  $sideBase = ([string]$info.home).TrimEnd('/') + '/synedria-files/' + $JobId
  $side = $sideBase + '/' + (Get-Date).ToString('yyyyMMdd-HHmmss')
  if (-not (Test-SynRemotePath $side)) { $job['filesError'] = 'server.err.files'; Log ('files: bad side folder ' + $side); return }
  $want = @($job['projects'] | ForEach-Object { ([string]$_).ToLowerInvariant() })
  $projects = @()
  foreach ($p in @($plan.projects)) {
    if (-not $p) { continue }
    if ($want.Count -and ($want -notcontains ([string]$p.name).ToLowerInvariant())) { continue }
    $projects += [pscustomobject]@{ name = [string]$p.name; path = [string]$p.path; target = [string]$p.targetPath }
  }
  Log ('files: listing ' + $projects.Count + ' project folders')
  $flist = New-SynFilesList $projects ([string]$env:COMPUTERNAME)
  Write-SynText (Join-Path $JobDir 'files-local.json') $flist.json
  Log ('files: ' + $flist.files + ' files outside git, ' + $flist.bytes + ' bytes')
  $job['filesListed'] = $flist.files
  $job['filesSide'] = $side

  $r = Invoke-SynSsh ([string]$job['host']) ("umask 077 && mkdir -p -m 700 '" + $rd + "' && rm -rf '" + $rd + "/files' && echo made")
  if ($r.code -ne 0) { Log $r.text; $job['filesError'] = 'server.err.filesCopy'; return }
  foreach ($pair in @(@((Join-Path $JobDir 'files-local.json'), 'files-local.json'), @($Receiver, 'receive-files.py'))) {
    $c = Invoke-SynScp @($pair[0], ([string]$job['host'] + ':' + $rd + '/' + $pair[1]))
    if ($c.code -ne 0) { Log ('files: copy failed ' + $c.text); $job['filesError'] = 'server.err.filesCopy'; return }
  }
  $script = @(
    'umask 077',
    ("cd '" + $rd + "' || exit 90"),
    'rm -f files-plan.json files-need.txt',
    ("python3 receive-files.py plan --list files-local.json --side '" + $sideBase + "' --out files-plan.json --need files-need.txt < /dev/null > files-plan.out 2>&1"),
    'echo "exit=$?"'
  ) -join "`n"
  $r = Invoke-SynSsh ([string]$job['host']) $script
  Log $r.text
  $code = -1
  foreach ($ln in $r.lines) { if ($ln -match '^exit=(\d+)$') { $code = [int]$Matches[1] } }
  foreach ($n in @('files-plan.json', 'files-need.txt', 'files-plan.out')) {
    $c = Invoke-SynScp @(([string]$job['host'] + ':' + $rd + '/' + $n), (Join-Path $JobDir $n))
    if ($c.code -ne 0) { Log ('fetch ' + $n + ' failed: ' + $c.text) }
  }
  if ($code -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $JobDir 'files-need.txt'))) { $job['filesError'] = 'server.err.files'; Remove-RemoteDir 'receive-files.py' | Out-Null; return }
  $need = New-Object System.Collections.Generic.List[int]
  foreach ($line in [System.IO.File]::ReadAllLines((Join-Path $JobDir 'files-need.txt'))) {
    $k = 0
    if ([int]::TryParse($line.Trim(), [ref]$k) -and $k -ge 0 -and $k -lt $flist.full.Count) { $need.Add($k) }
  }
  $job['filesNeed'] = $need.Count
  Log ('files: the server lacks ' + $need.Count + ' files')
  if (-not $place) {
    Remove-RemoteDir 'receive-files.py' | Out-Null
    $job['filesOk'] = $true
    return
  }

  # The copies, one file per index, in the job folder of this computer.
  $stage = Join-Path $JobDir 'files'
  # Old copies of a stopped run go first; from here on copies exist that only this step or "cancel" removes.
  if (-not (Remove-LocalPackage)) { $job['filesError'] = 'server.err.localLeft'; return }
  $job['localLeft'] = $true
  $job['filesRemote'] = $true
  Write-SynJob $job
  if ($need.Count) {
    $bytes = [int64]0
    foreach ($k in $need) { try { $bytes += (New-Object System.IO.FileInfo((Get-SynXLongPath $flist.full[$k]))).Length } catch { } }
    try {
      $drive = New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($JobDir))
      if ($drive.AvailableFreeSpace -lt ($bytes + 1073741824)) { Log ('files: not enough free space for ' + $bytes + ' bytes'); $job['filesError'] = 'server.err.filesSpace'; $job['localLeft'] = $false; $job['filesRemote'] = $false; Remove-RemoteDir 'receive-files.py' | Out-Null; return }
    } catch { }
    Initialize-SynDir $stage | Out-Null
    $failed = 0
    $staged = 0
    foreach ($k in $need) {
      try { [void](Copy-SynXFile $flist.full[$k] (Join-Path $stage ([string]$k))); $staged++ }
      catch { $failed++; if ($failed -le 20) { Log ('files: not copied (' + $_.Exception.Message + '): ' + $flist.full[$k]) } }
    }
    Log ('files: ' + $staged + ' copies made here for the server')
    if ($failed) { Log ('files: ' + $failed + ' files could not be read; the server reports them as missing') }
    # Into the job folder, which exists: scp then makes <job folder>/files on every system (with a
    # target that does not exist yet, some versions make files/files).
    $c = Invoke-SynScp @('-r', $stage, ([string]$job['host'] + ':' + $rd))
    $r = Invoke-SynSsh ([string]$job['host']) ("cd '" + $rd + "' && echo ""copies on the server: `$(find files -type f | wc -l)"" && find files -maxdepth 2 | head -3")
    Log $r.text
    Remove-LocalPackage | Out-Null
    if ($c.code -ne 0) {
      Log ('files: copy failed ' + $c.text)
      $job['filesError'] = 'server.err.filesCopy'
      if (Remove-RemoteDir 'files') { $job['filesRemote'] = $false }
      Remove-RemoteDir 'receive-files.py' | Out-Null
      return
    }
  } else {
    $job['localLeft'] = $false
    $r = Invoke-SynSsh ([string]$job['host']) ("umask 077 && mkdir -p -m 700 '" + $rd + "/files' && echo made")
    if ($r.code -ne 0) { Log $r.text }
  }
  $script = @(
    'umask 077',
    ("cd '" + $rd + "' || exit 90"),
    'rm -f files-result.json',
    ("python3 receive-files.py place --list files-local.json --side '" + $side + "' --staging files --out files-result.json < /dev/null > files-place.out 2>&1"),
    'echo "exit=$?"'
  ) -join "`n"
  $r = Invoke-SynSsh ([string]$job['host']) $script
  Log $r.text
  $code = -1
  foreach ($ln in $r.lines) { if ($ln -match '^exit=(\d+)$') { $code = [int]$Matches[1] } }
  foreach ($n in @('files-result.json', 'files-place.out')) {
    $c = Invoke-SynScp @(([string]$job['host'] + ':' + $rd + '/' + $n), (Join-Path $JobDir $n))
    if ($c.code -ne 0) { Log ('fetch ' + $n + ' failed: ' + $c.text) }
  }
  if (Remove-RemoteDir 'files') { $job['filesRemote'] = $false } else { Log 'files: the copies on the server were NOT removed' }
  Remove-RemoteDir 'receive-files.py' | Out-Null
  $res = $null
  try { $res = Read-SynJson (Join-Path $JobDir 'files-result.json') } catch { $res = $null }
  if ($code -ne 0 -or -not $res) { $job['filesError'] = 'server.err.files'; return }
  $job['filesOk'] = [bool]($res.ok -eq $true)
  $job['filesAt'] = Get-SynNowIso
  Log ('files: ok ' + $job['filesOk'])
}

try {
  Write-SynJob $job
  $phase = [string]$job['phase']
  Log ('=== ' + $phase + ' ' + $JobId)

  if ($phase -eq 'scan') {
    $info = Connect-Server
    Step 'scan'
    $a = @('-ManifestPath', (Quote (Join-Path $JobDir 'plan.json')), '-ReportPath', (Quote (Join-Path $JobDir 'export-report.md'))) + (Get-TargetArgs $info)
    $code = Invoke-Exporter $a
    if ($code -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $JobDir 'plan.json'))) { Finish 'failed' 'server.err.export' ('exit ' + $code) }
    # The list of what WOULD go to GitHub (dry run, nothing is uploaded): the page shows it next to the box.
    if ($job['files'] -eq $true) {
      try { Invoke-PushStep $false 'push-plan.out' 'pushPlan' } catch { Log ('push plan: ' + $_.Exception.Message); $job['pushPlanError'] = 'server.push.failed' }
    }
    Finish 'done' '' ''
  }

  if ($phase -eq 'prepare') {
    $info = Connect-Server
    $base = [string]$job['transferDir']
    if (-not $base) { $base = ([string]$info.home) + '/synedria-transfer' }
    $rd = $base.TrimEnd('/') + '/' + $JobId
    if (-not (Test-SynRemotePath $rd)) { Finish 'failed' 'server.err.root' $rd }
    $job['remoteDir'] = $rd
    # For the warning of the page: old conversations can be deleted on the server.
    $job['cleanup'] = [string]$info.cleanup

    # GitHub only when the person checked the box (job.push). Without it a dry run tells the page what
    # stays only on this computer.
    if ($job['push'] -eq $true) {
      Step 'push'
      try { Invoke-PushStep $true 'push.out' 'push' } catch { Log ('push: ' + $_.Exception.Message); $job['pushError'] = 'server.push.failed' }
    } elseif ($job['files'] -eq $true) {
      try { Invoke-PushStep $false 'push-plan.out' 'pushPlan' } catch { Log ('push (dry run): ' + $_.Exception.Message); $job['pushPlanError'] = 'server.push.failed' }
    }

    Step 'export'
    $only = (@($job['projects']) | ForEach-Object { [string]$_ }) -join ','
    $a = @('-Execute', '-StagingOnly', '-StagingDir', (Quote (Join-Path $JobDir 'pkg')), '-Only', (Quote $only),
      '-ManifestPath', (Quote (Join-Path $JobDir 'plan.json')), '-ReportPath', (Quote (Join-Path $JobDir 'export-report.md'))) + (Get-TargetArgs $info)
    $code = Invoke-Exporter $a
    $man = Join-Path $JobDir 'pkg\manifest.json'
    if ($code -ne 0 -or -not (Test-Path -LiteralPath $man)) { Remove-LocalPackage | Out-Null; Finish 'failed' 'server.err.export' ('exit ' + $code) }
    Copy-Item -LiteralPath $man -Destination (Join-Path $JobDir 'manifest.json') -Force

    Step 'copy'
    $r = Invoke-SynSsh ([string]$job['host']) ("umask 077 && mkdir -p -m 700 '" + $rd + "' && echo made")
    if ($r.code -ne 0) { Remove-LocalPackage | Out-Null; Finish 'failed' 'server.err.copy' $r.text }
    $c = Invoke-SynScp @('-r', (Join-Path $JobDir 'pkg'), ([string]$job['host'] + ':' + $rd + '/pkg'))
    if ($c.code -eq 0) { $c = Invoke-SynScp @($Importer, ([string]$job['host'] + ':' + $rd + '/import-from-windows.py')) }
    $localGone = Remove-LocalPackage
    if ($c.code -ne 0) { Remove-RemoteDir '' | Out-Null; Finish 'failed' 'server.err.copy' $c.text }
    if (-not $localGone) { Finish 'failed' 'server.err.localLeft' (Join-Path $JobDir 'pkg') }

    Step 'check'
    $code = Invoke-RemoteImport 'dryrun'
    $job['dryRunExit'] = $code
    if ($code -ne 0) { Finish 'failed' 'server.err.dryRun' ('exit ' + $code) }
    if ($job['files'] -eq $true) {
      Step 'files'
      try { Invoke-FilesStep $false } catch { Log ('files: ' + $_.Exception.Message); $job['filesError'] = 'server.err.files' }
    }
    Finish 'ready' '' ''
  }

  if ($phase -eq 'apply') {
    Step 'import'
    $code = Invoke-RemoteImport 'execute'
    $job['importExit'] = $code
    if ($code -ne 0) { Finish 'failed' 'server.err.import' ('exit ' + $code) }
    $job['applied'] = $true
    Step 'verify'
    if (-not (Invoke-RemoteVerify $true)) { $job['verifyOk'] = $false }
    # The package holds the .env files in clear form: away before the (long) copy of the files.
    if (Remove-RemoteDir 'pkg') { Log 'package on the server removed' } else { Log 'the package on the server was NOT removed'; $job['remoteLeft'] = $true }
    if ($job['files'] -eq $true) {
      Step 'files'
      try { Invoke-FilesStep $true } catch { Log ('files: ' + $_.Exception.Message); $job['filesError'] = 'server.err.files'; try { Remove-LocalPackage | Out-Null } catch { } }
    }
    # As late as possible: messages written here after the package was made (Claude can stay open) are
    # not on the server. The size of every conversation of this computer is compared with the package.
    Set-GrownSessions
    Step 'cleanup'
    if ($job['remoteLeft'] -eq $true) {
      if (Remove-RemoteDir 'pkg') { $job['remoteLeft'] = $false } else { Log 'the copy on the server was NOT removed' }
    }
    Remove-RemoteDir 'import-from-windows.py' | Out-Null
    Finish 'done' '' ''
  }

  if ($phase -eq 'verify') {
    Step 'verify'
    if (-not (Invoke-RemoteVerify $false)) { Finish 'failed' 'server.err.verify' '' }
    Set-GrownSessions
    Finish 'done' '' ''
  }

  if ($phase -eq 'files') {
    Step 'files'
    try { Invoke-FilesStep $true } catch { Log ('files: ' + $_.Exception.Message); $job['filesError'] = 'server.err.files'; try { Remove-LocalPackage | Out-Null } catch { } }
    if ($job['localLeft'] -eq $true) { Finish 'failed' 'server.err.localLeft' (Join-Path $JobDir 'files') }
    Finish 'done' '' ''
  }

  if ($phase -eq 'cancel') {
    Step 'cleanup'
    if (-not (Remove-LocalPackage)) { Finish 'failed' 'server.err.localLeft' (Join-Path $JobDir 'pkg') }
    if ($job['remoteDir']) {
      if (-not (Remove-RemoteDir '')) { Finish 'failed' 'server.err.cleanup' '' }
    }
    $job['remoteLeft'] = $false
    $job['filesRemote'] = $false
    # The conversations were moved already: the card of the finished move comes back (without copies).
    if ($job['applied'] -eq $true) { $job['phase'] = 'apply'; Finish 'done' '' '' }
    Finish 'cancelled' '' ''
  }

  Finish 'failed' 'server.err.phase' $phase
} catch {
  Log ('ERROR ' + $_.Exception.Message + ' ' + $_.ScriptStackTrace)
  try { Remove-LocalPackage | Out-Null } catch { }
  $job['state'] = 'failed'
  $job['error'] = 'server.err.unexpected'
  $job['detail'] = $_.Exception.Message
  try { Write-SynJob $job } catch { }
  exit 1
}
