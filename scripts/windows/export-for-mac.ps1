# export-for-mac.ps1 - Synedria "Export Windows -> Import Mac".
# Packs every Claude Code conversation and the .env files of the projects of one computer,
# so that scripts/mac/import-from-windows.py can put them on another computer.
#
# ASCII only. Target: Windows PowerShell 5.1 (powershell.exe).
#
#   Dry run (default, it only reads and prints the report):
#     powershell -NoProfile -ExecutionPolicy Bypass -File scripts\windows\export-for-mac.ps1
#   Staging folder only (a look before packing, no archive):
#     ... -File scripts\windows\export-for-mac.ps1 -Execute -StagingOnly
#   The plan as JSON for the Synedria app (any mode): add -ManifestPath <new file>
#   A source root that a cloud drive keeps the same on the target (P:\Projects -> ~/pCloud Drive/Projects):
#     add -KeepNames (target folder = the same folder name, not the repository name) and -NoEnv
#     (the .env files are already there through the cloud drive: none is read or packed)
#   Real run (needs 7-Zip; 7-Zip itself asks for the password):
#     ... -File scripts\windows\export-for-mac.ps1 -Execute
#
# What it reads: directory listings and sizes, the first part of each transcript (to find the
# working folder), cwd/originCwd of each Claude Desktop record, git status of the projects.
# It never opens a .env in a dry run (name and size only) and it never prints the contents of one.
# It never changes, moves or deletes anything in the source folders: it only COPIES into its own
# staging folder. It has no password parameter: "-p" is given to 7-Zip with no value.
#
# Package layout (staging folder and archive): manifest.json, projects\<history folder>\...,
# desktop\<account>\<org>\local_<id>.json, env\<project>\<relative path>.
# Direction and roots are DATA in manifest.json. Nothing here is fixed except the defaults below.
#
# When no archive was made (an error, or Ctrl+C at the password prompt) the script takes its own
# staging folder away again, so that no copy in clear form stays in TEMP: see Clear-MigFailedStaging.
#
# Exit codes: 0 ok, 1 bad input, 2 a copy or hash check failed, 3 7-Zip missing, 4 7-Zip ended with an error
# (no archive was made). A run that is stopped with Ctrl+C never ends with 0 when it was started with
# "powershell -File": 2 while copying, 4 at the 7-Zip step, 1 before that.

param(
  [string]$SourceRoot = 'C:\dev',
  [string]$ProjectsRoot = (Join-Path $env:USERPROFILE '.claude\projects'),
  [string[]]$DesktopDir = @(),
  [string]$SourceHome = $env:USERPROFILE,
  [string]$SourceUser = $env:USERNAME,
  [string]$SourceComputer = $env:COMPUTERNAME,
  [ValidateSet('macos', 'linux', 'windows')][string]$TargetOs = 'macos',
  [string]$TargetUser = $env:USERNAME,
  [string]$TargetHome = ('/Users/' + $TargetUser),
  [string]$TargetRoot = ($TargetHome + '/dev'),
  [string]$OutDir = (Join-Path $env:USERPROFILE 'synedria-transfer'),
  [hashtable]$NameMap = @{},
  [string]$MapFile = '',
  [string[]]$Only = @(),
  [switch]$Execute,
  [switch]$StagingOnly,
  [string]$StagingDir = '',
  [string]$ReportPath = '',
  [string]$ManifestPath = '',
  [switch]$KeepNames,
  [switch]$NoEnv
)

$ErrorActionPreference = 'Stop'
$script:Inv = [System.Globalization.CultureInfo]::InvariantCulture
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)
$script:Warnings = New-Object System.Collections.Generic.List[string]
$script:Phase = 'input'
$script:MarkerName = '.synedria-staging'
$script:EnvSkipDirs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($n in @('node_modules', '.git', '.venv', 'venv', '__pycache__', 'dist', 'build', '.next', '.cache', 'target')) { [void]$script:EnvSkipDirs.Add($n) }
$script:CwdRegex = New-Object System.Text.RegularExpressions.Regex('"cwd":"((?:[^"\\]|\\.)*)"')
$script:Json = $null
try {
  Add-Type -AssemblyName System.Web.Extensions
  $script:Json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
  $script:Json.MaxJsonLength = [int]::MaxValue
  $script:Json.RecursionLimit = 512
} catch { $script:Json = $null }

# ---------- small helpers ----------

# Every planned end of the script goes through Exit-Mig. $script:ExitCode stays -1 only when the
# run is stopped from outside (Ctrl+C): the "finally" at the end of the file looks at it.
$script:ExitCode = -1
$script:StagingSettled = $false

function Exit-Mig([int]$code) {
  $script:ExitCode = $code
  exit $code
}

function Stop-Mig([int]$code, [string]$msg) {
  Write-Host ('ERROR: ' + $msg) -ForegroundColor Red
  Exit-Mig $code
}

function Add-MigWarning([string]$s) { if (-not $script:Warnings.Contains($s)) { $script:Warnings.Add($s) } }

