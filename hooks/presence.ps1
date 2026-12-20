# presence.ps1 - Synedria presence hook for Claude Code.
# Events: SessionStart, UserPromptSubmit, Stop, SessionEnd.
# Writes a small record "<presenceDir>\<projectId>\<host>-<sessionId>.json" and warns when
# another person, or you on another computer, works in the same project right now.
#
# Rules: ASCII only (Windows PowerShell 5.1). Never blocks, never throws: exit code is always 0.
# Self-contained: the installer copies this file to %LOCALAPPDATA%\Synedria\hooks\.
# Speed: PowerShell 5.1 needs ~0.7 s just to start. This script avoids ConvertFrom-Json
# (it loads an assembly, ~250 ms) and returns early when there is nothing to do.
#
# Manual test:
#   '{"hook_event_name":"SessionStart","session_id":"t1","cwd":"C:\\dev\\x"}' | powershell -NoProfile -File presence.ps1

$ErrorActionPreference = 'Continue'
$script:Now = [DateTime]::UtcNow
$script:Inv = [System.Globalization.CultureInfo]::InvariantCulture
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:HomeDir = $env:SYNEDRIA_HOME
if (-not $script:HomeDir) { $script:HomeDir = [System.IO.Path]::Combine($env:LOCALAPPDATA, 'Synedria') }
$script:Debug = $false
$script:Events = @('SessionStart', 'UserPromptSubmit', 'Stop', 'SessionEnd')

# ---------------- small helpers ----------------

function Write-HookLog([string]$msg) {
  try {
    $dir = [System.IO.Path]::Combine($script:HomeDir, 'logs')
    [void][System.IO.Directory]::CreateDirectory($dir)
    $p = [System.IO.Path]::Combine($dir, 'hook.log')
    if ([System.IO.File]::Exists($p) -and (New-Object System.IO.FileInfo($p)).Length -gt 1MB) {
      $old = $p + '.old'
      if ([System.IO.File]::Exists($old)) { [System.IO.File]::Delete($old) }
      [System.IO.File]::Move($p, $old)
    }
    $ms = [int]([DateTime]::UtcNow - $script:Now).TotalMilliseconds
    [System.IO.File]::AppendAllText($p, ([DateTime]::Now.ToString('s') + ' [' + $ms + 'ms] ' + $msg + "`r`n"), $script:Utf8NoBom)
  } catch { }
}

