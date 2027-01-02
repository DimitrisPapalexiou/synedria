# servermove.ps1 - "Move to the server": send the conversations of this PC to a central Mac (or any
# computer with SSH and Python 3), with the whole history, and import them there.
# ASCII only. Target: Windows PowerShell 5.1.
#
# How it works (no 7-Zip, no password: SSH already encrypts the connection):
#   1. scan     scripts\windows\export-for-mac.ps1 in a dry run with -ManifestPath: the projects of this PC.
#   2. prepare  the exporter with -Execute -StagingOnly into a job folder, scp of that folder and of
#               scripts/mac/import-from-windows.py to the server, the importer in a DRY RUN there.
#               The local staging folder (clear copies) is removed at once after the copy.
#   3. apply    the importer with --execute on the server (only after the person clicks), then the
#               copy on the server is removed. Reports of both runs are fetched and kept in the job folder.
#   files       (also a step of prepare and apply) the files of the project folders that git does not
#               carry: a list with SHA-256 here (app\lib\extrafiles.ps1), the server compares
#               (scripts/mac/receive-files.py), then only what it lacks is copied. Never over a file of
#               the server: another version goes to ~/synedria-files/<job id>/<project>/.
#   cancel      removes the copies on both sides.
# Two sources: the code folder of this computer (codeRoot -> code root of the server) and, when set, a
# folder that a cloud drive keeps the same on both computers (P:\Projects -> ~/pCloud Drive/Projects).
# For the cloud source the folder names stay, no .env and no file is copied (the cloud drive has them).
# Long steps run in a separate hidden PowerShell process (app\tools\server-job.ps1): the web server
# stays free and the page reads the state from status.json of the job.
#
# Nothing here ever deletes a file of the person: it removes only its own job copies, and on the
# server only below <transfer folder>/<job id>, a path it made and checked itself.

$script:SynSshOpts = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=30')

function Get-SynServerJobsDir { return (Get-SynSubDir 'server-jobs') }