# \\?\ lets the .NET file functions work with paths longer than 260 characters.
function Get-MigLongPath([string]$p) {
  if (-not $p) { return $p }
  if ($p.StartsWith('\\?\')) { return $p }
  if ($p.StartsWith('\\')) { return '\\?\UNC\' + $p.Substring(2) }
  return '\\?\' + $p
}

# A relative path is taken from the PowerShell location (the folder that the prompt shows after "cd").
# [System.IO.Path]::GetFullPath alone takes it from the folder of the process, and that one stays
# where the window was opened.
function Get-MigFullPath([string]$p) {
  $q = $p
  if ($q) {
    $here = ''
    try { $here = [string](Get-Location -PSProvider FileSystem).ProviderPath } catch { $here = '' }
    if ($here) {
      if (-not [System.IO.Path]::IsPathRooted($q)) { $q = $here.TrimEnd('\') + '\' + $q }
      elseif ($q -match '^[\\/]([^\\/]|$)') { $q = [System.IO.Path]::GetPathRoot($here).TrimEnd('\') + $q }
    }
  }
  $f = [System.IO.Path]::GetFullPath($q)
  if ($f.Length -gt 3) { $f = $f.TrimEnd('\') }
  return $f
}

function Join-MigPath([string]$a, [string]$b) {
  if (-not $b) { return $a }
  return $a.TrimEnd('\') + '\' + $b.TrimStart('\')
}

function Test-MigDir([string]$p) { return [System.IO.Directory]::Exists((Get-MigLongPath $p)) }
function Test-MigFile([string]$p) { return [System.IO.File]::Exists((Get-MigLongPath $p)) }

# Folder name rule of Claude Code on every system: each character that is not A-Z, a-z, 0-9 becomes "-".
function Get-MigEnc([string]$path) {
  if (-not $path) { return '' }
  return [System.Text.RegularExpressions.Regex]::Replace($path, '[^A-Za-z0-9]', '-')
}

# True when $path is $root or is inside it (Windows paths: compare without case).
function Test-MigUnder([string]$path, [string]$root) {
  if (-not $path -or -not $root) { return $false }
  $r = $root.TrimEnd('\')
  if ($path.Length -eq $r.Length) { return [string]::Equals($path, $r, [System.StringComparison]::OrdinalIgnoreCase) }
  if ($path.Length -lt $r.Length + 1) { return $false }
  return $path.StartsWith($r + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Format-MigMb([int64]$bytes) { return [string]::Format($script:Inv, '{0:0.0}', ($bytes / 1048576.0)) }

function ConvertFrom-MigJsonString([string]$s) {
  if ($s.IndexOf('\') -lt 0) { return $s }
  $sb = New-Object System.Text.StringBuilder
  $i = 0
  while ($i -lt $s.Length) {
    $c = $s[$i]
    if ($c -ne [char]92 -or ($i + 1) -ge $s.Length) { [void]$sb.Append($c); $i++; continue }
    $d = $s[$i + 1]
    if ($d -ceq [char]'n') { [void]$sb.Append([char]10) }
    elseif ($d -ceq [char]'r') { [void]$sb.Append([char]13) }
    elseif ($d -ceq [char]'t') { [void]$sb.Append([char]9) }
    elseif ($d -ceq [char]'b') { [void]$sb.Append([char]8) }
    elseif ($d -ceq [char]'f') { [void]$sb.Append([char]12) }
    elseif ($d -ceq [char]'u' -and ($i + 6) -le $s.Length) {
      try { [void]$sb.Append([char][System.Convert]::ToInt32($s.Substring($i + 2, 4), 16)) } catch { [void]$sb.Append('?') }
      $i += 4
    }
    else { [void]$sb.Append($d) }
    $i += 2
  }
  return $sb.ToString()
}

function Open-MigRead([string]$path) {
  return (New-Object System.IO.FileStream((Get-MigLongPath $path), [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'ReadWrite, Delete')))
}

function Read-MigText([string]$path) {
  $fs = Open-MigRead $path
  try {
    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true)
    return $sr.ReadToEnd()
  } finally { $fs.Close() }
}

function ConvertTo-MigHex([byte[]]$bytes) { return ([System.BitConverter]::ToString($bytes)).Replace('-', '').ToLowerInvariant() }

function Get-MigFileSha256([string]$path) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $fs = Open-MigRead $path
  try { return (ConvertTo-MigHex $sha.ComputeHash([System.IO.Stream]$fs)) } finally { $fs.Close(); $sha.Dispose() }
}

# Names of the folders directly inside $dir.
function Get-MigChildDirNames([string]$dir) {
  $names = New-Object System.Collections.Generic.List[string]
  $di = New-Object System.IO.DirectoryInfo((Get-MigLongPath $dir))
  foreach ($it in $di.GetDirectories()) { $names.Add($it.Name) }
  return , $names
}

# Every file under $root. Folders that are links (reparse points) are not followed.
# $envOnly: only .env files, and the folders that never hold a real one are skipped.
function Get-MigFiles([string]$root, [bool]$envOnly) {
  $out = New-Object System.Collections.Generic.List[object]
  $stack = New-Object System.Collections.Generic.Stack[object]
  $stack.Push(@($root, '', ''))
  while ($stack.Count -gt 0) {
    $cur = $stack.Pop()
    $items = $null
    try { $items = (New-Object System.IO.DirectoryInfo((Get-MigLongPath ([string]$cur[0])))).GetFileSystemInfos() }
    catch { Add-MigWarning ('A folder could not be read and was skipped: ' + [string]$cur[0]); continue }
    foreach ($it in $items) {
      $name = [string]$it.Name
      $rel = $name
      if ($cur[1]) { $rel = [string]$cur[1] + '/' + $name }
      $isDir = (($it.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0)
      if ($isDir) {
        if (($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if ($envOnly) {
          if ($script:EnvSkipDirs.Contains($name)) { continue }
          if (($name -ieq 'worktrees') -and ([string]$cur[2] -ieq '.claude')) { continue }
        }
        $stack.Push(@((Join-MigPath ([string]$cur[0]) $name), $rel, $name))
      } else {
        if ($envOnly -and -not (Test-MigEnvName $name)) { continue }
        $out.Add([pscustomobject]@{ rel = $rel; full = (Join-MigPath ([string]$cur[0]) $name); bytes = [int64]$it.Length; time = $it.LastWriteTimeUtc })
      }
    }
  }
  return , $out
}

# ".env" or ".env.<something>", but never the template ".env.example".
function Test-MigEnvName([string]$name) {
  $n = $name.ToLowerInvariant()
  if ($n -eq '.env') { return $true }
  if ($n.StartsWith('.env.') -and $n.Length -gt 5 -and $n -ne '.env.example') { return $true }
  return $false
}

# Collects the values of "cwd":"..." from the first part of a transcript into $set.
# It reads about 2 MB; it reads on (up to 64 MB) only while no value gives the folder name $wantEnc.
function Read-MigCwdValues([string]$file, [string]$wantEnc, $set) {
  $soft = 2097152
  $hard = 67108864
  $found = $false
  $seenRaw = New-Object 'System.Collections.Generic.HashSet[string]'
  $fs = $null
  try { $fs = Open-MigRead $file } catch { Add-MigWarning ('A transcript could not be opened for the cwd scan: ' + $file); return }
  try {
    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true, 65536)
    $buf = New-Object char[] 1048576
    $carry = ''
    $read = 0
    while ($true) {
      $n = $sr.Read($buf, 0, $buf.Length)
      if ($n -le 0) { break }
      $read += $n
      $text = $carry + [System.String]::new($buf, 0, $n)
      foreach ($m in $script:CwdRegex.Matches($text)) {
        $raw = $m.Groups[1].Value
        if (-not $raw) { continue }
        if (-not $seenRaw.Add($raw)) { continue }
        $v = ConvertFrom-MigJsonString $raw
        [void]$set.Add($v)
        if ($wantEnc -and [string]::Equals((Get-MigEnc $v), $wantEnc, [System.StringComparison]::OrdinalIgnoreCase)) { $found = $true }
      }
      if ($text.Length -gt 4096) { $carry = $text.Substring($text.Length - 4096) } else { $carry = $text }
      if ($read -ge $hard) { break }
      if ($read -ge $soft -and ($found -or -not $wantEnc)) { break }
    }
  } finally { $fs.Close() }
}

# ---------- git (read only) ----------

$script:GitExe = ''
$gitCmd = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($gitCmd) { $script:GitExe = [string]$gitCmd.Source }

# In Windows PowerShell 5.1 "exe 2>$null" throws when $ErrorActionPreference is Stop and the
# program writes to stderr, so the preference is lowered for the call.
function Invoke-MigGit([string]$repo, [string[]]$argList) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $out = @()
  $code = -1
  try {
    $all = @('-C', $repo, '--no-optional-locks') + $argList
    $out = @(& $script:GitExe @all 2>$null)
    $code = $LASTEXITCODE
  } catch { $out = @(); $code = -1 }
  finally { $ErrorActionPreference = $old }
  $lines = New-Object System.Collections.Generic.List[string]
  foreach ($l in $out) { $lines.Add([string]$l) }
  return [pscustomobject]@{ code = $code; lines = $lines }
}

# origin from .git\config, for a computer with no git on PATH.
function Read-MigOriginFromConfig([string]$path) {
  $cfg = Join-MigPath $path '.git\config'
  if (-not (Test-MigFile $cfg)) { return '' }
  $inOrigin = $false
  foreach ($line in ((Read-MigText $cfg) -split "`r?`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('[')) { $inOrigin = ($t -match '^\[remote\s+"origin"\]$'); continue }
    if ($inOrigin -and $t -match '^url\s*=\s*(.+)$') { return $Matches[1].Trim() }
  }
  return ''
}

# A remote URL can hold a user name with a password or a token (https://user:token@host/...).
# Nothing of that may reach the screen, the report or the manifest, so the part before "@" is cut
# off before the value is stored anywhere. The form git@host:owner/repo holds no secret and stays.
# An ssh:// URL keeps its user name (ssh needs it) and loses only a password part.
function Remove-MigOriginSecret([string]$origin) {
  if (-not $origin) { return '' }
  $u = $origin.Trim()
  $m = [regex]::Match($u, '^([A-Za-z][A-Za-z0-9+.\-]*)://([^/?#]*)@')
  if (-not $m.Success) { return $u }
  $keep = ''
  if ($m.Groups[1].Value -match '(?i)ssh') {
    $keep = ($m.Groups[2].Value -split ':')[0]
    if ($keep -and $keep.IndexOf('@') -lt 0) { $keep += '@' } else { $keep = '' }
  }
  return $m.Groups[1].Value + '://' + $keep + $u.Substring($m.Length)
}

# The folders of the linked worktrees of a repository (git worktree add). They are read from
# .git\worktrees\<name>\gitdir, so the answer does not depend on how git prints a path.
function Get-MigWorktreeDirs([string]$path) {
  $out = New-Object System.Collections.Generic.List[string]
  $wtRoot = Join-MigPath $path '.git\worktrees'
  if (-not (Test-MigDir $wtRoot)) { return , $out }
  $names = $null
  try { $names = Get-MigChildDirNames $wtRoot } catch { return , $out }
  foreach ($n in $names) {
    $admin = Join-MigPath $wtRoot $n
    $gd = Join-MigPath $admin 'gitdir'
    if (-not (Test-MigFile $gd)) { continue }
    $t = ''
    try { $t = (Read-MigText $gd).Trim() } catch { continue }
    if (-not $t) { continue }
    $t = $t.Replace('/', '\')
    try {
      if (-not [System.IO.Path]::IsPathRooted($t)) { $t = [System.IO.Path]::GetFullPath((Join-MigPath $admin $t)) }
    } catch { continue }
    $t = $t.TrimEnd('\')
    if ($t.EndsWith('\.git', [System.StringComparison]::OrdinalIgnoreCase)) { $t = $t.Substring(0, $t.Length - 5) }
    if ((Test-MigDir $t) -and -not $out.Contains($t)) { $out.Add($t) }
  }
  return , $out
}

# dirty / ahead: -1 means "git could not tell".
# ahead   = commits of ANY local branch (and of HEAD) that are on no remote branch. The branches of
#           the worktrees are local branches too, so work that was never pushed from them is counted.
# dirty   = changed files of the project folder plus the changed files of its worktree folders.
# wtDirty = the part of dirty that is in the worktree folders. stashes = entries of "git stash list".
function Get-MigGitInfo([string]$path) {
  $r = [ordered]@{ git = $false; origin = ''; dirty = 0; ahead = 0; note = ''; wtDirty = 0; stashes = 0 }
  if (-not ((Test-MigDir (Join-MigPath $path '.git')) -or (Test-MigFile (Join-MigPath $path '.git')))) { return $r }
  $r.git = $true
  if (-not $script:GitExe) {
    $r.origin = Remove-MigOriginSecret (Read-MigOriginFromConfig $path)
    $r.dirty = -1; $r.ahead = -1; $r.note = 'git is not on PATH'
    return $r
  }
  $origin = ''
  $o = Invoke-MigGit $path @('config', '--get', 'remote.origin.url')
  if ($o.code -eq 0 -and $o.lines.Count -gt 0) { $origin = $o.lines[0].Trim() }
  # git can refuse the whole repository (the folder belongs to another account); the address is
  # still in .git\config, and the target name depends on it.
  if (-not $origin) { $origin = Read-MigOriginFromConfig $path }
  $r.origin = Remove-MigOriginSecret $origin
  $g = Invoke-MigGit $path @('rev-parse', '--git-dir')
  if ($g.code -ne 0) {
    $r.dirty = -1; $r.ahead = -1; $r.note = 'git could not read this repository'
    return $r
  }
  $s = Invoke-MigGit $path @('status', '--porcelain')
  if ($s.code -eq 0) {
    $n = 0
    foreach ($l in $s.lines) { if ($l.Trim()) { $n++ } }
    $r.dirty = $n
  } else { $r.dirty = -1; $r.note = 'git status failed' }
  foreach ($wt in (Get-MigWorktreeDirs $path)) {
    $ws = Invoke-MigGit $wt @('status', '--porcelain')
    if ($ws.code -ne 0) {
      Add-MigWarning ('git status failed in a worktree folder; its changed files are not counted: ' + $wt)
      continue
    }
    foreach ($l in $ws.lines) { if ($l.Trim()) { $r.wtDirty++ } }
  }
  if ($r.dirty -ge 0) { $r.dirty += $r.wtDirty }
  $h = Invoke-MigGit $path @('rev-parse', '--verify', '-q', 'HEAD')
  $revArgs = @('rev-list', '--count', 'HEAD', '--branches', '--not', '--remotes')
  if ($h.code -ne 0) {
    # No commit on the branch that is checked out; other local branches can still hold commits.
    $revArgs = @('rev-list', '--count', '--branches', '--not', '--remotes')
    if (-not $r.note) { $r.note = 'no commit yet' }
  }
  $c = Invoke-MigGit $path $revArgs
  $val = 0
  if ($c.code -eq 0 -and $c.lines.Count -gt 0 -and [int]::TryParse($c.lines[0].Trim(), [ref]$val)) { $r.ahead = $val }
  elseif ($h.code -ne 0) { $r.ahead = 0 }
  else { $r.ahead = -1; if (-not $r.note) { $r.note = 'git rev-list failed' } }
  $st = Invoke-MigGit $path @('stash', 'list')
  if ($st.code -eq 0) { foreach ($l in $st.lines) { if ($l.Trim()) { $r.stashes++ } } }
  return $r
}

# "2 commits not pushed, 3 changed files (1 of them in worktree folders), 1 stashes"
function Get-MigLocalWorkText($gi) {
  $a = '?'
  $d = '?'
  if ($gi.ahead -ge 0) { $a = [string]$gi.ahead }
  if ($gi.dirty -ge 0) { $d = [string]$gi.dirty }
  $t = $a + ' commits not pushed, ' + $d + ' changed files'
  if ($gi.wtDirty -gt 0) { $t += ' (' + [string]$gi.wtDirty + ' of them in worktree folders)' }
  if ($gi.stashes -gt 0) { $t += ', ' + [string]$gi.stashes + ' stashes' }
  return $t
}

# Last part of the origin URL without ".git" (https and ssh forms).
function Get-MigRepoName([string]$origin) {
  if (-not $origin) { return '' }
  $u = $origin.Trim().TrimEnd('/', '\')
  if ($u.EndsWith('.git', [System.StringComparison]::OrdinalIgnoreCase)) { $u = $u.Substring(0, $u.Length - 4) }
  $parts = $u -split '[/:\\]'
  return [string]$parts[$parts.Length - 1]
}

function Test-MigTargetName([string]$n) {
  if (-not $n) { return $false }
  if ($n -eq '.' -or $n -eq '..') { return $false }
  if ($n -match '[\\/:*?"<>|]') { return $false }
  if ($n -ne $n.Trim()) { return $false }
  return $true
}

# ---------- target paths ----------

$script:TargetStyle = 'posix'
if ($TargetOs -eq 'windows') { $script:TargetStyle = 'windows' }
$script:TargetSep = '/'
if ($script:TargetStyle -eq 'windows') { $script:TargetSep = '\' }

function Join-MigTarget([string]$base, [string]$rest) {
  if (-not $rest) { return $base }
  $r = $rest.Trim('\', '/')
  if ($script:TargetSep -eq '/') { $r = $r.Replace('\', '/') } else { $r = $r.Replace('/', '\') }
  if ($base.EndsWith($script:TargetSep)) { return $base + $r }
  return $base + $script:TargetSep + $r
}

# The Git Bash spelling of a Windows path: C:\dev\myapp -> /c/dev/myapp.
function Get-MigGitBashForm([string]$p) {
  if ($p -match '^([A-Za-z]):\\(.*)$') { return '/' + $Matches[1].ToLowerInvariant() + '/' + $Matches[2].Replace('\', '/') }
  if ($p -match '^([A-Za-z]):$') { return '/' + $Matches[1].ToLowerInvariant() }
  return ''
}

# True when the importer will find a row for this value (three spellings of every "from").
function Test-MigMapped([string]$value, $spellings) {
  foreach ($s in $spellings) {
    if ($value.Length -lt $s.Length) { continue }
    if (-not $value.StartsWith($s, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
    if ($value.Length -eq $s.Length) { return $true }
    $next = $value[$s.Length]
    if ($next -eq [char]92 -or $next -eq [char]47) { return $true }
  }
  return $false
}

# ---------- JSON writer (UTF-8, LF, key order kept) ----------

function ConvertTo-MigJsonString([string]$s) {
  if ($s -notmatch '["\\\x00-\x1f]') { return '"' + $s + '"' }
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append('"')
  foreach ($ch in $s.ToCharArray()) {
    $c = [int]$ch
    if ($c -eq 34) { [void]$sb.Append('\"') }
    elseif ($c -eq 92) { [void]$sb.Append('\\') }
    elseif ($c -eq 10) { [void]$sb.Append('\n') }
    elseif ($c -eq 13) { [void]$sb.Append('\r') }
    elseif ($c -eq 9) { [void]$sb.Append('\t') }
    elseif ($c -lt 32) { [void]$sb.Append('\u' + $c.ToString('x4')) }
    else { [void]$sb.Append($ch) }
  }
  [void]$sb.Append('"')
  return $sb.ToString()
}

function Test-MigJsonScalar($v) {
  if ($null -eq $v) { return $true }
  return (($v -is [string]) -or ($v -is [bool]) -or ($v -is [int]) -or ($v -is [long]) -or ($v -is [double]))
}

function Add-MigJson($sb, $v, [string]$ind) {
  if ($null -eq $v) { [void]$sb.Append('null'); return }
  if ($v -is [bool]) { if ($v) { [void]$sb.Append('true') } else { [void]$sb.Append('false') }; return }
  if ($v -is [string]) { [void]$sb.Append((ConvertTo-MigJsonString $v)); return }
  if (($v -is [int]) -or ($v -is [long])) { [void]$sb.Append(([int64]$v).ToString($script:Inv)); return }
  if ($v -is [double]) { [void]$sb.Append(([double]$v).ToString('R', $script:Inv)); return }
  if ($v -is [System.Collections.IDictionary]) {
    if ($v.Count -eq 0) { [void]$sb.Append('{}'); return }
    $inline = $true
    foreach ($e in $v.GetEnumerator()) { if (-not (Test-MigJsonScalar $e.Value)) { $inline = $false; break } }
    $first = $true
    if ($inline) {
      [void]$sb.Append('{ ')
      foreach ($e in $v.GetEnumerator()) {
        if (-not $first) { [void]$sb.Append(', ') }
        $first = $false
        [void]$sb.Append((ConvertTo-MigJsonString ([string]$e.Key)))
        [void]$sb.Append(': ')
        Add-MigJson $sb $e.Value ''
      }
      [void]$sb.Append(' }')
      return
    }
    [void]$sb.Append("{`n")
    foreach ($e in $v.GetEnumerator()) {
      if (-not $first) { [void]$sb.Append(",`n") }
      $first = $false
      [void]$sb.Append($ind + '  ')
      [void]$sb.Append((ConvertTo-MigJsonString ([string]$e.Key)))
      [void]$sb.Append(': ')
      Add-MigJson $sb $e.Value ($ind + '  ')
    }
    [void]$sb.Append("`n" + $ind + '}')
    return
  }
  if ($v -is [System.Collections.IEnumerable]) {
    $first = $true
    $any = $false
    foreach ($item in $v) {
      if ($first) { [void]$sb.Append("[`n") } else { [void]$sb.Append(",`n") }
      $first = $false
      $any = $true
      [void]$sb.Append($ind + '  ')
      Add-MigJson $sb $item ($ind + '  ')
    }
    if ($any) { [void]$sb.Append("`n" + $ind + ']') } else { [void]$sb.Append('[]') }
    return
  }
  [void]$sb.Append((ConvertTo-MigJsonString ([string]$v)))
}

# ---------- 7-Zip ----------

# SYNEDRIA_7Z_PATH (tests): only that path is looked at.
function Find-Mig7z {
  if ($env:SYNEDRIA_7Z_PATH) {
    # Full path: the program is started later from inside the staging folder.
    $given = ''
    try { $given = Get-MigFullPath ([string]$env:SYNEDRIA_7Z_PATH) } catch { $given = '' }
    if ($given -and (Test-MigFile $given)) { return $given }
    return ''
  }
  $c = Get-Command '7z.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { return [string]$c.Source }
  foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432)) {
    if (-not $base) { continue }
    $p = Join-MigPath $base '7-Zip\7z.exe'
    if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
  }
  return ''
}

# ---------- Claude Desktop records ----------

function Get-MigDesktopRoots {
  $roots = New-Object System.Collections.Generic.List[string]
  $cands = New-Object System.Collections.Generic.List[string]
  if ($DesktopDir -and $DesktopDir.Count -gt 0) {
    foreach ($d in $DesktopDir) {
      if (-not $d) { continue }
      $full = Get-MigFullPath $d
      $sub = Join-MigPath $full 'claude-code-sessions'
      if (Test-MigDir $sub) { $cands.Add($sub) } else { $cands.Add($full) }
    }
  } else {
    if ($env:LOCALAPPDATA) {
      foreach ($pattern in @(
          (Join-MigPath $env:LOCALAPPDATA 'Claude-Data\claude_*'),
          (Join-MigPath $env:LOCALAPPDATA 'Packages\Claude_*\LocalCache\Roaming\Claude'))) {
        foreach ($d in @(Get-Item -Path $pattern -ErrorAction SilentlyContinue)) {
          if ($d.PSIsContainer) { $cands.Add((Join-MigPath $d.FullName 'claude-code-sessions')) }
        }
      }
    }
    if ($env:APPDATA) { $cands.Add((Join-MigPath $env:APPDATA 'Claude\claude-code-sessions')) }
  }
  foreach ($c in $cands) { if ((Test-MigDir $c) -and -not $roots.Contains($c)) { $roots.Add($c) } }
  return , $roots
}

# Top-level originCwd (or cwd when it is empty) of one record. The record is one big line of JSON.
function Read-MigRecordCwd([string]$file) {
  $txt = ''
  try { $txt = Read-MigText $file } catch { return $null }
  $o = $null
  if ($script:Json) { try { $o = $script:Json.DeserializeObject($txt) } catch { $o = $null } }
  $origin = ''
  $cwd = ''
  if ($o -is [System.Collections.IDictionary]) {
    if ($o.ContainsKey('originCwd') -and ($o['originCwd'] -is [string])) { $origin = [string]$o['originCwd'] }
    if ($o.ContainsKey('cwd') -and ($o['cwd'] -is [string])) { $cwd = [string]$o['cwd'] }
  } else {
    # Not parsed: take the first "originCwd" and the first "cwd" of the text.
    $m = [regex]::Match($txt, '"originCwd":\s*"((?:[^"\\]|\\.)*)"')
    if ($m.Success) { $origin = ConvertFrom-MigJsonString $m.Groups[1].Value }
    $m = [regex]::Match($txt, '"cwd":\s*"((?:[^"\\]|\\.)*)"')
    if ($m.Success) { $cwd = ConvertFrom-MigJsonString $m.Groups[1].Value }
    Add-MigWarning ('A Desktop record could not be parsed as JSON; its folder was read from the text: ' + [System.IO.Path]::GetFileName($file))
  }
  if ($origin) { return $origin }
  return $cwd
}

# ---------- copy with a hash ----------

# One read of the source gives the copy and the SHA-256 of what was read.
function Copy-MigFile([string]$src, [string]$dst, $buf) {
  $dir = $dst.Substring(0, $dst.LastIndexOf('\'))
  [void][System.IO.Directory]::CreateDirectory((Get-MigLongPath $dir))
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $total = [int64]0
  $in = Open-MigRead $src
  try {
    $out = New-Object System.IO.FileStream((Get-MigLongPath $dst), [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
      while ($true) {
        $n = $in.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        $out.Write($buf, 0, $n)
        [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
        $total += $n
      }
      [void]$sha.TransformFinalBlock($buf, 0, 0)
    } finally { $out.Close() }
  } finally { $in.Close() }
  $hex = ConvertTo-MigHex $sha.Hash
  $sha.Dispose()
  return [pscustomobject]@{ sha256 = $hex; bytes = $total }
}

# ---------- the staging folder ----------

# The staging folder is this script's own when it holds the marker file of THIS run and it is
# under TEMP or was created by this run. Only such a folder is ever removed.
function Test-MigOwnStaging([string]$dir, [string]$token, [bool]$created, [string]$temp) {
  if (-not $dir -or -not $token) { return $false }
  $mf = Join-MigPath $dir $script:MarkerName
  $ok = $false
  try { $ok = ((Test-MigFile $mf) -and ((Read-MigText $mf) -eq $token)) } catch { $ok = $false }
  if (-not $ok) { return $false }
  $underTemp = $false
  if ($temp -and (Test-MigUnder $dir $temp) -and -not [string]::Equals($dir, $temp, [System.StringComparison]::OrdinalIgnoreCase)) { $underTemp = $true }
  return ($underTemp -or $created)
}

# True when $path lies inside a folder that holds the marker file of this run. It looks at what is
# really on the disk, so it also sees a staging folder that is reached through a link or under
# another spelling of its path.
function Test-MigInMarkedFolder([string]$path, [string]$token) {
  if (-not $path -or -not $token) { return $false }
  $d = $path
  for ($i = 0; $i -lt 128; $i++) {
    $cut = $d.LastIndexOf('\')
    if ($cut -lt 2) { break }
    $d = $d.Substring(0, $cut)
    $mf = Join-MigPath $d $script:MarkerName
    if (-not (Test-MigFile $mf)) { continue }
    $same = $false
    try { $same = ((Read-MigText $mf) -eq $token) } catch { $same = $false }
    if ($same) { return $true }
  }
  return $false
}

# Removes a folder with everything in it. A program that was just stopped can hold a file for a
# moment, so it tries a few times. True when the folder is gone.
function Remove-MigTree([string]$dir) {
  for ($i = 0; $i -lt 6; $i++) {
    try { [System.IO.Directory]::Delete((Get-MigLongPath $dir), $true) } catch { }
    if (-not (Test-MigDir $dir)) { return $true }
    [System.Threading.Thread]::Sleep(300)
  }
  return $false
}

# No archive was made (a copy failed, 7-Zip failed, or the run was stopped). The staging folder
# holds the conversations and the .env files in clear form, so it must not stay behind unseen:
#   'removed'     the script's own folder at the default place (a new folder under TEMP) is removed;
#   'left-no-env' the script's own folder that was given with -StagingDir stays for a look, but the
#                 copies of the .env files are taken out of it;
#   'left'        a folder that is not the script's own (or that could not be cleaned) is left as it is.
# The caller prints the line of Get-MigStagingLine, so the person always learns where copies are.
function Clear-MigFailedStaging([string]$dir, [string]$token, [bool]$created, [bool]$auto, [string]$temp) {
  if (-not $dir -or -not (Test-MigDir $dir)) { return 'none' }
  if (-not (Test-MigOwnStaging $dir $token $created $temp)) { return 'left' }
  if ($auto -and (Remove-MigTree $dir)) { return 'removed' }
  $envDir = Join-MigPath $dir 'env'
  if (-not (Test-MigDir $envDir)) { return 'left-no-env' }
  if (Remove-MigTree $envDir) { return 'left-no-env' }
  return 'left'
}

function Get-MigStagingLine([string]$state, [string]$dir) {
  if ($state -eq 'removed') { return 'The staging folder was removed, no copy is left in it: ' + $dir }
  if ($state -eq 'left-no-env') { return 'The staging folder is left WITHOUT the copies of the .env files (it is not a full package): ' + $dir + '   It holds copies of the conversations in clear form: remove it yourself.' }
  if ($state -eq 'left') { return 'The staging folder is left as it is: ' + $dir + '   It holds copies of the conversations and of the .env files in clear form: remove it yourself.' }
  return ''
}

# Staging folders of earlier runs that were killed before they could clean up: folders
# TEMP\synedria-export-* that still hold the marker file. They are only listed, never removed here.
function Get-MigOldStaging([string]$temp, [string]$current) {
  $out = New-Object System.Collections.Generic.List[string]
  if (-not $temp -or -not (Test-MigDir $temp)) { return , $out }
  $dirs = @()
  try { $dirs = (New-Object System.IO.DirectoryInfo((Get-MigLongPath $temp))).GetDirectories('synedria-export-*') } catch { $dirs = @() }
  foreach ($d in $dirs) {
    $full = Join-MigPath $temp $d.Name
    if ($current -and [string]::Equals($full, $current, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
    if (Test-MigFile (Join-MigPath $full $script:MarkerName)) { $out.Add($full) }
  }
  return , $out
}

# True when this PowerShell process was started only to run this script ("powershell -File <this script>").
# Only then may the script end the process itself (see the "finally" at the end of the file).
function Test-MigOwnProcess {
  try {
    $a = [System.Environment]::GetCommandLineArgs()
    $me = [System.IO.Path]::GetFileName($PSCommandPath)
    for ($i = 1; $i -lt ($a.Length - 1); $i++) {
      if ($a[$i] -match '^[-/]f(i(le?)?)?$') {
        return [string]::Equals([System.IO.Path]::GetFileName(([string]$a[$i + 1]).Trim('"')), $me, [System.StringComparison]::OrdinalIgnoreCase)
      }
    }
  } catch { }
  return $false
}

# =====================================================================
# 1. Input
# =====================================================================

$now = Get-Date
$createdAt = $now.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $script:Inv)
$stamp = $now.ToString('yyyyMMdd-HHmmss', $script:Inv)

if (-not $SourceRoot) { Stop-Mig 1 'SourceRoot is empty.' }
try { $SourceRoot = Get-MigFullPath $SourceRoot } catch { Stop-Mig 1 ('SourceRoot is not a valid path: ' + $SourceRoot) }
if (-not (Test-MigDir $SourceRoot)) { Stop-Mig 1 ('The source root does not exist: ' + $SourceRoot) }
if (-not $ProjectsRoot) { Stop-Mig 1 'ProjectsRoot is empty.' }
try { $ProjectsRoot = Get-MigFullPath $ProjectsRoot } catch { Stop-Mig 1 ('ProjectsRoot is not a valid path: ' + $ProjectsRoot) }
if (-not (Test-MigDir $ProjectsRoot)) { Stop-Mig 1 ('The history folder of Claude Code does not exist: ' + $ProjectsRoot) }
if ($SourceHome) { try { $SourceHome = Get-MigFullPath $SourceHome } catch { Stop-Mig 1 ('SourceHome is not a valid path: ' + $SourceHome) } }
if (-not $TargetHome -or -not $TargetRoot) { Stop-Mig 1 'TargetHome and TargetRoot must not be empty.' }
if ($TargetHome.Length -gt 1) { $TargetHome = $TargetHome.TrimEnd('/', '\') }
if ($TargetRoot.Length -gt 1) { $TargetRoot = $TargetRoot.TrimEnd('/', '\') }
if ($script:TargetStyle -eq 'posix' -and (-not $TargetHome.StartsWith('/') -or -not $TargetRoot.StartsWith('/'))) {
  Stop-Mig 1 'TargetHome and TargetRoot must be absolute paths that start with "/".'
}

# -Only a,b arrives as one string when the script is started with "powershell -File".
$onlyNames = New-Object System.Collections.Generic.List[string]
foreach ($o in $Only) { foreach ($part in ([string]$o -split ',')) { if ($part.Trim()) { $onlyNames.Add($part.Trim()) } } }

# Target names given by the person: -MapFile first, -NameMap wins.
$nameOverride = @{}
if ($MapFile) {
  # One full path for the check and for the read (a relative path counts from the PowerShell location).
  try { $MapFile = Get-MigFullPath $MapFile } catch { Stop-Mig 1 ('MapFile is not a valid path: ' + $MapFile) }
  if (-not (Test-MigFile $MapFile)) { Stop-Mig 1 ('The map file does not exist: ' + $MapFile) }
  $mapText = ''
  try { $mapText = Read-MigText $MapFile } catch { Stop-Mig 1 ('The map file could not be read: ' + $MapFile) }
  try {
    $mapObj = $mapText | ConvertFrom-Json
    foreach ($p in $mapObj.PSObject.Properties) { $nameOverride[[string]$p.Name] = [string]$p.Value }
  } catch { Stop-Mig 1 ('The map file is not a JSON object of "Windows name": "target name": ' + $MapFile) }
}
foreach ($k in $NameMap.Keys) { $nameOverride[[string]$k] = [string]$NameMap[$k] }
foreach ($k in @($nameOverride.Keys)) {
  if (-not (Test-MigTargetName ([string]$nameOverride[$k]))) { Stop-Mig 1 ('Not a valid target folder name for ' + $k + ': "' + [string]$nameOverride[$k] + '"') }
}

# -ManifestPath: the plan as JSON (the same object as manifest.json), also in a dry run. The Synedria
# app reads it to show the projects; in a dry run the files have no sha256 yet.
if ($ManifestPath) {
  try { $ManifestPath = Get-MigFullPath $ManifestPath } catch { Stop-Mig 1 ('ManifestPath is not a valid path: ' + $ManifestPath) }
  $mp = Split-Path -Parent $ManifestPath
  if (-not $mp -or -not (Test-MigDir $mp)) { Stop-Mig 1 ('The folder of the manifest file does not exist: ' + $mp) }
  if (Test-MigDir $ManifestPath) { Stop-Mig 1 ('ManifestPath is a folder, it must be a file: ' + $ManifestPath) }
}

if ($ReportPath) {
  try { $ReportPath = Get-MigFullPath $ReportPath } catch { Stop-Mig 1 ('ReportPath is not a valid path: ' + $ReportPath) }
  $rp = Split-Path -Parent $ReportPath
  if (-not $rp -or -not (Test-MigDir $rp)) { Stop-Mig 1 ('The folder of the report file does not exist: ' + $rp) }
  if (Test-MigDir $ReportPath) { Stop-Mig 1 ('ReportPath is a folder, it must be a file: ' + $ReportPath) }
}

$sevenZip = Find-Mig7z

# The 7-Zip check comes before anything is copied.
if ($Execute -and -not $StagingOnly -and -not $sevenZip) {
  Write-Host 'ERROR: 7-Zip is not installed. Install it and run again:  winget install --id 7zip.7zip -e' -ForegroundColor Red
  Exit-Mig 3
}

$archivePath = ''
if ($Execute -and -not $StagingOnly) {
  if (-not $OutDir) { Stop-Mig 1 'OutDir is empty.' }
  try { $OutDir = Get-MigFullPath $OutDir } catch { Stop-Mig 1 ('OutDir is not a valid path: ' + $OutDir) }
  $outRoot = [System.IO.Path]::GetPathRoot($OutDir)
  if (-not $outRoot -or -not (Test-MigDir $outRoot)) { Stop-Mig 1 ('The drive of the output folder is not there: ' + $OutDir) }
  if ((Test-MigUnder $OutDir $SourceRoot) -or (Test-MigUnder $OutDir $ProjectsRoot)) { Stop-Mig 1 ('The output folder must not be inside the source folders: ' + $OutDir) }
  $archivePath = Join-MigPath $OutDir ('claude-export-' + $stamp + '.7z')
  if ((Test-MigFile $archivePath) -or (Test-MigDir $archivePath)) { Stop-Mig 1 ('The archive exists already and is never written over: ' + $archivePath) }
}

$stagingPath = ''
$stagingAuto = $false
$tempFull = ''
if ($env:TEMP) { try { $tempFull = Get-MigFullPath $env:TEMP } catch { $tempFull = '' } }
if ($Execute) {
  if ($StagingDir) {
    try { $stagingPath = Get-MigFullPath $StagingDir } catch { Stop-Mig 1 ('StagingDir is not a valid path: ' + $StagingDir) }
  } else {
    $stagingAuto = $true
    if (-not $tempFull) { Stop-Mig 1 'TEMP is not set; give -StagingDir.' }
    $stagingPath = Join-MigPath $tempFull ('synedria-export-' + $stamp + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  }
  if ((Test-MigUnder $stagingPath $SourceRoot) -or (Test-MigUnder $stagingPath $ProjectsRoot) -or (Test-MigUnder $SourceRoot $stagingPath) -or (Test-MigUnder $ProjectsRoot $stagingPath)) {
    Stop-Mig 1 ('The staging folder must not be inside the source folders (or hold them): ' + $stagingPath)
  }
  # The staging folder is removed after the archive is made: an archive inside it would go with it.
  if ($archivePath -and (Test-MigUnder $OutDir $stagingPath)) {
    Stop-Mig 1 ('The output folder must not be the staging folder or inside it (the staging folder is removed when the archive is ready): ' + $OutDir)
  }
  if (Test-MigFile $stagingPath) { Stop-Mig 1 ('StagingDir is a file: ' + $stagingPath) }
  if (Test-MigDir $stagingPath) {
    $existing = (New-Object System.IO.DirectoryInfo((Get-MigLongPath $stagingPath))).GetFileSystemInfos()
    if ($existing.Length -gt 0) { Stop-Mig 1 ('The staging folder is not empty; give a new or an empty folder: ' + $stagingPath) }
  }
}

# =====================================================================
# 2. Scan (read only)
# =====================================================================

$script:Phase = 'scan'
$staged = New-Object System.Collections.Generic.List[object]
$stagingCreated = $false
$markerToken = ''
$archiveDone = $false
$archiveInside = $false
$archiveLost = $false
$stagingRemoved = $false
$failState = ''

try {
  Write-Host ('Synedria export. Source root: ' + $SourceRoot + '   History: ' + $ProjectsRoot)
  if ($Execute) { Write-Host 'Mode: EXECUTE (files are copied into a staging folder; the source is only read).' }
  else { Write-Host 'Mode: DRY RUN (it only reads; nothing is copied or changed).' }
  Write-Host 'Reading the project folders...'

  # ----- projects: the folders directly inside the source root -----
  $projects = New-Object System.Collections.Generic.List[object]
  $dirNames = Get-MigChildDirNames $SourceRoot
  foreach ($name in $dirNames) {
    $pp = Join-MigPath $SourceRoot $name
    $projects.Add([pscustomobject]@{
        name = [string]$name; path = $pp; enc = (Get-MigEnc $pp); exists = $true
        gitInfo = $null; history = (New-Object System.Collections.Generic.List[object])
        env = $null; desktop = (New-Object System.Collections.Generic.List[object])
        targetName = ''; targetPath = ''
      })
  }

  # ----- history folders -----
  Write-Host 'Reading the history folders (listings and the first part of each transcript)...'
  $TranscriptRx = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jsonl$'
  $encRoot = Get-MigEnc ($SourceRoot.TrimEnd('\'))
  $encRootPrefix = Get-MigEnc ($SourceRoot.TrimEnd('\') + '\')
  $outside =[pscustomobject]@{ folders = 0; sessions = 0; bytes = [int64]0 }
  $noProject = New-Object System.Collections.Generic.List[object]
  foreach ($hname in (Get-MigChildDirNames $ProjectsRoot)) {
    $hpath = Join-MigPath $ProjectsRoot $hname
    $files = Get-MigFiles $hpath $false
    $bytes = [int64]0
    $transcripts = New-Object System.Collections.Generic.List[object]
    $otherJsonl = New-Object System.Collections.Generic.List[object]
    foreach ($f in $files) {
      $bytes += $f.bytes
      if ($f.rel.EndsWith('.jsonl', [System.StringComparison]::OrdinalIgnoreCase)) {
        if ($f.rel -match $TranscriptRx) { $transcripts.Add($f) } else { $otherJsonl.Add($f) }
      }
    }
    $isRootItself = [string]::Equals($hname, $encRoot, [System.StringComparison]::OrdinalIgnoreCase) -or [string]::Equals($hname, $encRootPrefix, [System.StringComparison]::OrdinalIgnoreCase)
    $candidate = $isRootItself -or $hname.StartsWith($encRootPrefix, [System.StringComparison]::OrdinalIgnoreCase)
    if (-not $candidate) {
      $outside.folders++; $outside.sessions += $transcripts.Count; $outside.bytes += $bytes
      continue
    }

    # The real working folder is inside the transcripts.
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    $scan = $transcripts
    if ($scan.Count -eq 0) { $scan = $otherJsonl }
    $scanned = 0
    foreach ($t in $scan) {
      Read-MigCwdValues $t.full $hname $set
      $scanned++
      if ($transcripts.Count -eq 0 -and $scanned -ge 5) { break }
    }
    $match = ''
    foreach ($v in $set) {
      if (-not [string]::Equals((Get-MigEnc $v), $hname, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
      if (-not $match) { $match = $v; continue }
      # Several spellings: the one inside the source root wins.
      if ((Test-MigUnder $v $SourceRoot) -and -not (Test-MigUnder $match $SourceRoot)) { $match = $v }
    }

    $owner = $null
    $cwd = ''
    if ($match) {
      $m = $match.TrimEnd('\')
      if (-not (Test-MigUnder $m $SourceRoot)) {
        $outside.folders++; $outside.sessions += $transcripts.Count; $outside.bytes += $bytes
        continue
      }
      if ([string]::Equals($m, $SourceRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        $noProject.Add([pscustomobject]@{ name = $hname; sessions = $transcripts.Count; bytes = $bytes; why = 'its working folder is the source root itself' })
        continue
      }
      foreach ($p in $projects) {
        if (-not (Test-MigUnder $m $p.path)) { continue }
        if ($null -eq $owner -or $p.path.Length -gt $owner.path.Length) { $owner = $p }
      }
      if ($null -eq $owner) {
        # The project folder is gone from this computer; the conversations are still moved.
        $rest = $m.Substring($SourceRoot.TrimEnd('\').Length + 1)
        $first = ($rest -split '\\')[0]
        $gp = Join-MigPath $SourceRoot $first
        $owner = [pscustomobject]@{
          name = [string]$first; path = $gp; enc = (Get-MigEnc $gp); exists = $false
          gitInfo = $null; history = (New-Object System.Collections.Generic.List[object])
          env = $null; desktop = (New-Object System.Collections.Generic.List[object])
          targetName = ''; targetPath = ''
        }
        $projects.Add($owner)
      }
      $cwd = $owner.path + $m.Substring($owner.path.Length)
    } elseif ($isRootItself) {
      $noProject.Add([pscustomobject]@{ name = $hname; sessions = $transcripts.Count; bytes = $bytes; why = 'its working folder is the source root itself' })
      continue
    } else {
      foreach ($p in $projects) {
        if ([string]::Equals($hname, $p.enc, [System.StringComparison]::OrdinalIgnoreCase)) { $owner = $p; $cwd = $p.path; break }
      }
      if ($null -eq $owner) {
        foreach ($p in $projects) {
          if (-not $hname.StartsWith($p.enc + '-', [System.StringComparison]::OrdinalIgnoreCase)) { continue }
          if ($null -eq $owner -or $p.enc.Length -gt $owner.enc.Length) { $owner = $p }
        }
        if ($null -ne $owner) {
          Add-MigWarning ('History folder ' + $hname + ': its working folder was not found in its transcripts. It is packed under project ' + $owner.name + ' with an empty cwd; the importer keeps the rest of its old folder name.')
        }
      }
      if ($null -eq $owner) {
        $noProject.Add([pscustomobject]@{ name = $hname; sessions = $transcripts.Count; bytes = $bytes; why = 'no project folder matches its name and its transcripts do not say where it worked' })
        continue
      }
    }
    $owner.history.Add([pscustomobject]@{
        name = [string]$hname; path = $hpath; cwd = $cwd; worktree = ($cwd.ToLowerInvariant().Contains('\.claude\worktrees\'))
        sessions = $transcripts.Count; bytes = $bytes; files = $files; cwdValues = $set
        targetCwd = ''; targetName = ''
      })
  }

  # ----- .env files (names and sizes only) -----
  if ($NoEnv) { Write-Host '.env files: not read (-NoEnv).' } else { Write-Host 'Looking for .env files (names and sizes only)...' }
  foreach ($p in $projects) {
    if ($p.exists -and -not $NoEnv) { $p.env = Get-MigFiles $p.path $true } else { $p.env = New-Object System.Collections.Generic.List[object] }
  }

  # ----- Desktop records -----
  Write-Host 'Reading the Claude Desktop records (cwd and originCwd only)...'
  $deskRoots = Get-MigDesktopRoots
  $deskOutside = 0
  $deskNoProject = 0
  $deskSeen = @{}
  $deskAll = New-Object System.Collections.Generic.List[object]
  foreach ($root in $deskRoots) {
    foreach ($acc in (Get-MigChildDirNames $root)) {
      $accPath = Join-MigPath $root $acc
      foreach ($org in (Get-MigChildDirNames $accPath)) {
        $orgPath = Join-MigPath $accPath $org
        $recs = (New-Object System.IO.DirectoryInfo((Get-MigLongPath $orgPath))).GetFiles('local_*.json')
        foreach ($fi in $recs) {
          $full = Join-MigPath $orgPath $fi.Name
          $rel = 'desktop/' + $acc + '/' + $org + '/' + $fi.Name
          $rec = [pscustomobject]@{ rel = $rel; full = $full; bytes = [int64]$fi.Length; time = $fi.LastWriteTimeUtc; where = '' }
          $key = $rel.ToLowerInvariant()
          if ($deskSeen.ContainsKey($key)) {
            # The same record in two data folders (an old install): the newer file is taken.
            $prev = $deskSeen[$key]
            Add-MigWarning ('The Desktop record ' + $fi.Name + ' exists in two data folders; the newer file is taken.')
            if ($rec.time -gt $prev.time) { $prev.full = $rec.full; $prev.bytes = $rec.bytes; $prev.time = $rec.time }
            continue
          }
          $deskSeen[$key] = $rec
          $deskAll.Add($rec)
        }
      }
    }
  }
  foreach ($rec in $deskAll) {
    $where = Read-MigRecordCwd $rec.full
    if ($null -eq $where) { Add-MigWarning ('A Desktop record could not be read and was left out: ' + $rec.full); continue }
    $rec.where = ([string]$where).TrimEnd('\')
  }

  # ----- git and target names -----
  Write-Host 'Asking git about each project (read only)...'
  foreach ($p in $projects) {
    if ($p.exists) { $p.gitInfo = Get-MigGitInfo $p.path } else { $p.gitInfo = [ordered]@{ git = $false; origin = ''; dirty = 0; ahead = 0; note = 'folder is not on this computer'; wtDirty = 0; stashes = 0 } }
  }

  # Staging folders that an earlier run left in TEMP (the window was closed, the computer went off).
  $oldStaging = Get-MigOldStaging $tempFull $stagingPath

  # A record belongs to the project that holds its folder (the longest path wins).
  foreach ($rec in $deskAll) {
    if (-not $rec.where) { $deskOutside++; continue }
    if (-not (Test-MigUnder $rec.where $SourceRoot)) { $deskOutside++; continue }
    $owner = $null
    foreach ($p in $projects) {
      if (-not (Test-MigUnder $rec.where $p.path)) { continue }
      if ($null -eq $owner -or $p.path.Length -gt $owner.path.Length) { $owner = $p }
    }
    if ($null -eq $owner) { $deskNoProject++; continue }
    $owner.desktop.Add($rec)
  }

  # Projects of the package: the ones that have something to move.
  $selected = New-Object System.Collections.Generic.List[object]
  $idle = New-Object System.Collections.Generic.List[object]
  $notSelected = New-Object System.Collections.Generic.List[object]
  foreach ($p in $projects) {
    if (($p.history.Count + $p.env.Count + $p.desktop.Count) -eq 0) { $idle.Add($p); continue }
    if ($onlyNames.Count -gt 0) {
      $hit = $false
      foreach ($o in $onlyNames) { if ($o -ieq $p.name) { $hit = $true } }
      if (-not $hit) { $notSelected.Add($p); continue }
    }
    $selected.Add($p)
  }
  foreach ($o in $onlyNames) {
    $hit = $false
    foreach ($p in $selected) { if ($o -ieq $p.name) { $hit = $true } }
    if (-not $hit) { Stop-Mig 1 ('-Only names a project that has nothing to move or does not exist: ' + $o) }
  }
  $sortKeys = New-Object System.Collections.Generic.List[string]
  foreach ($p in $selected) { $sortKeys.Add($p.name.ToLowerInvariant()) }
  $selArr = $selected.ToArray()
  $keyArr = $sortKeys.ToArray()
  [System.Array]::Sort([System.Array]$keyArr, [System.Array]$selArr, [System.Collections.IComparer][System.StringComparer]::Ordinal)

  $seenTargets = @{}
  foreach ($p in $selArr) {
    $tn = ''
    if ($nameOverride.ContainsKey($p.name)) { $tn = [string]$nameOverride[$p.name] }
    if (-not $tn -and -not $KeepNames -and $p.gitInfo.origin) { $tn = Get-MigRepoName ([string]$p.gitInfo.origin) }
    if (-not (Test-MigTargetName $tn)) { $tn = $p.name }
    $p.targetName = $tn
    $p.targetPath = Join-MigTarget $TargetRoot $tn
    $tk = $p.targetPath.ToLowerInvariant()
    if ($seenTargets.ContainsKey($tk)) {
      Stop-Mig 1 ('Two projects would go to the same target folder ' + $p.targetPath + ': ' + $seenTargets[$tk] + ' and ' + $p.name + '. Give another name with -NameMap or -MapFile.')
    }
    $seenTargets[$tk] = $p.name
    foreach ($h in $p.history) {
      if ($h.cwd) {
        $h.targetCwd = Join-MigTarget $p.targetPath ($h.cwd.Substring($p.path.Length))
        $h.targetName = Get-MigEnc $h.targetCwd
      } else {
        # New project folder name + the rest of the old name after the project part.
        $h.targetCwd = ''
        $h.targetName = (Get-MigEnc $p.targetPath) + $h.name.Substring($p.enc.Length)
      }
    }
  }
  # Two history folders must never land in one folder on the target.
  $seenHist = @{}
  foreach ($p in $selArr) {
    foreach ($h in $p.history) {
      $hk = $h.targetName.ToLowerInvariant()
      if ($seenHist.ContainsKey($hk)) { Add-MigWarning ('History folders ' + $seenHist[$hk] + ' and ' + $h.name + ' get the same folder name on the target (' + $h.targetName + '). The importer never writes over a file, so files with the same name are skipped there.') }
      else { $seenHist[$hk] = $h.name }
    }
  }

  # ----- path map -----
  $mapRows = New-Object System.Collections.Generic.List[object]
  foreach ($p in $selArr) {
    $mapRows.Add([pscustomobject]@{ from = $p.path; to = $p.targetPath })
    foreach ($h in $p.history) {
      $mapRows.Add([pscustomobject]@{ from = $h.path; to = (Join-MigTarget $TargetHome ('.claude\projects\' + $h.targetName)) })
    }
  }
  $mapSorted = @($mapRows | Sort-Object -Property @{ Expression = { $_.from.Length }; Descending = $true }, @{ Expression = { $_.from }; Descending = $false })
  $spellings = New-Object System.Collections.Generic.List[string]
  foreach ($r in $mapSorted) {
    $spellings.Add($r.from)
    $spellings.Add($r.from.Replace('\', '/'))
    $gb = Get-MigGitBashForm $r.from
    if ($gb) { $spellings.Add($gb) }
  }
  $unmapped = New-Object 'System.Collections.Generic.SortedSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
  foreach ($p in $selArr) {
    foreach ($h in $p.history) {
      foreach ($v in $h.cwdValues) { if (-not (Test-MigMapped $v $spellings)) { [void]$unmapped.Add($v) } }
    }
  }

  # ----- the list of files of the package -----
  $plan = New-Object System.Collections.Generic.List[object]
  foreach ($p in $selArr) {
    foreach ($h in $p.history) {
      foreach ($f in $h.files) {
        $parts = $f.rel -split '/'
        $kind = 'sidecar'
        # only <UUID>.jsonl is a conversation: agent-*.jsonl and *.orphaned-*.jsonl travel as other files
        if ($f.rel -match $TranscriptRx) { $kind = 'transcript' }
        elseif ($parts[0] -ieq 'memory' -and $parts.Length -gt 1) { $kind = 'memory' }
        elseif ($parts.Length -ge 3 -and $parts[1] -ieq 'subagents') { $kind = 'subagent' }
        $plan.Add([pscustomobject]@{ path = ('projects/' + $h.name + '/' + $f.rel); src = $f.full; bytes = $f.bytes; time = $f.time; kind = $kind; project = $p.name; sha256 = '' })
      }
    }
    foreach ($d in $p.desktop) {
      $plan.Add([pscustomobject]@{ path = $d.rel; src = $d.full; bytes = $d.bytes; time = $d.time; kind = 'desktop'; project = $p.name; sha256 = '' })
    }
    foreach ($e in $p.env) {
      $plan.Add([pscustomobject]@{ path = ('env/' + $p.name + '/' + $e.rel); src = $e.full; bytes = $e.bytes; time = $e.time; kind = 'env'; project = $p.name; sha256 = '' })
    }
  }
  $planArr = $plan.ToArray()
  $planKeys = New-Object string[] $planArr.Length
  for ($i = 0; $i -lt $planArr.Length; $i++) { $planKeys[$i] = $planArr[$i].path }
  [System.Array]::Sort([System.Array]$planKeys, [System.Array]$planArr, [System.Collections.IComparer][System.StringComparer]::Ordinal)
  for ($i = 1; $i -lt $planKeys.Length; $i++) {
    if ([string]::Equals($planKeys[$i], $planKeys[$i - 1], [System.StringComparison]::OrdinalIgnoreCase)) { Stop-Mig 1 ('Two files of the package have the same path: ' + $planKeys[$i]) }
  }
  foreach ($f in $planArr) {
    if ($f.path.StartsWith('/') -or $f.path.Contains('\') -or $f.path.Contains(':') -or (('/' + $f.path + '/').Contains('/../'))) { Stop-Mig 1 ('A file would get a path that is not allowed in the package: ' + $f.path) }
  }

  # ----- warnings that go into the manifest -----
  foreach ($p in $selArr) {
    if (-not $p.exists) { Add-MigWarning ('Project ' + $p.name + ': its folder is not on this computer any more; only its conversations are packed.') }
    elseif (-not $p.gitInfo.git) { Add-MigWarning ('Project ' + $p.name + ' is not a git folder: it cannot be cloned on the target, its files are only on this computer.') }
    elseif (-not $p.gitInfo.origin) { Add-MigWarning ('Project ' + $p.name + ' has no git origin: it cannot be cloned on the target.') }
    if ($p.gitInfo.git -and ($p.gitInfo.dirty -lt 0 -or $p.gitInfo.ahead -lt 0)) { Add-MigWarning ('Project ' + $p.name + ': git could not say whether everything is pushed (' + $p.gitInfo.note + ').') }
    if ($p.gitInfo.git -and $p.gitInfo.origin -and ($p.gitInfo.ahead -gt 0 -or $p.gitInfo.dirty -gt 0 -or $p.gitInfo.stashes -gt 0)) {
      Add-MigWarning ('Project ' + $p.name + ' has work that is only on this computer: ' + (Get-MigLocalWorkText $p.gitInfo) + '.')
    }
    $wt = 0
    foreach ($h in $p.history) { if ($h.worktree) { $wt += $h.sessions } }
    if ($wt -gt 0) { Add-MigWarning ('Project ' + $p.name + ': ' + $wt + ' conversations were made in worktree folders that will not exist on the target.') }
  }
  if ($outside.folders -gt 0) { Add-MigWarning ([string]$outside.folders + ' history folders are outside the source root and are not in this package (' + $outside.sessions + ' conversations).') }
  $npSessions = 0
  foreach ($n in $noProject) { $npSessions += [int]$n.sessions }
  if ($noProject.Count -gt 0) { Add-MigWarning ([string]$noProject.Count + ' history folders under the source root belong to no project and are not in this package (' + $npSessions + ' conversations).') }
  if ($deskRoots.Count -eq 0) { Add-MigWarning 'No Claude Desktop data folder was found: the package holds no Desktop records.' }
  if ($unmapped.Count -gt 0) { Add-MigWarning ([string]$unmapped.Count + ' cwd values in the transcripts have no row in the path map; they stay as they are on the target.') }

  # ----- totals -----
  $tot = [ordered]@{ projects = $selArr.Length; historyFolders = 0; sessions = 0; files = $planArr.Length; bytes = [int64]0; desktopRecords = 0; envFiles = 0 }
  $totWorktree = 0
  $totHistBytes = [int64]0
  foreach ($p in $selArr) {
    $tot.historyFolders += $p.history.Count
    $tot.desktopRecords += $p.desktop.Count
    $tot.envFiles += $p.env.Count
    foreach ($h in $p.history) { $tot.sessions += $h.sessions; $totHistBytes += $h.bytes; if ($h.worktree) { $totWorktree += $h.sessions } }
  }
  foreach ($f in $planArr) { $tot.bytes = [int64]$tot.bytes + [int64]$f.bytes }

  # =====================================================================
  # 3. Execute: copy into the staging folder, hash, manifest
  # =====================================================================

  if ($Execute) {
    if ($planArr.Length -eq 0) { Stop-Mig 1 'There is nothing to pack: no project under the source root has conversations, Desktop records or .env files.' }
    $free = [int64]-1
    try { $free = (New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($stagingPath))).AvailableFreeSpace } catch { $free = [int64]-1 }
    $need = [int64]([double]$tot.bytes * 1.02) + 10485760
    if ($free -ge 0 -and $free -lt $need) {
      Stop-Mig 1 ('Not enough free space for the staging folder ' + $stagingPath + ': ' + (Format-MigMb $need) + ' MB are needed, ' + (Format-MigMb $free) + ' MB are free. Give another place with -StagingDir. Nothing was copied.')
    }
    $script:Phase = 'copy'
    if (-not (Test-MigDir $stagingPath)) {
      [void][System.IO.Directory]::CreateDirectory((Get-MigLongPath $stagingPath))
      $stagingCreated = $true
    }
    $markerToken = 'synedria-staging ' + [guid]::NewGuid().ToString('N') + ' ' + $createdAt
    [System.IO.File]::WriteAllText((Get-MigLongPath (Join-MigPath $stagingPath $script:MarkerName)), $markerToken, $script:Utf8)
    # Second look, now on the disk itself: the output folder can be inside the staging folder through
    # a link or another spelling of the path. Nothing is copied yet, so the run stops here.
    if ($archivePath -and (Test-MigInMarkedFolder $archivePath $markerToken)) {
      try { [System.IO.File]::Delete((Get-MigLongPath (Join-MigPath $stagingPath $script:MarkerName))) } catch { }
      if ($stagingCreated) { try { [System.IO.Directory]::Delete((Get-MigLongPath $stagingPath), $false) } catch { } }
      $markerToken = ''
      Stop-Mig 1 ('The output folder is inside the staging folder (through a link or another spelling of the path): ' + $OutDir + '   Nothing was copied.')
    }
    Write-Host ('Copying ' + $planArr.Length + ' files (' + (Format-MigMb ([int64]$tot.bytes)) + ' MB) into ' + $stagingPath + ' ...')
    $buf = New-Object byte[] 1048576
    $done = 0
    $doneBytes = [int64]0
    $nextNote = [int64]268435456
    foreach ($f in $planArr) {
      $dst = Join-MigPath $stagingPath ($f.path.Replace('/', '\'))
      $c = $null
      try { $c = Copy-MigFile $f.src $dst $buf }
      catch {
        Write-Host ('ERROR: copy failed: ' + $f.src) -ForegroundColor Red
        Write-Host ('       ' + $_.Exception.Message)
        Exit-Mig 2
      }
      $check = ''
      try { $check = Get-MigFileSha256 $dst } catch { $check = '' }
      if ($check -ne $c.sha256) {
        Write-Host ('ERROR: hash check failed, the copy is not equal to what was read: ' + $f.src) -ForegroundColor Red
        Exit-Mig 2
      }
      if ($c.bytes -ne $f.bytes) {
        if ($f.kind -ne 'env') { Add-MigWarning ('A file changed size while it was copied (an open session?): ' + $f.path) }
        else { Add-MigWarning ('An .env file changed size while it was copied: ' + $f.path) }
        $f.bytes = [int64]$c.bytes
      }
      $f.sha256 = $c.sha256
      try { [System.IO.File]::SetLastWriteTimeUtc((Get-MigLongPath $dst), $f.time) } catch { }
      $staged.Add($f)
      $done++
      $doneBytes += $c.bytes
      if ($doneBytes -ge $nextNote) {
        Write-Host ('  ' + $done + ' of ' + $planArr.Length + ' files, ' + (Format-MigMb $doneBytes) + ' MB')
        $nextNote = $doneBytes + 268435456
      }
    }
    $tot.bytes = [int64]0
    foreach ($f in $planArr) { $tot.bytes = [int64]$tot.bytes + [int64]$f.bytes }
    Write-Host ('  ' + $done + ' files copied and checked (SHA-256).')
  }

  # ----- manifest object (also the source of the report) -----
  $mProjects = New-Object System.Collections.Generic.List[object]
  foreach ($p in $selArr) {
    $hf = New-Object System.Collections.Generic.List[object]
    foreach ($h in ($p.history | Sort-Object -Property name)) {
      $hBytes = [int64]0
      foreach ($f in $planArr) { if ($f.kind -ne 'desktop' -and $f.kind -ne 'env' -and $f.path.StartsWith('projects/' + $h.name + '/', [System.StringComparison]::Ordinal)) { $hBytes += [int64]$f.bytes } }
      $hf.Add([ordered]@{ name = $h.name; cwd = $h.cwd; targetCwd = $h.targetCwd; targetName = $h.targetName; worktree = [bool]$h.worktree; sessions = [int]$h.sessions; bytes = $hBytes })
    }
    $envList = New-Object System.Collections.Generic.List[object]
    foreach ($e in ($p.env | Sort-Object -Property rel)) { $envList.Add([string]$e.rel) }
    $mProjects.Add([ordered]@{
        name = $p.name; path = $p.path; git = [bool]$p.gitInfo.git; origin = [string]$p.gitInfo.origin
        dirty = [int]$p.gitInfo.dirty; ahead = [int]$p.gitInfo.ahead
        targetName = $p.targetName; targetPath = $p.targetPath
        historyFolders = $hf; env = $envList; desktopRecords = [int]$p.desktop.Count
      })
  }
  $mMap = New-Object System.Collections.Generic.List[object]
  foreach ($r in $mapSorted) { $mMap.Add([ordered]@{ from = $r.from; to = $r.to }) }
  $mFiles = New-Object System.Collections.Generic.List[object]
  foreach ($f in $planArr) { $mFiles.Add([ordered]@{ path = $f.path; bytes = [int64]$f.bytes; sha256 = $f.sha256; kind = $f.kind; project = $f.project }) }
  $mWarnings = New-Object System.Collections.Generic.List[object]
  # Conversations that are NOT in this package: opened in the source root itself, or in folders outside
  # it (or in no project folder). The Synedria app shows them as "not transferred".
  $rootS = 0; $rootF = 0; $otherS = [int]$outside.sessions; $otherF = [int]$outside.folders
  foreach ($n in $noProject) {
    if ([string]$n.why -eq 'its working folder is the source root itself') { $rootS += [int]$n.sessions; $rootF++ }
    else { $otherS += [int]$n.sessions; $otherF++ }
  }
  $notMoved = [ordered]@{ root = $SourceRoot; rootSessions = $rootS; rootFolders = $rootF; otherSessions = $otherS; otherFolders = $otherF }

  $manifest = [ordered]@{
    format = 'synedria-migration'; version = 1
    createdAt = $createdAt; tool = 'export-for-mac.ps1'
    source = [ordered]@{ os = 'windows'; pathStyle = 'windows'; computer = [string]$SourceComputer; user = [string]$SourceUser; home = [string]$SourceHome; projectsRoot = $ProjectsRoot; root = $SourceRoot }
    target = [ordered]@{ os = $TargetOs; pathStyle = $script:TargetStyle; user = $TargetUser; home = $TargetHome; root = $TargetRoot }
    projects = $mProjects
    pathMap = $mMap
    files = $mFiles
    totals = $tot
    warnings = $mWarnings
    notMoved = $notMoved
  }

  if ($Execute) {
    foreach ($w in $script:Warnings) { $mWarnings.Add([string]$w) }
    $sb = New-Object System.Text.StringBuilder
    Add-MigJson $sb $manifest ''
    [void]$sb.Append("`n")
    [System.IO.File]::WriteAllText((Get-MigLongPath (Join-MigPath $stagingPath 'manifest.json')), $sb.ToString(), $script:Utf8)
    Write-Host ('  manifest.json written (' + $mFiles.Count + ' files listed).')
  }
  if ($ManifestPath) {
    if (-not $Execute) { foreach ($w in $script:Warnings) { $mWarnings.Add([string]$w) } }
    $sbm = New-Object System.Text.StringBuilder
    Add-MigJson $sbm $manifest ''
    [void]$sbm.Append("`n")
    [System.IO.File]::WriteAllText((Get-MigLongPath $ManifestPath), $sbm.ToString(), $script:Utf8)
  }

  # =====================================================================
  # 4. Archive (7-Zip asks for the password itself)
  # =====================================================================

  $sevenCode = 0
  if ($Execute -and -not $StagingOnly) {
    $script:Phase = 'archive'
    if (-not (Test-MigDir $OutDir)) { [void][System.IO.Directory]::CreateDirectory((Get-MigLongPath $OutDir)) }
    if ((Test-MigFile $archivePath) -or (Test-MigDir $archivePath)) { Stop-Mig 1 ('The archive exists already and is never written over: ' + $archivePath) }
    $items = New-Object System.Collections.Generic.List[string]
    $items.Add('manifest.json')
    foreach ($d in @('projects', 'desktop', 'env')) { if (Test-MigDir (Join-MigPath $stagingPath $d)) { $items.Add($d) } }
    Write-Host ''
    Write-Host '7-Zip now asks for a password, two times. Nothing shows while you type.'
    Write-Host 'This script never sees the password. Without the password the archive cannot be opened.'
    Write-Host ''
    # "-p" has no value on purpose: 7-Zip reads the password from the person at the console.
    $zipArgs = @('a', '-t7z', '-mhe=on', '-mx=1', '-p', $archivePath) + $items.ToArray()
    Push-Location -LiteralPath $stagingPath
    try {
      & $sevenZip @zipArgs
      $sevenCode = $LASTEXITCODE
    } finally { Pop-Location }
    if ($sevenCode -eq 0 -and (Test-MigFile $archivePath)) { $archiveDone = $true }
  }

  # ----- end of the staging folder -----
  if ($Execute) {
    $markerFile = Join-MigPath $stagingPath $script:MarkerName
    if ($StagingOnly) {
      # The marker is this script's own file; without it the folder is exactly the package.
      try { [System.IO.File]::Delete((Get-MigLongPath $markerFile)) } catch { }
    } elseif ($archiveDone) {
      if (Test-MigInMarkedFolder $archivePath $markerToken) {
        # Never remove the folder that holds the new archive.
        $archiveInside = $true
      } elseif (Test-MigOwnStaging $stagingPath $markerToken $stagingCreated $tempFull) {
        if (Remove-MigTree $stagingPath) { $stagingRemoved = $true }
        else { Add-MigWarning ('The staging folder could not be removed: ' + $stagingPath) }
        # The archive must still be there after the clean-up; if not, the run did not succeed.
        if (-not (Test-MigFile $archivePath)) { $archiveDone = $false; $archiveLost = $true }
      }
    } else {
      # 7-Zip did not make the archive: no copy in clear form stays behind unseen.
      $failState = Clear-MigFailedStaging $stagingPath $markerToken $stagingCreated $stagingAuto $tempFull
    }
    $script:StagingSettled = $true
  }

  # =====================================================================
  # 5. Report
  # =====================================================================

  $L = New-Object System.Collections.Generic.List[string]
  $mode = 'DRY RUN'
  if ($Execute -and $StagingOnly) { $mode = 'STAGING ONLY' } elseif ($Execute) { $mode = 'EXPORT' }
  $L.Add('# Synedria export report: ' + $mode)
  $L.Add('')
  $L.Add('- Created: ' + $createdAt)
  $L.Add('- Source: ' + $SourceComputer + ' (windows), user ' + $SourceUser + ', root `' + $SourceRoot + '`, history `' + $ProjectsRoot + '`')
  $L.Add('- Target: ' + $TargetOs + ', user ' + $TargetUser + ', home `' + $TargetHome + '`, root `' + $TargetRoot + '`')
  if ($KeepNames) { $L.Add('- Target folder names: the same names as on this computer (-KeepNames)') }
  if ($NoEnv) { $L.Add('- .env files: not read and not packed (-NoEnv)') }
  if ($deskRoots.Count -gt 0) { $L.Add('- Claude Desktop data: ' + $deskRoots.Count + ' folder(s), ' + $deskAll.Count + ' records read') }
  else { $L.Add('- Claude Desktop data: no folder found') }
  $L.Add('')
  $L.Add('## Projects')
  $L.Add('')
  $L.Add('| Project | Conversations | In worktrees | Size MB | Desktop records | Git origin | Commits not pushed | Changed files | .env | Target path |')
  $L.Add('|---|---|---|---|---|---|---|---|---|---|')
  foreach ($p in $selArr) {
    $s = 0; $w = 0; $b = [int64]0
    foreach ($h in $p.history) { $s += $h.sessions; $b += $h.bytes; if ($h.worktree) { $w += $h.sessions } }
    $org = 'not on GitHub'
    if ($p.gitInfo.origin) { $org = [string]$p.gitInfo.origin }
    elseif (-not $p.exists) { $org = 'not on GitHub (folder is gone)' }
    elseif (-not $p.gitInfo.git) { $org = 'not on GitHub (not a git folder)' }
    $ah = '-'; $di = '-'
    if ($p.gitInfo.git) {
      if ($p.gitInfo.ahead -ge 0) { $ah = [string]$p.gitInfo.ahead } else { $ah = '?' }
      if ($p.gitInfo.dirty -ge 0) { $di = [string]$p.gitInfo.dirty } else { $di = '?' }
    }
    $L.Add('| ' + $p.name + ' | ' + $s + ' | ' + $w + ' | ' + (Format-MigMb $b) + ' | ' + $p.desktop.Count + ' | ' + $org + ' | ' + $ah + ' | ' + $di + ' | ' + $p.env.Count + ' | `' + $p.targetPath + '` |')
  }
  $L.Add('| **Total** | **' + $tot.sessions + '** | **' + $totWorktree + '** | **' + (Format-MigMb $totHistBytes) + '** | **' + $tot.desktopRecords + '** | | | | **' + $tot.envFiles + '** | |')
  $L.Add('')
  $L.Add('## Totals')
  $L.Add('')
  $L.Add('- Projects: ' + $tot.projects)
  $L.Add('- History folders: ' + $tot.historyFolders)
  $L.Add('- Conversations: ' + $tot.sessions + ' (of them in worktrees: ' + $totWorktree + ')')
  $L.Add('- Desktop records: ' + $tot.desktopRecords)
  $L.Add('- .env files: ' + $tot.envFiles + ' (names and sizes only; the contents are never shown)')
  $L.Add('- Files in the package: ' + $tot.files + ', ' + (Format-MigMb ([int64]$tot.bytes)) + ' MB before packing')
  $L.Add('')
  $L.Add('## .env files')
  $L.Add('')
  $anyEnv = $false
  foreach ($p in $selArr) { foreach ($e in ($p.env | Sort-Object -Property rel)) { $anyEnv = $true; $L.Add('- ' + $p.name + ': `' + $e.rel + '` (' + $e.bytes + ' bytes)') } }
  if (-not $anyEnv) { $L.Add('- none') }
  $L.Add('')
  $L.Add('## Projects with no git origin')
  $L.Add('')
  $any = $false
  foreach ($p in $selArr) {
    if ($p.gitInfo.origin) { continue }
    $any = $true
    if (-not $p.exists) { $L.Add('- ' + $p.name + ': the folder is not on this computer any more') }
    elseif (-not $p.gitInfo.git) { $L.Add('- ' + $p.name + ': not a git folder') }
    else { $L.Add('- ' + $p.name + ': git folder with no origin') }
  }
  if (-not $any) { $L.Add('- none') }
  $L.Add('')
  $L.Add('## Projects with work that is only on this computer')
  $L.Add('')
  $any = $false
  foreach ($p in $selArr) {
    if (-not $p.exists) { continue }
    if (-not $p.gitInfo.git) { $any = $true; $L.Add('- ' + $p.name + ': everything (not a git folder)'); continue }
    if (-not $p.gitInfo.origin) { $any = $true; $L.Add('- ' + $p.name + ': everything (no git origin)'); continue }
    if ($p.gitInfo.ahead -lt 0 -or $p.gitInfo.dirty -lt 0) { $any = $true; $L.Add('- ' + $p.name + ': not known (' + $p.gitInfo.note + ')'); continue }
    if ($p.gitInfo.ahead -gt 0 -or $p.gitInfo.dirty -gt 0 -or $p.gitInfo.stashes -gt 0) { $any = $true; $L.Add('- ' + $p.name + ': ' + (Get-MigLocalWorkText $p.gitInfo)) }
  }
  if (-not $any) { $L.Add('- none') }
  $L.Add('')
  $L.Add('"Commits not pushed" counts every local branch (also the branches of worktrees) against the remote branches that this computer knows. "Changed files" counts the project folder and its worktree folders.')
  $L.Add('')
  $L.Add('## History folders outside the source root (not in the package)')
  $L.Add('')
  $L.Add('- ' + $outside.folders + ' folders, ' + $outside.sessions + ' conversations, ' + (Format-MigMb $outside.bytes) + ' MB')
  if ($noProject.Count -gt 0) {
    $L.Add('')
    $L.Add('## History folders under the source root with no project (not in the package)')
    $L.Add('')
    foreach ($n in $noProject) { $L.Add('- `' + $n.name + '`: ' + $n.sessions + ' conversations, ' + (Format-MigMb $n.bytes) + ' MB; ' + $n.why) }
  }
  if ($notSelected.Count -gt 0) {
    $L.Add('')
    $L.Add('## Projects left out by -Only')
    $L.Add('')
    foreach ($p in $notSelected) { $L.Add('- ' + $p.name) }
  }
  $L.Add('')
  $L.Add('## Desktop records that are not in the package')
  $L.Add('')
  $L.Add('- Outside the source root: ' + $deskOutside)
  $L.Add('- Inside the source root but in no project folder: ' + $deskNoProject)
  $L.Add('')
  $L.Add('## cwd values with no row in the path map')
  $L.Add('')
  if ($unmapped.Count -eq 0) { $L.Add('- none') }
  else {
    $shown = 0
    foreach ($v in $unmapped) {
      if ($shown -ge 40) { break }
      $L.Add('- `' + $v + '`')
      $shown++
    }
    if ($unmapped.Count -gt $shown) { $L.Add('- ... and ' + ($unmapped.Count - $shown) + ' more') }
  }
  $L.Add('')
  $L.Add('## Folders of the source root with nothing to move')
  $L.Add('')
  if ($idle.Count -eq 0) { $L.Add('- none') }
  else {
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($p in $idle) {
      $t = $p.name
      if (-not $p.gitInfo.git) { $t += ' (not git)' } elseif (-not $p.gitInfo.origin) { $t += ' (git, no origin)' }
      $names.Add($t)
    }
    $L.Add('- ' + ($names -join ', '))
  }
  if ($oldStaging.Count -gt 0) {
    $L.Add('')
    $L.Add('## Staging folders of earlier runs that did not end')
    $L.Add('')
    foreach ($d in $oldStaging) { $L.Add('- `' + $d + '`') }
    $L.Add('- They hold copies of conversations and of .env files in clear form, and nothing uses them. Remove them yourself.')
  }
  $L.Add('')
  $L.Add('## 7-Zip')
  $L.Add('')
  if ($sevenZip) { $L.Add('- found: `' + $sevenZip + '`') }
  else { $L.Add('- NOT found. It is needed for the real run. Install it with: `winget install --id 7zip.7zip -e`') }
  $L.Add('')
  $L.Add('## Warnings')
  $L.Add('')
  if ($script:Warnings.Count -eq 0) { $L.Add('- none') } else { foreach ($w in $script:Warnings) { $L.Add('- ' + $w) } }
  $L.Add('')
  $L.Add('## What was done')
  $L.Add('')
  if (-not $Execute) {
    $L.Add('- DRY RUN: nothing was copied, packed or changed.')
    $L.Add('- Real run: the same command with `-Execute` (7-Zip asks for the password). A look first: `-Execute -StagingOnly`.')
  } elseif ($StagingOnly) {
    $L.Add('- The staging folder was built by copying: `' + $stagingPath + '` (' + $staged.Count + ' files and manifest.json).')
    $L.Add('- No archive was made. Nothing in the source folders was changed.')
    $L.Add('- The staging folder holds copies of the conversations and of the .env files in clear form: remove it yourself when you are done.')
  } else {
    if ($archiveDone) {
      $size = [int64]0
      try { $size = (New-Object System.IO.FileInfo((Get-MigLongPath $archivePath))).Length } catch { $size = 0 }
      $L.Add('- Archive: `' + $archivePath + '` (' + (Format-MigMb $size) + ' MB). The password is stored nowhere.')
      if ($stagingRemoved) { $L.Add('- The staging folder was removed: `' + $stagingPath + '`') }
      elseif ($archiveInside) { $L.Add('- The staging folder was NOT removed, because the archive is inside it: `' + $stagingPath + '`. Move the archive out of it. The folder holds copies in clear form: then remove it yourself.') }
      else { $L.Add('- The staging folder was NOT removed (it is not this script''s own temp folder, or its marker is missing): `' + $stagingPath + '`. It holds copies in clear form: remove it yourself.') }
    } elseif ($archiveLost) {
      $L.Add('- ERROR: 7-Zip made the archive, but the file is not there any more after the staging folder was removed: `' + $archivePath + '`. There is NO archive. Run again with an output folder that is not inside the staging folder.')
    } else {
      $L.Add('- 7-Zip ended with code ' + $sevenCode + '. No archive was made.')
      if ((Test-MigFile $archivePath)) { $L.Add('- A file with the name of the archive exists, but it is not a complete archive: `' + $archivePath + '`') }
      $stLine = Get-MigStagingLine $failState $stagingPath
      if ($stLine) { $L.Add('- ' + $stLine) }
    }
    $L.Add('- Nothing in the source folders was changed.')
  }
  $reportText = ($L -join "`n") + "`n"

  Write-Host ''
  foreach ($line in $L) { Write-Host $line }
  if ($ReportPath) {
    [System.IO.File]::WriteAllText((Get-MigLongPath $ReportPath), $reportText, $script:Utf8)
    Write-Host ''
    Write-Host ('Report written: ' + $ReportPath)
  }

  if ($Execute -and -not $StagingOnly -and -not $archiveDone) {
    Write-Host ''
    if ($archiveLost) { Write-Host ('ERROR: there is no archive: the file is gone after the staging folder was removed: ' + $archivePath) -ForegroundColor Red }
    else {
      Write-Host ('ERROR: 7-Zip did not make the archive (code ' + $sevenCode + ').') -ForegroundColor Red
      $stLine = Get-MigStagingLine $failState $stagingPath
      if ($stLine) { Write-Host $stLine }
    }
    Exit-Mig 4
  }
  Exit-Mig 0
}
catch {
  Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
  if ($_.ScriptStackTrace) { Write-Host $_.ScriptStackTrace }
  # What happens to the staging folder is done and said by the "finally" below.
  if ($script:Phase -eq 'copy') { Exit-Mig 2 }
  if ($script:Phase -eq 'archive') { Exit-Mig 4 }
  Exit-Mig 1
}
finally {
  # This block also runs when the script is stopped from outside: Ctrl+C at the 7-Zip password
  # prompt stops Windows PowerShell at once, and then nothing after the 7-Zip call is run.
  # Two jobs: (1) a staging folder of a run that made no archive never stays behind unseen,
  # (2) a run that was stopped says so and does not end with exit code 0.
  $stopped = ($script:ExitCode -lt 0)
  $lastLines = New-Object System.Collections.Generic.List[string]
  try {
    if ($stopped) {
      if ($archiveDone) { $lastLines.Add('ERROR: the run was stopped before it ended. The archive was made: ' + $archivePath) }
      elseif ($Execute -and -not $StagingOnly) { $lastLines.Add('ERROR: the run was stopped before it ended (Ctrl+C). No archive was made.') }
      else { $lastLines.Add('ERROR: the run was stopped before it ended (Ctrl+C).') }
    }
    if ($Execute -and $markerToken -and -not $script:StagingSettled) {
      $script:StagingSettled = $true
      $state = 'left'
      if (-not $StagingOnly) { $state = Clear-MigFailedStaging $stagingPath $markerToken $stagingCreated $stagingAuto $tempFull }
      elseif (-not (Test-MigDir $stagingPath)) { $state = 'none' }
      $stLine = Get-MigStagingLine $state $stagingPath
      if ($stLine -and $StagingOnly) { $stLine = 'The staging folder is not complete. ' + $stLine }
      if ($stLine) { $lastLines.Add($stLine) }
      if ($archivePath -and -not $archiveDone -and (Test-MigFile $archivePath)) { $lastLines.Add('A file with the name of the archive exists, but it is not a complete archive: ' + $archivePath) }
    }
  } catch { $lastLines.Add('The staging folder could not be looked at: ' + $stagingPath + '   If it exists it holds copies in clear form: remove it yourself.') }
  foreach ($line in $lastLines) {
    try { Write-Host $line } catch { try { [System.Console]::Error.WriteLine($line) } catch { } }
  }
  if ($stopped) {
    $stopCode = 1
    if ($script:Phase -eq 'copy') { $stopCode = 2 } elseif ($script:Phase -eq 'archive') { $stopCode = 4 }
    $global:LASTEXITCODE = $stopCode
    # "exit" does nothing while PowerShell is stopping the script. When this process exists only
    # for this script, the process itself is ended with the code; a PowerShell window in which
    # the script was called by hand is left alone.
    if (Test-MigOwnProcess) { [System.Environment]::Exit($stopCode) }
  }
}