function Read-StdinText {
  try {
    if (-not [Console]::IsInputRedirected) { return '' }
    $s = [Console]::OpenStandardInput()
    $ms = New-Object System.IO.MemoryStream
    $s.CopyTo($ms)
    $t = [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
    if ($t.Length -gt 0 -and $t[0] -eq [char]0xFEFF) { $t = $t.Substring(1) }
    return $t
  } catch { return '' }
}

function Read-TextFile([string]$p) {
  if (-not [System.IO.File]::Exists($p)) { return '' }
  try { return [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) } catch { return '' }
}

# Reader for flat JSON objects (our own files and the hook input): "key": string | number | true | false | null | [strings].
# The first occurrence of a key wins (top-level keys come before any nested ones).
$script:RxFlat = New-Object System.Text.RegularExpressions.Regex('"([^"\\]+)"\s*:\s*(?:"((?:[^"\\]|\\.)*)"|(true|false|null)|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|\[((?:\s*"(?:[^"\\]|\\.)*"\s*,?)*)\s*\])')
$script:RxStr = New-Object System.Text.RegularExpressions.Regex('"((?:[^"\\]|\\.)*)"')

function ConvertFrom-JsonString([string]$s) {
  if ($s.IndexOf('\') -lt 0) { return $s }
  try { return [regex]::Unescape($s) } catch { return $s }
}

function Get-FlatJson([string]$t) {
  $h = @{}
  if (-not $t) { return $h }
  foreach ($m in $script:RxFlat.Matches($t)) {
    $k = $m.Groups[1].Value
    if ($h.ContainsKey($k)) { continue }
    if ($m.Groups[2].Success) { $h[$k] = ConvertFrom-JsonString $m.Groups[2].Value }
    elseif ($m.Groups[3].Success) {
      if ($m.Groups[3].Value -eq 'true') { $h[$k] = $true } elseif ($m.Groups[3].Value -eq 'false') { $h[$k] = $false } else { $h[$k] = $null }
    }
    elseif ($m.Groups[4].Success) { $h[$k] = [double]::Parse($m.Groups[4].Value, $script:Inv) }
    elseif ($m.Groups[5].Success) {
      $list = @()
      foreach ($sm in $script:RxStr.Matches($m.Groups[5].Value)) { $list += (ConvertFrom-JsonString $sm.Groups[1].Value) }
      $h[$k] = $list
    }
  }
  return $h
}

# JSON writer. Output is pure ASCII (non-ASCII chars become \uXXXX), so the console code page does not matter.
$script:RxEsc = New-Object System.Text.RegularExpressions.Regex('[\x00-\x1f"\\\u007f-\uffff]')
$script:EscEval = [System.Text.RegularExpressions.MatchEvaluator] {
  param($m)
  $c = [int][char]$m.Value
  if ($c -eq 34) { return '\"' }
  if ($c -eq 92) { return '\\' }
  if ($c -eq 10) { return '\n' }
  if ($c -eq 13) { return '\r' }
  if ($c -eq 9) { return '\t' }
  return ('\u{0:x4}' -f $c)
}
function ConvertTo-HookJson($v) {
  if ($null -eq $v) { return 'null' }
  if ($v -is [bool]) { if ($v) { return 'true' } else { return 'false' } }
  if ($v -is [int] -or $v -is [long]) { return $v.ToString($script:Inv) }
  if ($v -is [double] -or $v -is [decimal]) { return ([double]$v).ToString('R', $script:Inv) }
  if ($v -is [string]) { return '"' + $script:RxEsc.Replace($v, $script:EscEval) + '"' }
  if ($v -is [System.Collections.IDictionary]) {
    $parts = @()
    foreach ($k in $v.Keys) { $parts += ((ConvertTo-HookJson ([string]$k)) + ':' + (ConvertTo-HookJson $v[$k])) }
    return '{' + ($parts -join ',') + '}'
  }
  if ($v -is [System.Collections.IEnumerable]) {
    $parts = @()
    foreach ($i in $v) { $parts += (ConvertTo-HookJson $i) }
    return '[' + ($parts -join ',') + ']'
  }
  return (ConvertTo-HookJson ([string]$v))
}

function Write-JsonFile([string]$p, $obj) {
  [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($p))
  [System.IO.File]::WriteAllText($p, (ConvertTo-HookJson $obj), $script:Utf8NoBom)
}

function Get-IsoNow { return $script:Now.ToString('o') }

function ConvertTo-UtcDate($s) {
  if (-not $s) { return $null }
  try { return ([DateTimeOffset]::Parse([string]$s, $script:Inv)).UtcDateTime } catch { return $null }
}

function Get-SecondsSince($iso) {
  $d = ConvertTo-UtcDate $iso
  if (-not $d) { return 1e9 }
  return ($script:Now - $d).TotalSeconds
}

# ---------------- config and strings ----------------

function Get-HookConfig {
  $c = @{ presenceDir = ''; personName = ''; personId = ''; language = ''; freshMinutes = 15; recentHours = 2; ignoreHours = 24; debug = $false; enabled = $true }
  $f = Get-FlatJson (Read-TextFile ([System.IO.Path]::Combine($script:HomeDir, 'config.json')))
  foreach ($k in @($c.Keys)) {
    if ($f.ContainsKey($k) -and $null -ne $f[$k] -and "$($f[$k])" -ne '') { $c[$k] = $f[$k] }
  }
  # No folder chosen yet: a folder of this computer only (same rule as Get-SynDefaultPresenceDir of the app).
  # Never a guess about a cloud drive.
  if (-not $c.presenceDir) { $c.presenceDir = [System.IO.Path]::Combine($env:USERPROFILE, 'Synedria\presence') }
  return $c
}

# Built-in English strings (same as locales/en.json). %LOCALAPPDATA%\Synedria\locales\<lang>.json overrides them,
# also for English, so text changes in the locale files reach the hook without editing this file.
$script:Str = @{
  'hook.other'   = 'Synedria: {person} is already working in the project {project} on the computer {host} (last activity {ago}). Talk to each other before you change the same files.'
  'hook.self'    = 'Synedria: You also have an open session in this project on the computer {host} (last activity {ago}). Close the session there before you continue here.'
  'time.justNow' = 'just now'
  'time.minute1' = '1 minute ago'
  'time.minutes' = '{n} minutes ago'
}

function Import-HookStrings([string]$lang) {
  if (-not $lang) {
    $lang = 'en'
    try {
      $ui = [System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName
      # Any language whose file was copied next to the hook (locales\<code>.json).
      if ($ui -and [System.IO.File]::Exists([System.IO.Path]::Combine($script:HomeDir, 'locales', ($ui + '.json')))) { $lang = $ui }
      # A language with a region or script, for example pt-BR or zh-Hans, when Windows gives only pt or zh.
      if ($lang -eq 'en' -and $ui -and $ui -ne 'en') {
        $more = @([System.IO.Directory]::GetFiles([System.IO.Path]::Combine($script:HomeDir, 'locales'), ($ui + '-*.json')))
        if ($more.Count -gt 0) { $lang = [System.IO.Path]::GetFileNameWithoutExtension($more[0]) }
      }
    } catch { }
  }
  $t = Read-TextFile ([System.IO.Path]::Combine($script:HomeDir, 'locales', ($lang + '.json')))
  if (-not $t) { return }
  foreach ($k in @($script:Str.Keys)) {
    $m = [regex]::Match($t, '"' + [regex]::Escape($k) + '"\s*:\s*"((?:[^"\\]|\\.)*)"')
    if ($m.Success -and $m.Groups[1].Value) { $script:Str[$k] = ConvertFrom-JsonString $m.Groups[1].Value }
  }
}

function Format-HookText([string]$key, [hashtable]$vars) {
  $s = $script:Str[$key]
  foreach ($k in $vars.Keys) { $s = $s.Replace('{' + $k + '}', [string]$vars[$k]) }
  return $s
}

function Get-AgoText([double]$minutes) {
  $n = [int][Math]::Floor($minutes)
  if ($n -lt 1) { return $script:Str['time.justNow'] }
  if ($n -eq 1) { return $script:Str['time.minute1'] }
  return (Format-HookText 'time.minutes' @{ n = $n })
}

# ---------------- project identity ----------------

# https://user:token@GitHub.com/Owner/Repo.git -> https://github.com/owner/repo
# git@github.com:Owner/Repo.git               -> https://github.com/owner/repo
function Get-NormalizedRemote([string]$url) {
  $u = $url.Trim()
  if ($u -match '^[^@/:]+@([^:/]+):(.+)$') { $u = 'https://' + $Matches[1] + '/' + $Matches[2] }
  elseif ($u -match '^ssh://(?:[^@/]+@)?([^/:]+)(?::\d+)?/(.+)$') { $u = 'https://' + $Matches[1] + '/' + $Matches[2] }
  $u = $u -replace '^(https?|git)://[^@/]+@', '$1://'
  $u = $u -replace '^(git|http)://', 'https://'
  $u = $u.TrimEnd('/')
  if ($u.ToLowerInvariant().EndsWith('.git')) { $u = $u.Substring(0, $u.Length - 4) }
  return $u.ToLowerInvariant()
}

function Get-Sha256Hex([string]$s) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($s))
    return [System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
  } finally { $sha.Dispose() }
}

# Git data is read from the files directly: running git.exe costs ~0.2 s per call on Windows.

# The folder that contains .git (a folder, or a file in worktrees and submodules), walking up from $cwd.
function Find-RepoTop([string]$cwd) {
  $d = $cwd.TrimEnd('\', '/')
  for ($i = 0; $i -lt 64 -and $d; $i++) {
    $g = [System.IO.Path]::Combine($d, '.git')
    if ([System.IO.Directory]::Exists($g) -or [System.IO.File]::Exists($g)) { return $d }
    $parent = [System.IO.Path]::GetDirectoryName($d)
    if (-not $parent -or $parent -eq $d) { break }
    $d = $parent
  }
  return ''
}

# @{ gitDir; commonDir } for a repo top folder. Worktrees: .git is a file "gitdir: <path>".
function Get-GitDirs([string]$top) {
  $g = [System.IO.Path]::Combine($top, '.git')
  $gitDir = $g
  if ([System.IO.File]::Exists($g)) {
    $t = (Read-TextFile $g).Trim()
    if ($t -notmatch '^gitdir:\s*(.+)$') { return $null }
    $p = $Matches[1].Trim()
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = [System.IO.Path]::Combine($top, $p) }
    $gitDir = [System.IO.Path]::GetFullPath($p)
  }
  $common = $gitDir
  $cd = (Read-TextFile ([System.IO.Path]::Combine($gitDir, 'commondir'))).Trim()
  if ($cd) {
    if (-not [System.IO.Path]::IsPathRooted($cd)) { $cd = [System.IO.Path]::Combine($gitDir, $cd) }
    $common = [System.IO.Path]::GetFullPath($cd)
  }
  return @{ gitDir = $gitDir; commonDir = $common }
}

function Get-GitBranch([string]$gitDir) {
  $h = (Read-TextFile ([System.IO.Path]::Combine($gitDir, 'HEAD'))).Trim()
  if ($h -match '^ref:\s*refs/heads/(.+)$') { return $Matches[1] }
  if ($h.Length -ge 7) { return 'HEAD ' + $h.Substring(0, 7) }
  return ''
}

# Names of git sections and keys ignore upper/lower case. The comparison must not depend on the
# Windows regional format (in Turkish, "I" and "i" are not the same letter when case is ignored).
$script:RxAnyCase = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant

# '[user] # my comment' -> '[user]'. A header that is not closed on its line is returned as it is.
function Get-GitSectionHeader([string]$line) {
  $m = [regex]::Match($line, '^(\[[^\]"]*(?:"(?:[^"\\]|\\.)*")?\s*\])\s*(?:[#;].*)?$')
  if ($m.Success) { return $m.Groups[1].Value }
  return $line
}

# The value part of a "key = value" line, the way git reads it: a # or ; outside double quotes starts
# a comment ('a@b.gr # work' -> 'a@b.gr'), the double quotes themselves are not part of the value.
function ConvertFrom-GitConfigValue([string]$raw) {
  $sb = New-Object System.Text.StringBuilder
  $quoted = $false
  $keep = 0
  foreach ($c in $raw.ToCharArray()) {
    if ($c -eq '"') { $quoted = -not $quoted; $keep = $sb.Length; continue }
    if (-not $quoted -and ($c -eq '#' -or $c -eq ';')) { break }
    [void]$sb.Append($c)
    if ($quoted -or -not [char]::IsWhiteSpace($c)) { $keep = $sb.Length }
  }
  return $sb.ToString().Substring(0, $keep).Trim()
}

# Value of "key" in [section "sub"] of a git config file (simple parser: the first match wins; used for remote.origin.url).
function Get-GitConfigValue([string]$file, [string]$sectionRx, [string]$key) {
  $in = $false
  foreach ($line in ((Read-TextFile $file) -split "`r?`n")) {
    $l = $line.Trim()
    if ($l.StartsWith('[')) { $in = [regex]::IsMatch((Get-GitSectionHeader $l), $sectionRx, $script:RxAnyCase); continue }
    if (-not $in) { continue }
    $m = [regex]::Match($l, ('^' + $key + '\s*=\s*(.*)$'), $script:RxAnyCase)
    if ($m.Success) { return (ConvertFrom-GitConfigValue $m.Groups[1].Value) }
  }
  return ''
}

# [includeIf "gitdir:<pattern>"] and "gitdir/i:<pattern>": true when the .git folder of the project matches.
# Other conditions (onbranch, hasconfig) are not followed. On Windows two folders never differ only in
# upper/lower case, so the comparison always ignores case.
function Test-GitIncludeCondition([string]$cond, [string]$file, [string]$gitDir) {
  if (-not $gitDir) { return $false }
  $m = [regex]::Match($cond, '^gitdir(?:/i)?:(.+)$')
  if (-not $m.Success) { return $false }
  $pat = $m.Groups[1].Value.Trim().Replace('\\', '/').Replace('\', '/')
  if ($pat.StartsWith('~/')) { $pat = ([string]$env:USERPROFILE).Replace('\', '/').TrimEnd('/') + $pat.Substring(1) }
  elseif ($pat.StartsWith('./')) { $pat = ([System.IO.Path]::GetDirectoryName($file)).Replace('\', '/').TrimEnd('/') + $pat.Substring(1) }
  elseif ($pat -notmatch '^([A-Za-z]:)?/') { $pat = '**/' + $pat }
  if ($pat.EndsWith('/')) { $pat += '**' }
  $rx = [regex]::Escape($pat).Replace('\*\*/', '(?:.*/)?').Replace('\*\*', '.*').Replace('\*', '[^/]*').Replace('\?', '[^/]')
  $g = $gitDir.Replace('\', '/').TrimEnd('/')
  return ([regex]::IsMatch($g, ('^' + $rx + '$'), $script:RxAnyCase) -or [regex]::IsMatch(($g + '/'), ('^' + $rx + '$'), $script:RxAnyCase))
}

# Value of "key" in [section] the way git reads a config file: the last line wins, and the files named
# in [include] and in a matching [includeIf "gitdir:..."] are read in place (at most 4 files deep).
# $null when the key is not there. Used for user.name and user.email (the remote URL uses Get-GitConfigValue).
function Get-GitConfigLast([string]$file, [string]$sectionRx, [string]$key, [string]$gitDir, [int]$depth) {
  if ($depth -gt 3 -or -not $file) { return $null }
  $text = Read-TextFile $file
  if (-not $text) { return $null }
  $val = $null
  $mode = ''
  foreach ($line in ($text -split "`r?`n")) {
    $l = $line.Trim()
    if ($l.StartsWith('[')) {
      $h = Get-GitSectionHeader $l
      $mode = ''
      if ([regex]::IsMatch($h, $sectionRx, $script:RxAnyCase)) { $mode = 'target' }
      elseif ([regex]::IsMatch($h, '^\[include\]$', $script:RxAnyCase)) { $mode = 'include' }
      else {
        $mi = [regex]::Match($h, '^\[includeif\s+"(.*)"\s*\]$', $script:RxAnyCase)
        if ($mi.Success -and (Test-GitIncludeCondition $mi.Groups[1].Value $file $gitDir)) { $mode = 'include' }
      }
      continue
    }
    if ($mode -eq 'target') {
      $m = [regex]::Match($l, ('^' + $key + '\s*=\s*(.*)$'), $script:RxAnyCase)
      if ($m.Success) { $val = ConvertFrom-GitConfigValue $m.Groups[1].Value }
    } elseif ($mode -eq 'include') {
      $m = [regex]::Match($l, '^path\s*=\s*(.*)$', $script:RxAnyCase)
      if (-not $m.Success) { continue }
      $p = ConvertFrom-GitConfigValue $m.Groups[1].Value
      if (-not $p) { continue }
      # git writes one backslash as two ('C:\\Users\\me\\work.gitconfig'); '//server/share' stays a network path.
      if ($p.IndexOf('\\') -ge 0) { $p = $p.Replace('\\', '\') }
      $p = $p.Replace('/', '\')
      try {
        if ($p.StartsWith('~\')) { $p = [System.IO.Path]::Combine([string]$env:USERPROFILE, $p.Substring(2)) }
        elseif (-not [System.IO.Path]::IsPathRooted($p)) { $p = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($file), $p) }
        $v = Get-GitConfigLast $p $sectionRx $key $gitDir ($depth + 1)
        if ($null -ne $v) { $val = $v }
      } catch { }
    }
  }
  return $val
}

# projectId from <repo>\.claude\project.json, else from the origin URL. '' if neither.
function Get-ProjectIdFor([string]$top, [string]$commonDir) {
  $pj = Get-FlatJson (Read-TextFile ([System.IO.Path]::Combine($top, '.claude', 'project.json')))
  $v = [string]$pj['projectId']
  if ($v -cmatch '^[A-Za-z0-9._-]{6,80}$') { return ('p-' + $v.ToLowerInvariant()) }
  $url = Get-GitConfigValue ([System.IO.Path]::Combine($commonDir, 'config')) '^\[remote\s+"origin"\]$' 'url'
  if (-not $url) { return '' }
  return ('r-' + (Get-Sha256Hex (Get-NormalizedRemote $url)).Substring(0, 32))
}

# Returns @{ projectId; project; branch; top; gitDir; commonDir } or $null (not a git repo, or no remote and no project.json).
function Get-ProjectInfo([string]$cwd) {
  if (-not $cwd -or -not [System.IO.Directory]::Exists($cwd)) { return $null }
  $top = Find-RepoTop $cwd
  if (-not $top) { return $null }
  $dirs = Get-GitDirs $top
  if (-not $dirs) { return $null }
  $name = [System.IO.Path]::GetFileName($top)
  if ($top -match '^(.*)\\\.claude\\worktrees\\[^\\]+$') { $name = [System.IO.Path]::GetFileName($Matches[1]) }
  $id = Get-ProjectIdFor $top $dirs.commonDir
  if (-not $id) { return $null }
  return @{ projectId = $id; project = $name; branch = (Get-GitBranch $dirs.gitDir); top = $top; gitDir = $dirs.gitDir; commonDir = $dirs.commonDir }
}

# The global git config files of the user, lowest priority first (a later file wins, as in git):
# GIT_CONFIG_GLOBAL when it is set, else <config home>\git\config and then ~\.gitconfig.
# SYNEDRIA_GITCONFIG is for the tests (one simulated person per file).
function Get-UserGitConfigPaths {
  if ($env:SYNEDRIA_GITCONFIG) { return [string]$env:SYNEDRIA_GITCONFIG }
  if ($env:GIT_CONFIG_GLOBAL) { return [string]$env:GIT_CONFIG_GLOBAL }
  $list = @()
  try {
    $xdg = [string]$env:XDG_CONFIG_HOME
    if (-not $xdg) { $xdg = [System.IO.Path]::Combine([string]$env:USERPROFILE, '.config') }
    $list += [System.IO.Path]::Combine($xdg, 'git', 'config')
    $list += [System.IO.Path]::Combine([string]$env:USERPROFILE, '.gitconfig')
  } catch { }
  return $list
}

# user.<key> ('name' or 'email') the way git works it out for a project: the config of the repository
# wins over the global files, later lines win, include files are followed. '' when it is not set.
# $commonDir: the .git folder of the project ('' = only the global files). $gitDir: for includeIf "gitdir:...".
function Get-GitUserValue([string]$key, [string]$commonDir, [string]$gitDir) {
  $val = $null
  try {
    $files = @(Get-UserGitConfigPaths)
    if ($commonDir) { $files += [System.IO.Path]::Combine($commonDir, 'config') }
    foreach ($f in $files) {
      $v = Get-GitConfigLast ([string]$f) '^\[user\]$' $key $gitDir 0
      if ($null -ne $v -and $v -ne '') { $val = $v }
    }
  } catch { }
  if ($null -eq $val) { return '' }
  return [string]$val
}

function Get-PersonName([hashtable]$cfg) {
  if ($cfg.personName) { return ([string]$cfg.personName).Trim() }
  $n = Get-GitUserValue 'name' '' ''
  if ($n) { return $n }
  return $env:USERNAME
}

# ---------------- person identity ----------------
# The name is only what people read. Two computers of one person can carry different names
# ("Anna" on one, "Anna Smith" on the other); then the warning used the text for ANOTHER person.
# personId is the same on every computer of a person, without asking them anything:
#   1. "personId" in config.json when it is set (letters, digits, . _ -, 6 to 80 characters),
#   2. else 'e-' + the first 16 hex characters of SHA-256('synedria-person:' + projectId + ':' + e-mail in
#      lower case), where the e-mail is the one git uses for commits in this project: user.email of the
#      repository, else of the global git config,
#   3. else '' (no id: only the names are compared, as before).
# An address that many people share by accident gives no id: the placeholder of the git tutorials
# (you@example.com) and addresses of one computer only (user@hostname, user@pc.local). Two people who
# commit with the same real address (one office address) must each set their own personId.
# The e-mail address itself is never written anywhere; the shared folder gets only the short hash.
# The hash is a pseudonym, not a secret: there is no random salt, so a person who can read the shared
# folder and guesses the address can confirm the guess. The project id is part of the hash, so the id
# of one person differs from project to project and cannot be followed across projects or folders.
function Test-PersonIdText([string]$id) {
  return [bool](([string]$id).Trim() -cmatch '^[A-Za-z0-9._-]{6,80}$')
}

# $e: trimmed, lower case. True for an address that does not tell one person from another.
function Test-PlaceholderEmail([string]$e) {
  $d = $e.Substring($e.LastIndexOf('@') + 1).TrimEnd('.')
  if ($d.IndexOf('.') -lt 0) { return $true }
  if ($d -cmatch '(^|\.)example\.(com|org|net)$') { return $true }
  if ($d -cmatch '\.(example|invalid|test|local|localhost|localdomain)$') { return $true }
  return $false
}

function Get-PersonIdFor([string]$explicit, [string]$email, [string]$projectId) {
  $x = ([string]$explicit).Trim()
  if (Test-PersonIdText $x) { return $x.ToLowerInvariant() }
  $e = ([string]$email).Trim().ToLowerInvariant()
  if ($e -cmatch '^[^@\s]+@[^@\s]+$' -and -not (Test-PlaceholderEmail $e)) {
    return ('e-' + (Get-Sha256Hex ('synedria-person:' + ([string]$projectId) + ':' + $e)).Substring(0, 16))
  }
  return ''
}

# $commonDir, $gitDir: the .git folders of the project ('' = look only at the global git config).
function Get-PersonId([string]$explicit, [string]$commonDir, [string]$projectId, [string]$gitDir) {
  if (Test-PersonIdText $explicit) { return (Get-PersonIdFor $explicit '' $projectId) }
  return (Get-PersonIdFor '' (Get-GitUserValue 'email' $commonDir $gitDir) $projectId)
}

# Upper/lower case must not depend on the Windows regional format: two computers must get the same key.
function ConvertTo-PersonKey([string]$name) {
  return (([string]$name).Trim() -replace '\s+', ' ').ToLowerInvariant()
}

# Same person: the same personId, or the same name (records of older versions carry no personId).
# The rule only adds matches: two records with the same name stay the same person, as before.
function Test-SamePerson([string]$idA, [string]$nameA, [string]$idB, [string]$nameB) {
  if ($idA -and $idB -and ($idA -eq $idB)) { return $true }
  $a = ConvertTo-PersonKey $nameA
  return [bool]($a -and ($a -eq (ConvertTo-PersonKey $nameB)))
}

# ---------------- main ----------------

function Invoke-Presence {
  $raw = Read-StdinText
  if (-not $raw -or -not $raw.Trim()) { return $null }
  $in = Get-FlatJson $raw
  $ev = [string]$in['hook_event_name']
  $sid = [string]$in['session_id']
  $cwd = [string]$in['cwd']
  if (-not $sid -or $script:Events -notcontains $ev) { return $null }
  $safeSid = $sid -replace '[^A-Za-z0-9_-]', '_'
  $hostName = [string]$env:COMPUTERNAME
  $statePath = [System.IO.Path]::Combine($script:HomeDir, 'hookstate', ($safeSid + '.json'))
  $state = Get-FlatJson (Read-TextFile $statePath)
  # A state file written by an older version of this hook has no personId key. Such a session counts
  # as not resolved: the project is resolved once more and the id is stored (and written in the record).
  $known = ($state.Count -gt 0 -and [string]$state['cwd'] -eq $cwd -and $state.ContainsKey('personId'))

  if ($ev -eq 'SessionEnd') {
    $rp = [string]$state['recordPath']
    try { if ($rp -and [System.IO.File]::Exists($rp)) { [System.IO.File]::Delete($rp) } } catch { }
    try { if ([System.IO.File]::Exists($statePath)) { [System.IO.File]::Delete($statePath) } } catch { }
    return $null
  }

  # Fast exits (no config, no git): most prompts and turn ends end here.
  if ($ev -ne 'SessionStart' -and $known) {
    if ($state['noRepo'] -eq $true) { return $null }
    $sinceWrite = Get-SecondsSince $state['lastWrite']
    $sinceCheck = Get-SecondsSince $state['lastCheck']
    if ($ev -eq 'Stop' -and $sinceWrite -lt 120) { return $null }
    if ($ev -eq 'UserPromptSubmit' -and $sinceWrite -lt 300 -and $sinceCheck -lt 600) { return $null }
  }

  $cfg = Get-HookConfig
  $script:Debug = [bool]$cfg.debug
  if ($cfg.enabled -eq $false) { return $null }
  $presenceDir = [string]$cfg.presenceDir
  # Drive not there (pCloud not running, USB disk away): do nothing. Never fall back to another folder.
  if ($presenceDir -match '^[A-Za-z]:' -and -not [System.IO.Directory]::Exists($presenceDir.Substring(0, 2) + '\')) {
    if ($script:Debug) { Write-HookLog "$ev $safeSid presence drive not available: $presenceDir" }
    return $null
  }

  # Resolve the project on SessionStart, on first sight, or when the folder changed.
  $resolved = $false
  if ($ev -eq 'SessionStart' -or -not $known) {
    $info = Get-ProjectInfo $cwd
    $resolved = $true
    $state['cwd'] = $cwd
    if (-not $info) {
      $state['noRepo'] = $true
      $state['recordPath'] = ''
      $state['personId'] = ''
      Write-JsonFile $statePath $state
      if ($script:Debug) { Write-HookLog "$ev $safeSid no git repo or no remote: $cwd" }
      return $null
    }
    $state['noRepo'] = $false
    $state['projectId'] = $info.projectId
    $state['project'] = $info.project
    $state['branch'] = $info.branch
    $state['gitDir'] = $info.gitDir
    $state['person'] = Get-PersonName $cfg
    $state['personId'] = Get-PersonId ([string]$cfg.personId) ([string]$info.commonDir) ([string]$info.projectId) ([string]$info.gitDir)
    $state['recordPath'] = [System.IO.Path]::Combine($presenceDir, $info.projectId, ($hostName + '-' + $safeSid + '.json'))
    if (-not $state['startedAt']) { $state['startedAt'] = Get-IsoNow }
    if (-not $state.ContainsKey('warned')) { $state['warned'] = @() }
  }

  $sinceWrite = Get-SecondsSince $state['lastWrite']
  $sinceCheck = Get-SecondsSince $state['lastCheck']
  $needWrite = $false; $needCheck = $false
  if ($ev -eq 'SessionStart') { $needWrite = $true; $needCheck = $true }
  elseif ($ev -eq 'UserPromptSubmit') { $needWrite = ($sinceWrite -ge 300); $needCheck = ($sinceCheck -ge 600) }
  elseif ($ev -eq 'Stop') { $needWrite = ($sinceWrite -ge 120) }
  if ($resolved -and $ev -ne 'SessionStart') { $needWrite = $true }
  if (-not $needWrite -and -not $needCheck) { Write-JsonFile $statePath $state; return $null }

  if ($needWrite) {
    if (-not $resolved -and $state['gitDir']) { $state['branch'] = Get-GitBranch ([string]$state['gitDir']) }
    $rec = [ordered]@{
      v         = 1
      app       = 'synedria'
      name      = [string]$state['person']
      host      = $hostName
      sessionId = $sid
      project   = [string]$state['project']
      branch    = [string]$state['branch']
      startedAt = [string]$state['startedAt']
      lastSeen  = (Get-IsoNow)
      event     = $ev
    }
    if ($state['personId']) { $rec['personId'] = [string]$state['personId'] }
    Write-JsonFile ([string]$state['recordPath']) $rec
    $state['lastWrite'] = Get-IsoNow
  }

  $result = $null
  if ($needCheck) {
    $state['lastCheck'] = Get-IsoNow
    $result = Get-PresenceWarnings $cfg $state $hostName $sid ($ev -eq 'SessionStart')
  }
  Write-JsonFile $statePath $state
  if ($script:Debug) { Write-HookLog ("$ev $safeSid project=" + $state['project'] + " write=$needWrite check=$needCheck warn=" + [bool]$result) }
  if (-not $result) { return $null }

  $out = [ordered]@{ systemMessage = $result.message }
  if ($ev -eq 'SessionStart' -or $ev -eq 'UserPromptSubmit') {
    $out.hookSpecificOutput = [ordered]@{ hookEventName = $ev; additionalContext = $result.context }
  }
  return $out
}

function Get-PresenceWarnings([hashtable]$cfg, [hashtable]$state, [string]$hostName, [string]$sid, [bool]$warnAll) {
  $dir = [System.IO.Path]::Combine([string]$cfg.presenceDir, [string]$state['projectId'])
  if (-not [System.IO.Directory]::Exists($dir)) { return $null }
  $me = [string]$state['person']
  $myId = [string]$state['personId']
  $fresh = New-Object System.Collections.Generic.List[object]
  $recent = New-Object System.Collections.Generic.List[object]
  $freshMin = [double]$cfg.freshMinutes
  $recentMin = [double]$cfg.recentHours * 60
  $ignoreMin = [double]$cfg.ignoreHours * 60
  $files = @()
  try { $files = [System.IO.Directory]::GetFiles($dir, '*.json') } catch { }
  foreach ($f in $files) {
    if ($f -eq [string]$state['recordPath']) { continue }
    $r = Get-FlatJson (Read-TextFile $f)
    $seen = ConvertTo-UtcDate $r['lastSeen']
    if (-not $seen) { continue }
    $age = ($script:Now - $seen).TotalMinutes
    if ($age -lt 0) { $age = 0 }
    if ($age -gt $ignoreMin) {
      # Prune old records (only our own small files, only when both the content and the file are old).
      try { if (($script:Now - [System.IO.File]::GetLastWriteTimeUtc($f)).TotalMinutes -gt $ignoreMin) { [System.IO.File]::Delete($f) } } catch { }
      continue
    }
    $rHost = [string]$r['host']
    $rSid = [string]$r['sessionId']
    $rName = [string]$r['name']
    if ($rHost -eq $hostName -and $rSid -eq $sid) { continue }
    $samePerson = Test-SamePerson $myId $me ([string]$r['personId']) $rName
    # Another session of the same person on the same computer: normal (parallel sessions, worktrees).
    if ($samePerson -and $rHost -eq $hostName) { continue }
    $item = @{ name = $rName; host = $rHost; age = $age; self = $samePerson; key = ($rHost + '|' + $rSid) }
    if ($age -le $freshMin) { $fresh.Add($item) } elseif ($age -le $recentMin) { $recent.Add($item) }
  }

  $warned = @()
  foreach ($x in @($state['warned'])) { if ($x) { $warned += [string]$x } }
  $toWarn = @()
  foreach ($x in $fresh) { if ($warnAll -or ($warned -notcontains $x.key)) { $toWarn += $x } }
  if ($toWarn.Count -eq 0) { return $null }

  Import-HookStrings ([string]$cfg.language)
  $msgs = @(); $ctx = @()
  foreach ($w in $toWarn) {
    $ago = Get-AgoText $w.age
    $mins = [int][Math]::Floor($w.age)
    if ($w.self) {
      $msgs += (Format-HookText 'hook.self' @{ host = $w.host; ago = $ago; project = $state['project'] })
      $ctx += ('the same user has another open Claude Code session in this project on computer ' + $w.host + ', last activity ' + $mins + ' min ago')
    } else {
      $msgs += (Format-HookText 'hook.other' @{ person = $w.name; host = $w.host; ago = $ago; project = $state['project'] })
      $ctx += ($w.name + ' is also working in this project on computer ' + $w.host + ', last activity ' + $mins + ' min ago')
    }
    if ($warned -notcontains $w.key) { $warned += $w.key }
  }
  $state['warned'] = $warned
  $context = 'Synedria presence check for the project "' + $state['project'] + '": ' + ($ctx -join '; ') +
    '. Tell the user about this in one short sentence at the start of your next reply, in the language they write in, and suggest they coordinate before changing the same files.'
  if ($recent.Count -gt 0) {
    $parts = @()
    foreach ($x in $recent) { $parts += ($x.name + ' on ' + $x.host + ' ' + [int]$x.age + ' min ago') }
    $context += ' Also active earlier (for information only): ' + ($parts -join '; ') + '.'
  }
  return @{ message = ($msgs -join "`n"); context = $context }
}

# When the app dot-sources this file (to reuse the project id functions), do not run.
if ($MyInvocation.InvocationName -ne '.') {
  try {
    $out = Invoke-Presence
    if ($out) { [Console]::Out.Write((ConvertTo-HookJson $out)) }
  } catch {
    Write-HookLog ('ERROR ' + $_.Exception.Message + ' @ line ' + $_.InvocationInfo.ScriptLineNumber)
  }
  exit 0
}