# The OpenSSH of Windows first: the ssh/scp of Git for Windows (MSYS) on PATH read "C:\..." as a host
# named C and do not use the Windows ssh-agent.
function Get-SynSshExe([string]$name) {
  $p = Join-Path $env:SystemRoot ('System32\OpenSSH\' + $name + '.exe')
  if (Test-Path -LiteralPath $p) { return $p }
  $c = Get-Command $name -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  return ''
}

# Host as typed by the person: a name from ~/.ssh/config (macserver), user@host, or user@host.local.
function Test-SynServerHostText([string]$h) {
  # Never starts with "-": ssh would read it as an option (-F another config).
  return [bool](([string]$h).Trim() -cmatch '^[A-Za-z0-9_][A-Za-z0-9._-]*(@[A-Za-z0-9_][A-Za-z0-9._-]*)?$')
}

# A path on the server that we create, use in shell scripts and remove: absolute, plain characters only.
function Test-SynRemotePath([string]$p) {
  if (-not ($p -cmatch '^/[A-Za-z0-9._/-]+$')) { return $false }
  if (('/' + $p + '/').Contains('/../') -or ('/' + $p + '/').Contains('/./')) { return $false }
  return $true
}

# A folder on the server that the person types: absolute or "~/...", spaces allowed (a cloud drive
# folder such as "~/pCloud Drive/Projects"). It is only read or written below, never removed, and always
# goes into a shell script inside single quotes (Get-SynRemoteRootExpr).
function Test-SynRemoteRoot([string]$p) {
  if (-not ($p -cmatch '^(~/|/)[A-Za-z0-9._/ -]*$')) { return $false }
  $rest = $p
  if ($p.StartsWith('~/')) { $rest = $p.Substring(1) }
  $x = $rest + '/'
  if ($x.Contains('/../') -or $x.Contains('/./') -or $x.Contains('//')) { return $false }
  return $true
}

# The shell form of a checked root: '~/a b' -> "$HOME"'/a b'.
function Get-SynRemoteRootExpr([string]$p) {
  if ($p.StartsWith('~/')) { return '"$HOME"' + "'" + $p.Substring(1) + "'" }
  return "'" + $p + "'"
}

# Runs a shell script on the server. The script goes through stdin ("sh -s"), so no quoting of the
# command line is needed (Windows PowerShell 5.1 breaks double quotes inside native arguments).
function Invoke-SynSsh([string]$hostName, [string]$script, [int]$timeoutSec = 0) {
  $ssh = Get-SynSshExe 'ssh'
  if (-not $ssh) { return [pscustomobject]@{ code = -2; lines = @(); text = 'ssh.exe not found' } }
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $oldEnc = $OutputEncoding
  $out = @()
  $code = -1
  try {
    $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    # Windows PowerShell ends the text it pipes to a program with CR LF. The last line is a comment,
    # so that the stray CR never reaches a command (the exit code of ssh is that of the last command).
    $text = ($script -replace "`r", '') + "`n# end of script"
    $argList = @() + $script:SynSshOpts + @($hostName, 'sh -s')
    $out = @($text | & $ssh @argList 2>&1 | ForEach-Object { [string]$_ })
    $code = $LASTEXITCODE
  } catch {
    $out = @([string]$_.Exception.Message)
    $code = -1
  } finally {
    $OutputEncoding = $oldEnc
    $ErrorActionPreference = $old
  }
  return [pscustomobject]@{ code = $code; lines = $out; text = ($out -join "`n") }
}

# scp in batch mode. $from and $to are given as scp wants them (host:path for the server side).
function Invoke-SynScp([string[]]$argList) {
  $scp = Get-SynSshExe 'scp'
  if (-not $scp) { return [pscustomobject]@{ code = -2; text = 'scp.exe not found' } }
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $out = @()
  $code = -1
  try {
    $a = @('-B', '-q', '-p') + $script:SynSshOpts + $argList
    $out = @(& $scp @a 2>&1 | ForEach-Object { [string]$_ })
    $code = $LASTEXITCODE
  } catch {
    $out = @([string]$_.Exception.Message)
    $code = -1
  } finally { $ErrorActionPreference = $old }
  return [pscustomobject]@{ code = $code; text = ($out -join "`n") }
}

# "github.com/owner/repo" from any form of a git origin (https, ssh, with or without .git).
function Get-SynOriginKey([string]$origin) {
  $o = ([string]$origin).Trim().ToLowerInvariant()
  if (-not $o) { return '' }
  $o = $o -replace '\.git$', ''
  $o = $o -replace '/+$', ''
  $m = [regex]::Match($o, '^[a-z][a-z0-9+.\-]*://(?:[^@/]*@)?([^/:]+)(?::\d+)?/(.+)$')
  if ($m.Success) { return $m.Groups[1].Value + '/' + $m.Groups[2].Value }
  $m = [regex]::Match($o, '^(?:[^@]+@)?([^:/]+):(.+)$')
  if ($m.Success) { return $m.Groups[1].Value + '/' + $m.Groups[2].Value }
  return $o
}

# ---------- settings ----------

function Get-SynServerSettings {
  $cfg = Get-SynConfig
  return [ordered]@{
    host        = [string]$cfg.serverHost
    codeRoot    = [string]$cfg.serverCodeRoot
    transferDir = [string]$cfg.serverTransferDir
    source2     = [string]$cfg.serverSource2
    target2     = [string]$cfg.serverTarget2
    startUrl    = [string]$cfg.serverStartUrl
  }
}

# The sources of a move. 1: the code folder of this computer. 2: a cloud drive folder (when set).
function Get-SynServerSources {
  $cfg = Get-SynConfig
  $set = Get-SynServerSettings
  $list = @([ordered]@{ id = 1; source = [string]$cfg.codeRoot; target = [string]$set.codeRoot; cloud = $false })
  if ($set.source2 -and $set.target2) { $list += [ordered]@{ id = 2; source = [string]$set.source2; target = [string]$set.target2; cloud = $true } }
  return $list
}

function Get-SynServerSource([int]$id) {
  foreach ($s in @(Get-SynServerSources)) { if ([int]$s.id -eq $id) { return $s } }
  return $null
}

# ---------- connection test (fast, runs in the web server) ----------

# Claude Code on the server: where it is, its version, signed in or not. The same lines as the PROBE of
# scripts/mac/move-to-server.py (a test compares them). The answer of "claude auth status" holds an e-mail
# address and an organization: it stays on the server, only yes, no or unknown comes back.
# It is asked only where Claude Code was opened before: on a new account the command itself makes ~/.claude.json,
# and Synedria changes nothing there. Where it was used, claude can still update that file itself when it is
# asked (seen after an update of Claude Code). Only whether the file exists is looked at, never what is in it.
$script:SynClaudeProbe = @(
  'CL=$(command -v claude 2>/dev/null </dev/null)',
  'if [ -z "$CL" ]; then',
  '  for c in "$HOME/.local/bin/claude" /opt/homebrew/bin/claude /usr/local/bin/claude "$HOME/.claude/local/claude"; do',
  '    if [ -x "$c" ]; then CL="$c"; break; fi',
  '  done',
  'fi',
  'if [ -z "$CL" ]; then',
  '  D="$HOME/Library/Application Support/Claude/claude-code"',
  '  CL=$(ls -d "$D"/*/claude.app/Contents/MacOS/claude "$D"/*/*/claude.app/Contents/MacOS/claude 2>/dev/null </dev/null | sort -V | tail -n 1)',
  'fi',
  'echo "claude=$CL"',
  'if [ -n "$CL" ] && command -v python3 >/dev/null 2>&1; then python3 -c ''',
  'import json, os, re, subprocess, sys, time',
  '',
  '# All the questions together end within 20 seconds: a claude that hangs must not hold the page.',
  'end = time.time() + 20',
  '',
  'def run(args):',
  '    try:',
  '        p = subprocess.run([sys.argv[1]] + args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=max(0.1, end - time.time()))',
  '        return p.stdout.decode("utf-8", "replace")',
  '    except Exception:',
  '        return ""',
  '',
  'm = re.match("[0-9]+[.][0-9]+[.][0-9]+", run(["--version"]).strip())',
  'print("claudeVer=" + (m.group(0) if m else ""))',
  'a = "unknown"',
  'if m and os.path.lexists(os.path.expanduser("~/.claude.json")) and "claude auth status" in run(["auth", "status", "--help"]):',
  '    try:',
  '        v = json.loads(run(["auth", "status", "--json"])).get("loggedIn")',
  '        a = "yes" if v is True else "no" if v is False else "unknown"',
  '    except Exception:',
  '        pass',
  'print("claudeAuth=" + a)',
  ''' "$CL" 2>/dev/null </dev/null; fi'
)

# Reads home, system, python3, the code root and the git projects in it. Returns ok=false with a
# message key when the server cannot be reached without a password.
# $root: the folder of the projects on the server ('' = ~/dev). Every folder in it is listed (also a
# link, also a folder without git): dir=<git 0|1>|<link 0|1>|<origin>|<name>.
function Test-SynServer([string]$hostName, [string]$root, [switch]$Claude) {
  $hostName = ([string]$hostName).Trim()
  if (-not (Test-SynServerHostText $hostName)) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.host' } } }
  if (-not (Get-SynSshExe 'ssh') -or -not (Get-SynSshExe 'scp')) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.noSsh' } } }
  $root = ([string]$root).Trim()
  $lines = @(
    'echo "home=$HOME"',
    'echo "user=$(id -un)"',
    'echo "os=$(uname -s)"',
    'echo "name=$(hostname)"',
    'if command -v python3 >/dev/null 2>&1; then echo "python=$(python3 -c ''import sys; print(sys.version.split()[0])'')"; else echo "python="; fi'
  )
  # cleanupPeriodDays of the server (the rule of scripts\mac\move-to-server.py). Read only: the number or
  # one word, nothing else of settings.json is printed.
  $lines += @(
    'if command -v python3 >/dev/null 2>&1; then python3 -c ''',
    'import json, os',
    'v = "invalid"',
    'try:',
    '    with open(os.path.join(os.path.expanduser("~"), ".claude", "settings.json"), "rb") as f:',
    '        d = json.loads(f.read().decode("utf-8-sig"))',
    '    n = d.get("cleanupPeriodDays") if isinstance(d, dict) else None',
    '    if n is None: v = "missing"',
    '    elif isinstance(n, (int, float)) and not isinstance(n, bool): v = "%d" % n',
    'except FileNotFoundError: v = "nofile"',
    'except Exception: v = "invalid"',
    'print("cleanup=" + v)',
    ''' </dev/null 2>/dev/null; fi'
  )
  if ($Claude) { $lines += $script:SynClaudeProbe }
  $rootExpr = '"$HOME/dev"'
  if ($root) {
    if (-not (Test-SynRemoteRoot $root)) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.root' } } }
    $rootExpr = Get-SynRemoteRootExpr $root
  }
  # A folder the SSH session may not read (macOS privacy rules on a cloud drive): rootDenied=1.
  $lines += @(
    ('R=' + $rootExpr),
    'echo "root=$R"',
    'if [ -d "$R" ]; then echo "rootExists=1"; ls "$R" >/dev/null 2>&1 || echo "rootDenied=1"; for d in "$R"/*; do [ -d "$d" ] || [ -L "$d" ] || continue; g=0; o=; if [ -e "$d/.git" ]; then g=1; o=$(git -C "$d" remote get-url origin 2>/dev/null); fi; l=0; [ -L "$d" ] && l=1; echo "dir=$g|$l|$o|$(basename "$d")"; done; else echo "rootExists=0"; case "$(ls -d "$R" 2>&1)" in *"not permitted"*) echo "rootDenied=1";; esac; fi'
  )
  $r = Invoke-SynSsh $hostName ($lines -join "`n")
  if ($r.code -ne 0) {
    $key = 'server.err.connect'
    if ($r.text -match '(?i)permission denied') { $key = 'server.err.auth' }
    elseif ($r.text -match '(?i)host key verification failed|no matching host key|REMOTE HOST IDENTIFICATION') { $key = 'server.err.hostKey' }
    elseif ($r.text -match '(?i)could not resolve|name or service not known|no such host') { $key = 'server.err.resolve' }
    Write-SynLog 'server.log' ('server test ' + $hostName + ' failed: ' + $r.code + ' ' + $r.text)
    return [ordered]@{ ok = $false; message = @{ key = $key; vars = @{ host = $hostName } }; detail = $r.text }
  }
  $info = [ordered]@{ ok = $true; host = $hostName; home = ''; user = ''; os = ''; name = ''; python = ''; root = ''; rootExists = $false; rootDenied = $false; cleanup = ''; repos = @(); dirs = @() }
  $cc = @{ path = ''; version = ''; auth = '' }
  $repos = New-Object System.Collections.Generic.List[object]
  $dirs = New-Object System.Collections.Generic.List[object]
  foreach ($line in $r.lines) {
    $i = $line.IndexOf('=')
    if ($i -lt 1) { continue }
    $k = $line.Substring(0, $i); $v = $line.Substring($i + 1)
    switch ($k) {
      'home' { $info.home = $v }
      'user' { $info.user = $v }
      'os' { $info.os = $v }
      'name' { $info.name = $v }
      'python' { $info.python = $v }
      'root' { $info.root = $v }
      'rootExists' { $info.rootExists = ($v -eq '1') }
      'rootDenied' { $info.rootDenied = ($v -eq '1') }
      'cleanup' { $info.cleanup = $v }
      'claude' { $cc.path = $v }
      'claudeVer' { $cc.version = $v }
      'claudeAuth' { $cc.auth = $v }
      'dir' {
        $f = $v.Split([char[]]@([char]'|'), 4)
        if ($f.Length -eq 4 -and $f[3]) {
          $d = [ordered]@{ name = $f[3]; git = ($f[0] -eq '1'); link = ($f[1] -eq '1'); origin = $f[2]; key = (Get-SynOriginKey $f[2]) }
          $dirs.Add($d)
          if ($d.git) { $repos.Add($d) }
        }
      }
    }
  }
  if ($Claude) { $info['claude'] = Get-SynServerClaude $cc.path $cc.version $cc.auth $info.os }
  $info.repos = $repos.ToArray()
  $info.dirs = $dirs.ToArray()
  $info.pythonOk = $false
  if ($info.python -match '^3\.(\d+)') { $info.pythonOk = ([int]$Matches[1] -ge 8) }
  $info.homeOk = (Test-SynRemotePath $info.home)
  return $info
}

# What the probe printed about Claude Code. Over SSH the keychain of a Mac is locked, so "not signed in"
# can be wrong there: it counts only on a server that is not a Mac.
function Get-SynServerClaude([string]$path, [string]$version, [string]$auth, [string]$os) {
  if ($version -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+\z') { $version = '' }
  $state = 'unknown'
  if ($auth -ceq 'yes') { $state = 'yes' }
  elseif ($auth -ceq 'no' -and $os -and $os -cne 'Darwin') { $state = 'no' }
  return [ordered]@{ found = [bool]$path; path = $path; version = $version; signedIn = $state }
}

# Saves the host (and the optional roots) after a good test.
function Set-SynServerSettings($body) {
  # Save-SynConfig writes nothing over a config.json that cannot be read: say so, never "saved".
  if (Test-SynConfigBroken) { return [ordered]@{ ok = $false; message = (Get-SynConfigBrokenMessage) } }
  $cfg = Get-SynConfig
  $h = ([string](Get-SynProp $body 'host' '')).Trim()
  if ($h -and -not (Test-SynServerHostText $h)) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.host' } } }
  $cfg.serverHost = $h
  $p = $body.PSObject.Properties['codeRoot']
  if ($p) {
    $v = ([string]$p.Value).Trim().TrimEnd('/')
    if ($v -and -not (Test-SynRemoteRoot $v)) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.root' } } }
    $cfg.serverCodeRoot = $v
  }
  # The temporary folder is removed below by the app: plain characters only.
  $p = $body.PSObject.Properties['transferDir']
  if ($p) {
    $v = ([string]$p.Value).Trim().TrimEnd('/')
    if ($v -and -not (Test-SynRemotePath $v)) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.root' } } }
    $cfg.serverTransferDir = $v
  }
  # The second source: a folder of this computer and the same folder on the server (both or none).
  $p = $body.PSObject.Properties['source2']
  if ($p) {
    $v = ([string]$p.Value).Trim()
    if ($v.Length -gt 3) { $v = $v.TrimEnd('\') }
    if ($v -and (-not [System.IO.Path]::IsPathRooted($v) -or $v -notmatch '^[A-Za-z]:\\' -or $v.IndexOfAny([System.IO.Path]::GetInvalidPathChars()) -ge 0)) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.source2' } } }
    $cfg.serverSource2 = $v
  }
  $p = $body.PSObject.Properties['target2']
  if ($p) {
    $v = ([string]$p.Value).Trim().TrimEnd('/')
    if ($v -and -not (Test-SynRemoteRoot $v)) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.target2' } } }
    $cfg.serverTarget2 = $v
  }
  $p = $body.PSObject.Properties['startUrl']
  if ($p) {
    $v = ([string]$p.Value).Trim()
    if ($v -and $v -cnotmatch '^https://[^\s"''<>`]+$') { return [ordered]@{ ok = $false; message = @{ key = 'server.err.startUrl' } } }
    $cfg.serverStartUrl = $v
  }
  Save-SynConfig $cfg
  return [ordered]@{ ok = $true; settings = (Get-SynServerSettings) }
}

# ---------- jobs ----------

function New-SynJobId { return ((Get-Date).ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)) }

function Test-SynJobId([string]$id) { return [bool]($id -cmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') }

function Get-SynJobDir([string]$id) { return (Join-Path (Get-SynServerJobsDir) $id) }

# Reads a file that another process may be writing or replacing at the same moment (the web server
# reads what the worker writes): the read never blocks the writer.
function Read-SynSharedText([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { return '' }
  $fs = $null
  try {
    $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
    $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
    return $sr.ReadToEnd()
  } catch { return '' } finally { if ($fs) { $fs.Dispose() } }
}

function Read-SynJob([string]$id) {
  if (-not (Test-SynJobId $id)) { return $null }
  $p = Join-Path (Get-SynJobDir $id) 'status.json'
  # The worker replaces the file (delete, then move): try again for a moment when it is missing.
  for ($i = 0; $i -lt 4; $i++) {
    $t = Read-SynSharedText $p
    if ($t -and $t.Trim()) {
      try { return (ConvertFrom-Json -InputObject $t) } catch { }
    }
    Start-Sleep -Milliseconds 120
  }
  return $null
}

function Write-SynJob($job) {
  $job['updatedAt'] = Get-SynNowIso
  $dir = Get-SynJobDir ([string]$job['id'])
  Initialize-SynDir $dir | Out-Null
  $tmp = Join-Path $dir ('status.json.' + $PID + '.tmp')
  Write-SynJson $tmp $job
  $dst = Join-Path $dir 'status.json'
  for ($i = 0; $i -lt 10; $i++) {
    try { Move-Item -LiteralPath $tmp -Destination $dst -Force -ErrorAction Stop; return }
    catch { Start-Sleep -Milliseconds 150 }
  }
  Move-Item -LiteralPath $tmp -Destination $dst -Force
}

# True while a job left copies that only "cancel" removes: a package on the server (it holds the
# .env files in clear form) or on this computer.
function Test-SynJobNeedsCleanup($s) {
  if (-not $s) { return $false }
  if ([string]$s.state -eq 'cancelled') { return $false }
  if ($s.localLeft -eq $true) { return $true }
  # Copies of files outside git on the server (the worker stopped during the step "files").
  if ($s.filesRemote -eq $true) { return $true }
  if (-not [string]$s.remoteDir) { return $false }
  if ($s.remoteLeft -eq $true) { return $true }
  return ((@('prepare', 'apply', 'cancel') -contains [string]$s.phase) -and (@('ready', 'failed') -contains [string]$s.state))
}

# The job as a hashtable we can change (status.json is read back as a PSCustomObject).
function ConvertTo-SynJobTable($s) {
  $h = [ordered]@{}
  if ($s) { foreach ($p in $s.PSObject.Properties) { $h[$p.Name] = $p.Value } }
  return $h
}

# The newest job, or $null.
function Get-SynLatestJob {
  $dir = Get-SynServerJobsDir
  $last = @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object { Test-SynJobId $_.Name } | Sort-Object Name | Select-Object -Last 1)
  if (-not $last.Count) { return $null }
  return (Read-SynJob $last[0].Name)
}

# A job counts as running while its state says so AND its worker process is alive.
function Test-SynJobRunning($s) {
  if (-not $s) { return $false }
  if ([string]$s.state -ne 'running') { return $false }
  $procId = 0
  if (-not [int]::TryParse([string]$s.pid, [ref]$procId) -or $procId -le 0) {
    # Just started: the process id is written a moment later.
    $u = [datetime]::MinValue
    if ([datetime]::TryParse([string]$s.updatedAt, [ref]$u)) { return (((Get-Date).ToUniversalTime() - $u.ToUniversalTime()).TotalSeconds -lt 30) }
    return $false
  }
  $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
  return [bool]$p
}

function Read-SynJobText([string]$id, [string]$name) {
  return (Read-SynSharedText (Join-Path (Get-SynJobDir $id) $name))
}

# GET /api/server/job: the state of a job (default the newest) with its reports and the list of
# conversations it holds.
function Get-SynServerJobView([string]$id) {
  $s = $null
  if ($id) { $s = Read-SynJob $id } else { $s = Get-SynLatestJob }
  if (-not $s) { return [ordered]@{ ok = $true; job = $null } }
  $jid = [string]$s.id
  if ([string]$s.state -eq 'running' -and -not (Test-SynJobRunning $s)) {
    # The worker is gone without writing an end state (the PC was restarted, or it crashed).
    $t = ConvertTo-SynJobTable $s
    $t['state'] = 'failed'
    $t['error'] = 'server.err.workerGone'
    try { Write-SynJob $t } catch { }
    $s = Read-SynJob $jid
  }
  $view = [ordered]@{ ok = $true; job = $s; needsCleanup = (Test-SynJobNeedsCleanup $s) }
  $view.scan = $null
  $view.exportReport = Read-SynJobText $jid 'export-report.md'
  $view.dryRunReport = Read-SynJobText $jid 'import-dryrun.md'
  $view.pushReport = Get-SynShortPushText (Read-SynJobText $jid 'push.out')
  # The dry run of the same script: what would go to GitHub (scan) or what stayed only here (prepare
  # without the box). The page groups the lines by project.
  $view.pushPlan = Get-SynShortPushText (Read-SynJobText $jid 'push-plan.out')
  $view.importReport = Read-SynJobText $jid 'import-execute.md'
  $view.log = Read-SynJobText $jid 'job.log'
  # What was NOT transferred: the counts of the exporter (conversations outside the projects) and the
  # summaries of the importer (conversations the server has with other content, .env files not placed).
  # The manifest can be large: only its small "notMoved" object is read (no nested object inside it).
  $view.notMoved = $null
  if ([string]$s.state -ne 'running') {
    foreach ($mn in @('manifest.json', 'plan.json')) {
      $mt = Read-SynJobText $jid $mn
      $mm = [regex]::Match([string]$mt, '"notMoved"\s*:\s*(\{[^{}]*\})')
      if ($mm.Success) { try { $view.notMoved = ConvertFrom-Json -InputObject $mm.Groups[1].Value; break } catch { } }
    }
  }
  $view.dryRunSummary = $null
  $view.importSummary = $null
  foreach ($pair in @(@('dryRunSummary', 'import-dryrun.json'), @('importSummary', 'import-execute.json'))) {
    $st = Read-SynJobText $jid $pair[1]
    if ($st) { try { $view[$pair[0]] = ConvertFrom-Json -InputObject $st } catch { $view[$pair[0]] = $null } }
  }
  $view.verify = $null
  $vt = Read-SynJobText $jid 'verify.json'
  if ($vt) { try { $view.verify = ConvertFrom-Json -InputObject $vt } catch { $view.verify = $null } }
  if ($view.log.Length -gt 20000) { $view.log = $view.log.Substring($view.log.Length - 20000) }
  if ([string]$s.phase -eq 'scan') { $view.scan = Get-SynScanView $jid $s }
  # Files outside git: what the server said (small summaries; the full lists stay in the job folder).
  $view.filesPlan = $null
  $view.filesResult = $null
  foreach ($pair in @(@('filesPlan', 'files-plan.json'), @('filesResult', 'files-result.json'))) {
    $ft = Read-SynJobText $jid $pair[1]
    if ($ft) { try { $view[$pair[0]] = ConvertFrom-Json -InputObject $ft } catch { $view[$pair[0]] = $null } }
  }
  # The titles come from the Desktop records (slow to read): only when the job waits or ended.
  $view.sessions = @()
  if ([string]$s.state -ne 'running') { $view.sessions = @(Get-SynJobSessions $jid) }
  return $view
}

# The projects of a scan, with the state on the server next to each one:
# ready, missing (no folder), otherOrigin, noGit (a folder without git for a project with git),
# cloud (a cloud source whose folder the SSH session may not read: the cloud drive has it).
function Get-SynScanView([string]$id, $job) {
  $m = $null
  try { $m = Read-SynJson (Join-Path (Get-SynJobDir $id) 'plan.json') } catch { $m = $null }
  if (-not $m) { return $null }
  $server = $null
  try { $server = Read-SynJson (Join-Path (Get-SynJobDir $id) 'server.json') } catch { $server = $null }
  $dirByName = @{}
  if ($server) {
    $all = @($server.dirs)
    # A scan of an older version knows only the git folders.
    if (-not $server.PSObject.Properties['dirs']) { $all = @($server.repos) }
    foreach ($r in $all) {
      if (-not $r) { continue }
      if (-not $r.PSObject.Properties['git']) { $r | Add-Member -NotePropertyName git -NotePropertyValue $true -Force }
      $dirByName[[string]$r.name] = $r
    }
  }
  $cloud = [bool]($job -and $job.cloud -eq $true)
  $denied = [bool]($server -and $server.rootDenied -eq $true)
  $list = New-Object System.Collections.Generic.List[object]
  foreach ($p in @($m.projects)) {
    if (-not $p) { continue }
    $sessions = 0; $wt = 0; $bytes = [int64]0
    foreach ($h in @($p.historyFolders)) { if ($h) { $sessions += [int]$h.sessions; $bytes += [int64]$h.bytes; if ($h.worktree) { $wt += [int]$h.sessions } } }
    $tn = [string]$p.targetName
    $onServer = 'missing'
    $r = $null
    if ($dirByName.ContainsKey($tn)) { $r = $dirByName[$tn] }
    if ($r) {
      $a = Get-SynOriginKey ([string]$p.origin)
      # A cloud source moves only the history: git and origin of the folder do not matter.
      if ($cloud -or -not [bool]$p.git) { $onServer = 'ready' }
      elseif (-not [bool]$r.git) { $onServer = 'noGit' }
      elseif (-not $a -or ([string]$r.key) -eq $a) { $onServer = 'ready' }
      else { $onServer = 'otherOrigin' }
    } elseif ($cloud -and $denied) { $onServer = 'cloud' }
    $list.Add([ordered]@{
        name = [string]$p.name; path = [string]$p.path; git = [bool]$p.git; origin = [string]$p.origin
        dirty = [int]$p.dirty; ahead = [int]$p.ahead; sessions = $sessions; worktreeSessions = $wt
        bytes = $bytes; desktopRecords = [int]$p.desktopRecords; env = @($p.env).Count
        targetName = $tn; targetPath = [string]$p.targetPath; onServer = $onServer
      })
  }
  return [ordered]@{ projects = $list.ToArray(); warnings = @($m.warnings); totals = $m.totals; target = $m.target; source = $m.source; cloud = $cloud; rootDenied = $denied }
}

# The conversations of a job (from the manifest that the prepare step keeps), with the Desktop title.
function Get-SynJobSessions([string]$id) {
  $cache = Join-Path (Get-SynJobDir $id) 'sessions.json'
  if (Test-Path -LiteralPath $cache) {
    $c = $null
    try { $c = Read-SynJson $cache } catch { $c = $null }
    if ($c) {
      # The archive mark changes after the move (the person archives on this PC): read it again.
      $rows = @($c.list | Where-Object { $_ })
      $live = $null
      try { $live = Get-SynDesktopSessionMap } catch { $live = $null }
      if ($live) {
        foreach ($row in $rows) {
          if ($row -and $row.id -and $live.ContainsKey([string]$row.id)) {
            try { $row.archived = [bool]$live[[string]$row.id]['archived'] } catch { }
          }
        }
      }
      return $rows
    }
  }
  $m = $null
  try { $m = Read-SynJson (Join-Path (Get-SynJobDir $id) 'manifest.json') } catch { $m = $null }
  if (-not $m) { return @() }
  $titles = @{}
  try { $titles = Get-SynDesktopSessionMap } catch { $titles = @{} }
  # History folder of this computer -> its name on the server.
  $toName = @{}
  foreach ($p in @($m.projects)) { foreach ($h in @($p.historyFolders)) { if ($h -and $h.name) { $toName[[string]$h.name] = [string]$h.targetName } } }
  $computer = ''
  if ($m.source) { $computer = [string]$m.source.computer }
  $out = New-Object System.Collections.Generic.List[object]
  foreach ($f in @($m.files)) {
    if (-not $f -or [string]$f.kind -ne 'transcript') { continue }
    $parts = ([string]$f.path).Split('/')
    if ($parts.Length -ne 3) { continue }
    $sid = [System.IO.Path]::GetFileNameWithoutExtension($parts[2])
    $title = ''
    $archived = $false
    $last = ''
    if ($titles -and $titles.ContainsKey($sid)) {
      $t = $titles[$sid]
      $title = [string]$t['title']
      $archived = [bool]$t['archived']
      $last = [string]$t['last']
    }
    $target = ''
    if ($toName.ContainsKey($parts[1]) -and $toName[$parts[1]]) { $target = '~/.claude/projects/' + $toName[$parts[1]] + '/' + $parts[2] }
    $out.Add([ordered]@{ project = [string]$f.project; folder = $parts[1]; id = $sid; title = $title; archived = $archived; last = $last; bytes = [int64]$f.bytes; target = $target; computer = $computer })
  }
  try { Write-SynJson $cache ([ordered]@{ list = $out.ToArray() }) } catch { }
  return $out.ToArray()
}

# The output of push-transfer-branches.sh for the page: at most 200 names (LIST, NEW, ENV) per branch, then a
# line MORE<TAB><LIST|NEW|ENV><TAB><project><TAB><branch><TAB><how many more>. A list of tens of thousands of
# names would freeze the page. The complete list stays in the file of the job: the upload is compared with it.
function Get-SynShortPushText([string]$text, [int]$max = 200) {
  if (-not $text) { return '' }
  $out = New-Object System.Text.StringBuilder
  $seen = New-Object 'System.Collections.Generic.Dictionary[string,int]'   # not @{}: branch names differ by case
  $order = New-Object System.Collections.Generic.List[string]
  foreach ($ln in $text.Split("`n")) {
    if ($ln.StartsWith("LIST`t") -or $ln.StartsWith("NEW`t") -or $ln.StartsWith("ENV`t")) {
      $i = $ln.IndexOf("`t", $ln.IndexOf("`t") + 1)
      if ($i -gt 0) { $i = $ln.IndexOf("`t", $i + 1) }
      if ($i -gt 0) {
        $key = $ln.Substring(0, $i)
        if (-not $seen.ContainsKey($key)) { $seen[$key] = 0; $order.Add($key) }
        $seen[$key] = $seen[$key] + 1
        if ($seen[$key] -gt $max) { continue }
      }
    }
    [void]$out.Append($ln).Append("`n")
  }
  foreach ($key in $order) {
    if ($seen[$key] -gt $max) { [void]$out.Append("MORE`t" + $key + "`t" + ($seen[$key] - $max) + "`n") }
  }
  return $out.ToString().TrimEnd("`n")
}

# The ids of the conversations whose file on this computer no longer has the size that the manifest of the
# package says: something was written in them after the package was made, and it is not on the server.
# A file that is gone is not reported (the server has the copy of the package). A file that is there but
# cannot be read is reported: nobody knows whether something was written in it.
function Get-SynGrownSessions($manifest) {
  $ids = New-Object System.Collections.Generic.List[string]
  if (-not $manifest -or -not $manifest.source) { return $ids.ToArray() }
  $projRoot = [string]$manifest.source.projectsRoot
  if (-not $projRoot) { return $ids.ToArray() }
  foreach ($f in @($manifest.files)) {
    if (-not $f -or [string]$f.kind -ne 'transcript') { continue }
    $parts = ([string]$f.path).Split('/')
    if ($parts.Length -ne 3 -or $parts[0] -ne 'projects') { continue }
    $grown = $true
    $fs = $null
    try {
      $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
      $path = Get-SynXLongPath ([System.IO.Path]::Combine($projRoot, $parts[1], $parts[2]))
      $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
      $grown = ($fs.Length -ne [int64]$f.bytes)
      # Claude adds lines of its own when it closes: nobody wrote in the conversation.
      if ($grown -and $fs.Length -gt [int64]$f.bytes) { $grown = -not (Test-SynQuietFrom $path ([int64]$f.bytes)) }
    } catch {
      $why = $_.Exception.GetBaseException()
      if ($why -is [System.IO.FileNotFoundException] -or $why -is [System.IO.DirectoryNotFoundException]) { $grown = $false }
    } finally { if ($fs) { $fs.Dispose() } }
    if ($grown) { $ids.Add([System.IO.Path]::GetFileNameWithoutExtension($parts[2])) }
  }
  return $ids.ToArray()
}

# The list of files that the person saw next to the box "upload to GitHub": the dry run of the scan job
# whose card was on the page. Returns its path, or '' when there is no such list (then nothing is uploaded).
function Get-SynApprovedPushList([string]$scanId, [string]$sourceRoot) {
  $s = Read-SynJob $scanId
  if (-not $s -or [string]$s.phase -ne 'scan' -or [string]$s.state -ne 'done') { return '' }
  if ([string]$s.pushPlanError -or -not ([string]$s.sourceRoot -ieq $sourceRoot)) { return '' }
  $p = Join-Path (Get-SynJobDir $scanId) 'push-plan.out'
  if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
  return ''
}

# Starts the worker for one phase. Only one job may run at a time.
function Start-SynServerJob([string]$phase, $body) {
  $latest = Get-SynLatestJob
  if (Test-SynJobRunning $latest) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.busy' } } }
  # A new scan or move must not hide a job whose copies are still on the server or here.
  if (($phase -eq 'scan' -or $phase -eq 'prepare') -and (Test-SynJobNeedsCleanup $latest)) {
    return [ordered]@{ ok = $false; message = @{ key = 'server.err.cleanFirst' } }
  }
  $set = Get-SynServerSettings
  $cfg = Get-SynConfig
  $job = $null
  if ($phase -eq 'scan' -or $phase -eq 'prepare') {
    if (-not $set.host) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.noHost' } } }
    $names = @()
    if ($phase -eq 'prepare') {
      foreach ($n in @(Get-SynProp $body 'projects' @())) {
        $s = ([string]$n).Trim()
        if (-not $s) { continue }
        if ($s -cnotmatch '^[^\\/:*?"<>|,]{1,120}$') { return [ordered]@{ ok = $false; message = @{ key = 'server.err.badProject' } } }
        $names += $s
      }
      if (-not $names.Count) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.noProjects' } } }
    }
    $srcId = 1
    $n = 0
    if ([int]::TryParse([string](Get-SynProp $body 'source' '1'), [ref]$n)) { $srcId = $n }
    $src = Get-SynServerSource $srcId
    if (-not $src) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.noSource' } } }
    # Upload to GitHub only when the person checked the box (closed by default). Never for a cloud source.
    # Compared with $true: [bool]'false' is $true in PowerShell.
    $push = ($phase -eq 'prepare') -and ((Get-SynProp $body 'push' $false) -eq $true) -and -not [bool]$src.cloud
    $approved = ''
    if ($push) {
      $approved = Get-SynApprovedPushList ([string](Get-SynProp $body 'scan' '')) ([string]$src.source)
      if (-not $approved) { return [ordered]@{ ok = $false; message = @{ key = 'server.push.noList' } } }
    }
    $job = [ordered]@{
      id = (New-SynJobId); phase = $phase; state = 'running'; step = 'start'; startedAt = (Get-SynNowIso)
      host = $set.host; codeRoot = $set.codeRoot; transferDir = $set.transferDir; sourceRoot = [string]$src.source
      source = [int]$src.id; targetRoot = [string]$src.target; cloud = [bool]$src.cloud; files = (-not [bool]$src.cloud)
      push = [bool]$push; projects = $names; pid = 0; error = ''; detail = ''
    }
  } else {
    # apply / cancel continue the job that is waiting for the person.
    $id = [string](Get-SynProp $body 'id' '')
    $s = Read-SynJob $id
    if (-not $s) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.noJob' } } }
    if (Test-SynJobRunning $s) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.busy' } } }
    # apply: after a good dry run, or again after a failed import (the importer never writes over a
    # file, so a second run only adds what is missing). cancel: whenever copies may be left.
    $st = [string]$s.state; $ph = [string]$s.phase
    $can = $false
    if ($phase -eq 'apply') { $can = (($ph -eq 'prepare' -and $st -eq 'ready') -or ($ph -eq 'apply' -and $st -eq 'failed')) }
    if ($phase -eq 'cancel') { $can = Test-SynJobNeedsCleanup $s }
    # verify: read-only check on the server of a move that ended, as often as the person wants.
    if ($phase -eq 'verify') { $can = ($st -eq 'done' -and (@('apply', 'verify', 'files') -contains $ph)) -or ($ph -eq 'verify' -and $st -eq 'failed') }
    # files: the files outside git again (after a problem, or after more work on this computer).
    if ($phase -eq 'files') { $can = ($s.files -eq $true) -and (($st -eq 'done' -and (@('apply', 'verify', 'files') -contains $ph)) -or ($ph -eq 'files' -and $st -eq 'failed')) }
    if (-not $can) { return [ordered]@{ ok = $false; message = @{ key = 'server.err.notReady' } } }
    $job = ConvertTo-SynJobTable $s
    $job['phase'] = $phase
    $job['state'] = 'running'
    $job['step'] = 'start'
    $job['error'] = ''
    $job['detail'] = ''
  }
  Write-SynJob $job
  if ($phase -eq 'prepare' -and $approved) {
    # Without this copy the worker uploads nothing (it says so).
    try { [System.IO.File]::Copy($approved, (Join-Path (Get-SynJobDir ([string]$job['id'])) 'push-approved.out'), $true) } catch { }
  }
  $worker = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\server-job.ps1'
  $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  try {
    $p = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $worker + '"'), '-JobId', [string]$job['id']) -WindowStyle Hidden -PassThru
    $job['pid'] = $p.Id
    Write-SynJob $job
  } catch {
    $job['state'] = 'failed'
    $job['error'] = 'server.err.start'
    $job['detail'] = $_.Exception.Message
    Write-SynJob $job
    return [ordered]@{ ok = $false; message = @{ key = 'server.err.start' }; detail = $_.Exception.Message }
  }
  return [ordered]@{ ok = $true; id = [string]$job['id'] }
}
