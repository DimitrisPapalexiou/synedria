# common.ps1 - shared helpers for Synedria.
# ASCII only. Target: Windows PowerShell 5.1.

$script:SynVersion = '0.9.3-dev'
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:Inv = [System.Globalization.CultureInfo]::InvariantCulture

# ---------- paths ----------

# Home of Synedria data on this computer. SYNEDRIA_HOME overrides it (tests).
function Get-SynHome {
  if ($env:SYNEDRIA_HOME) { return $env:SYNEDRIA_HOME }
  return (Join-Path $env:LOCALAPPDATA 'Synedria')
}

function Initialize-SynDir([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { New-Item -ItemType Directory -Force -Path $path | Out-Null }
  return $path
}

function Get-SynSubDir([string]$name) { return (Initialize-SynDir (Join-Path (Get-SynHome) $name)) }

# ~/.claude (CLAUDE_CONFIG_DIR is respected, like Claude Code does)
function Get-ClaudeDir {
  if ($env:CLAUDE_CONFIG_DIR) { return $env:CLAUDE_CONFIG_DIR }
  return (Join-Path $env:USERPROFILE '.claude')
}

# SYNEDRIA_CLAUDE_SETTINGS overrides the settings file (tests use a copy).
function Get-ClaudeSettingsPath {
  if ($env:SYNEDRIA_CLAUDE_SETTINGS) { return $env:SYNEDRIA_CLAUDE_SETTINGS }
  return (Join-Path (Get-ClaudeDir) 'settings.json')
}

function Get-ClaudeProjectsRoot {
  if ($env:SYNEDRIA_PROJECTS_ROOT) { return $env:SYNEDRIA_PROJECTS_ROOT }
  return (Join-Path (Get-ClaudeDir) 'projects')
}

# Claude Code folder name rule: every char that is not [A-Za-z0-9] becomes '-'.
function Get-ClaudeFolderName([string]$path) {
  if (-not $path) { return '' }
  return ($path.TrimEnd('\', '/') -replace '[^A-Za-z0-9]', '-')
}

# ---------- text and json files ----------

function Read-SynText([string]$path) {
  # ReadAllText detects a BOM if there is one, else reads UTF-8.
  return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}

function Write-SynText([string]$path, [string]$text) {
  $dir = Split-Path -Parent $path
  if ($dir) { Initialize-SynDir $dir | Out-Null }
  [System.IO.File]::WriteAllText($path, $text, $script:Utf8NoBom)
}

# Returns $null if the file is missing or empty. Throws if the JSON is invalid.
function Read-SynJson([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { return $null }
  $t = Read-SynText $path
  if (-not $t -or -not $t.Trim()) { return $null }
  return (ConvertFrom-Json -InputObject $t)
}

function Write-SynJson([string]$path, $obj) {
  Write-SynText $path ((ConvertTo-SynJson $obj) + "`n")
}

# Puts the finished file $new in the place of $target in one step. An antivirus or an indexer can hold a file for a
# moment: up to 3 attempts. It stops at once when a file is missing: then there is nothing to try again.
function Set-SynFileInPlace([string]$new, [string]$target) {
  for ($try = 1; $true; $try++) {
    try { [System.IO.File]::Replace($new, $target, [System.Management.Automation.Language.NullString]::Value, $true); return }
    catch {
      if ($try -ge 3 -or -not (Test-Path -LiteralPath $target -PathType Leaf) -or -not (Test-Path -LiteralPath $new -PathType Leaf)) { throw }
      Start-Sleep -Milliseconds (300 * $try)
    }
  }
}

# Writes JSON so that the file is always complete: a new file next to it, on the disk, then an exchange.
# For a file that must survive a power cut (the record that "Undo" reads).
function Write-SynJsonSafe([string]$path, $obj) {
  $tmp = $path + '.tmp'
  $b = $script:Utf8NoBom.GetBytes((ConvertTo-SynJson $obj) + "`n")
  $fs = New-Object System.IO.FileStream($tmp, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
  try { $fs.Write($b, 0, $b.Length); $fs.Flush($true) } finally { $fs.Close() }
  if (Test-Path -LiteralPath $path -PathType Leaf) {
    try { Set-SynFileInPlace $tmp $path; return }
    catch { if (Test-Path -LiteralPath $path -PathType Leaf) { throw } }
  }
  [System.IO.File]::Move($tmp, $path)
}

# Copy a file into the backups folder. Returns the backup path, or '' if the file does not exist.
function Backup-SynFile([string]$path, [string]$tag) {
  if (-not (Test-Path -LiteralPath $path)) { return '' }
  $dir = Get-SynSubDir 'backups'
  $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
  $name = '{0}-{1}-{2}' -f $stamp, $tag, (Split-Path -Leaf $path)
  $dst = Join-Path $dir $name
  Copy-Item -LiteralPath $path -Destination $dst -Force
  return $dst
}

# ---------- JSON writer ----------
# PowerShell 5.1 ConvertTo-Json has odd indentation, depth limits and culture issues.
# This writer gives stable 2-space JSON. -AsciiOnly escapes every non-ASCII char as \uXXXX.

$script:JsonEscapeRx = New-Object System.Text.RegularExpressions.Regex('[\x00-\x1f"\\\u2028\u2029]')
$script:JsonEscapeAsciiRx = New-Object System.Text.RegularExpressions.Regex('[\x00-\x1f"\\\u007f-\uffff]')
$script:JsonEscapeEval = [System.Text.RegularExpressions.MatchEvaluator] {
  param($m)
  $c = [int][char]$m.Value
  switch ($c) {
    34 { return '\"' }
    92 { return '\\' }
    8 { return '\b' }
    9 { return '\t' }
    10 { return '\n' }
    12 { return '\f' }
    13 { return '\r' }
  }
  return ('\u{0:x4}' -f $c)
}

function ConvertTo-SynJsonString([string]$s, [bool]$ascii) {
  $rx = $script:JsonEscapeRx
  if ($ascii) { $rx = $script:JsonEscapeAsciiRx }
  return '"' + $rx.Replace($s, $script:JsonEscapeEval) + '"'
}

function Add-SynJsonValue($sb, $v, [int]$level, [bool]$compress, [bool]$ascii) {
  if ($null -eq $v) { [void]$sb.Append('null'); return }
  if ($v -is [System.Management.Automation.PSObject] -and -not ($v -is [System.Management.Automation.PSCustomObject])) {
    $v = $v.PSObject.BaseObject
  }
  if ($v -is [string]) { [void]$sb.Append((ConvertTo-SynJsonString $v $ascii)); return }
  if ($v -is [char]) { [void]$sb.Append((ConvertTo-SynJsonString ([string]$v) $ascii)); return }
  if ($v -is [bool]) { if ($v) { [void]$sb.Append('true') } else { [void]$sb.Append('false') }; return }
  if ($v -is [datetime]) { [void]$sb.Append((ConvertTo-SynJsonString ($v.ToUniversalTime().ToString('o')) $ascii)); return }
  if ($v -is [double] -or $v -is [single]) {
    if ([double]::IsNaN($v) -or [double]::IsInfinity($v)) { [void]$sb.Append('null') } else { [void]$sb.Append(([double]$v).ToString('R', $script:Inv)) }
    return
  }
  if ($v -is [int] -or $v -is [long] -or $v -is [decimal] -or $v -is [int16] -or $v -is [byte] -or $v -is [uint32] -or $v -is [uint64] -or $v -is [uint16] -or $v -is [sbyte]) {
    [void]$sb.Append($v.ToString($script:Inv)); return
  }
  if ($v -is [enum]) { [void]$sb.Append((ConvertTo-SynJsonString ([string]$v) $ascii)); return }

  $nl = "`n"; $pad = ''; $padIn = ''; $sep = ': '
  if ($compress) { $nl = ''; $sep = ':' } else { $pad = '  ' * $level; $padIn = '  ' * ($level + 1) }

  if ($v -is [System.Collections.IDictionary]) {
    $keys = @($v.Keys)
    if ($keys.Count -eq 0) { [void]$sb.Append('{}'); return }
    [void]$sb.Append('{').Append($nl)
    $i = 0
    foreach ($k in $keys) {
      if ($i -gt 0) { [void]$sb.Append(',').Append($nl) }
      [void]$sb.Append($padIn).Append((ConvertTo-SynJsonString ([string]$k) $ascii)).Append($sep)
      Add-SynJsonValue $sb $v[$k] ($level + 1) $compress $ascii
      $i++
    }
    [void]$sb.Append($nl).Append($pad).Append('}')
    return
  }
  if ($v -is [System.Management.Automation.PSCustomObject]) {
    $props = New-Object System.Collections.Generic.List[object]
    foreach ($pp in $v.PSObject.Properties) {
      if ($pp.MemberType -eq 'NoteProperty' -or $pp.MemberType -eq 'Property') { $props.Add($pp) }
    }
    if ($props.Count -eq 0) { [void]$sb.Append('{}'); return }
    [void]$sb.Append('{').Append($nl)
    $i = 0
    foreach ($p in $props) {
      if ($i -gt 0) { [void]$sb.Append(',').Append($nl) }
      [void]$sb.Append($padIn).Append((ConvertTo-SynJsonString ([string]$p.Name) $ascii)).Append($sep)
      Add-SynJsonValue $sb $p.Value ($level + 1) $compress $ascii
      $i++
    }
    [void]$sb.Append($nl).Append($pad).Append('}')
    return
  }
  if ($v -is [System.Collections.IEnumerable]) {
    $items = @($v)
    if ($items.Count -eq 0) { [void]$sb.Append('[]'); return }
    [void]$sb.Append('[').Append($nl)
    $i = 0
    foreach ($it in $items) {
      if ($i -gt 0) { [void]$sb.Append(',').Append($nl) }
      [void]$sb.Append($padIn)
      Add-SynJsonValue $sb $it ($level + 1) $compress $ascii
      $i++
    }
    [void]$sb.Append($nl).Append($pad).Append(']')
    return
  }
  [void]$sb.Append((ConvertTo-SynJsonString ([string]$v) $ascii))
}

function ConvertTo-SynJson {
  param($InputObject, [switch]$Compress, [switch]$AsciiOnly)
  $sb = New-Object System.Text.StringBuilder
  Add-SynJsonValue $sb $InputObject 0 ([bool]$Compress) ([bool]$AsciiOnly)
  return $sb.ToString()
}

# Set or add a property on a PSCustomObject (objects from ConvertFrom-Json).
function Set-SynProp($obj, [string]$name, $value) {
  if ($obj.PSObject.Properties[$name]) { $obj.$name = $value }
  else { $obj | Add-Member -NotePropertyName $name -NotePropertyValue $value }
}

function Remove-SynProp($obj, [string]$name) {
  if ($obj.PSObject.Properties[$name]) { $obj.PSObject.Properties.Remove($name) }
}

function Get-SynProp($obj, [string]$name, $default = $null) {
  if ($null -eq $obj) { return $default }
  $p = $obj.PSObject.Properties[$name]
  if ($p -and $null -ne $p.Value) { return $p.Value }
  return $default
}

# ---------- config ----------

# The folder used while the person has not chosen one: a folder of this computer only.
# It is never a guess about a cloud drive and never a folder at the root of a drive. An earlier
# version proposed 'P:\_synedria-presence' whenever a P: drive existed; that sent a second computer
# to a different folder than the first one. The shared folder is chosen in the setup (which looks
# for a folder that is already in use, see Get-SynFolderCandidates) or set by hand in config.json.
# A config that already holds a presenceDir is not affected.
function Get-SynDefaultPresenceDir {
  return (Join-Path $env:USERPROFILE 'Synedria\presence')
}

function Get-SynConfigPath { return (Join-Path (Get-SynHome) 'config.json') }

# Returns an ordered hashtable with all keys filled.
function Get-SynConfig {
  $cfg = [ordered]@{
    presenceDir  = ''
    transferDir  = ''
    personName   = ''
    personId     = ''
    language     = ''
    freshMinutes = 15
    recentHours  = 2
    ignoreHours  = 24
    codeRoot     = 'C:\dev'
    port         = 4747
    debug        = $false
    wizardDone   = $false
    workMode     = ''
    serverHost        = ''
    serverCodeRoot    = ''
    serverTransferDir = ''
    serverSource2     = ''
    serverTarget2     = ''
    serverStartUrl    = ''
  }
  $file = $null
  try { $file = Read-SynJson (Get-SynConfigPath) } catch { $file = $null }
  if ($file) {
    foreach ($k in @($cfg.Keys)) {
      $p = $file.PSObject.Properties[$k]
      if ($p -and $null -ne $p.Value -and "$($p.Value)" -ne '') { $cfg[$k] = $p.Value }
    }
  }
  if (-not $cfg.presenceDir) { $cfg.presenceDir = Get-SynDefaultPresenceDir }
  return $cfg
}

# The presenceDir written in config.json ('' when the file has none). Get-SynConfig fills the default
# at read time, so only the raw file tells whether a folder was chosen.
function Get-SynStoredPresenceDir {
  $raw = $null
  try { $raw = Read-SynJson (Get-SynConfigPath) } catch { $raw = $null }
  return ([string](Get-SynProp $raw 'presenceDir' '')).Trim()
}

function Test-SynDefaultPresenceDir([string]$path) {
  $a = ([string]$path).Trim().TrimEnd('\', '/')
  $b = ([string](Get-SynDefaultPresenceDir)).TrimEnd('\', '/')
  return [bool]($a -and ($a -ieq $b))
}

# Writes config.json. The automatic default folder is never written as if the person chose it:
# when the file holds no presenceDir and $cfg carries the default (filled in by Get-SynConfig),
# presenceDir stays '' in the file. Otherwise one save of another value (the language, at the first
# load of the page) made the setup show the folder of this computer as "already chosen" and the
# shared folder that is in use was not proposed.
# -FolderChosen: the caller writes a folder the person chose (the folder step of the setup).
function Save-SynConfig($cfg, [switch]$FolderChosen) {
  Initialize-SynDir (Get-SynHome) | Out-Null
  # A config.json that exists but cannot be read (a typing error in a manual edit, for example "D:\Projects"
  # with one backslash) is never written over: every setting in it would be lost. A copy goes to the
  # backups folder, and the page says so (GET /api/config: configBroken).
  if (Test-SynConfigBroken) {
    $bk = Backup-SynBrokenConfig
    Write-SynLog 'actions.log' ('config.json cannot be read: not saved, a copy is in ' + $bk)
    return
  }
  $out = $cfg
  if (-not $FolderChosen -and (Test-SynDefaultPresenceDir ([string]$cfg['presenceDir'])) -and -not (Get-SynStoredPresenceDir)) {
    $out = [ordered]@{}
    foreach ($k in @($cfg.Keys)) { $out[$k] = $cfg[$k] }
    $out['presenceDir'] = ''
  }
  Write-SynJson (Get-SynConfigPath) $out
}

# True when config.json exists, is not empty and is not valid JSON.
function Test-SynConfigBroken {
  $p = Get-SynConfigPath
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $false }
  try { $null = Read-SynJson $p; return $false } catch { return $true }
}

# A copy of a config.json that cannot be read, in the backups folder: one copy per content (the name has
# the start of its SHA-256). Returns the path of the copy ('' when it could not be made).
function Backup-SynBrokenConfig {
  $p = Get-SynConfigPath
  try {
    $hash = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant().Substring(0, 12)
    $dst = Join-Path (Get-SynSubDir 'backups') ('config-broken-' + $hash + '.json')
    if (-not (Test-Path -LiteralPath $dst)) { [System.IO.File]::Copy($p, $dst, $false) }
    return $dst
  } catch { return '' }
}

# The message of every action that would have to save while config.json cannot be read. It names the copy
# only when there is one.
function Get-SynConfigBrokenMessage {
  $bk = Backup-SynBrokenConfig
  $vars = @{ path = (Get-SynConfigPath); backup = $bk }
  if ($bk) { return @{ key = 'config.err.broken'; vars = $vars } }
  return @{ key = 'config.err.brokenNoCopy'; vars = $vars }
}

# POST /api/config: changes the given keys and saves. Returns the config as Get-SynConfig reads it,
# plus the list of values that were not accepted.
function Set-SynConfigFromBody($body) {
  $cfg = Get-SynConfig
  $rejected = @()
  foreach ($k in 'presenceDir', 'transferDir', 'personName', 'language') {
    $p = $body.PSObject.Properties[$k]
    if ($p) { $cfg[$k] = ([string]$p.Value).Trim() }
  }
  # The folder of the projects (the field on the Status page): a full path of a folder that exists.
  $p = $body.PSObject.Properties['codeRoot']
  if ($p) {
    $v = ([string]$p.Value).Trim()
    if ($v.Length -gt 3) { $v = $v.TrimEnd('\', '/') }
    if ($v -match '^([A-Za-z]:\\|\\\\)' -and $v.IndexOfAny([System.IO.Path]::GetInvalidPathChars()) -lt 0 -and (Test-Path -LiteralPath $v -PathType Container)) { $cfg.codeRoot = $v }
    else { $rejected += 'codeRoot' }
  }
  # personId: empty (work it out from the git e-mail) or a valid id. Anything else is not saved.
  $p = $body.PSObject.Properties['personId']
  if ($p) {
    $id = ([string]$p.Value).Trim()
    if (-not $id -or (Test-SynPersonIdText $id)) { $cfg.personId = $id } else { $rejected += 'personId' }
  }
  foreach ($k in 'freshMinutes', 'recentHours', 'ignoreHours') {
    $p = $body.PSObject.Properties[$k]
    if ($p) {
      $n = 0
      if ([int]::TryParse([string]$p.Value, [ref]$n) -and $n -gt 0) { $cfg[$k] = $n }
    }
  }
  $p = $body.PSObject.Properties['debug']
  if ($p) { $cfg.debug = [bool]$p.Value }
  $p = $body.PSObject.Properties['wizardDone']
  if ($p) { $cfg.wizardDone = ($p.Value -eq $true) }
  $p = $body.PSObject.Properties['workMode']
  if ($p) {
    $wm = ([string]$p.Value).Trim()
    if (@('one', 'many', 'team', '') -contains $wm) { $cfg.workMode = $wm }
  }
  if ($cfg.language -and -not (Test-SynLanguageCode $cfg.language)) { $cfg.language = '' }
  # Nothing is saved over a config.json that cannot be read (see Save-SynConfig).
  $broken = Test-SynConfigBroken
  Save-SynConfig $cfg
  # Keep the copy of the locales used by the hook up to date.
  if (Get-Command Copy-SynHookFiles -ErrorAction SilentlyContinue) {
    Copy-SynHookFiles -RepoDir (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) -LocalesOnly
  }
  $backup = ''
  if ($broken) { $backup = Backup-SynBrokenConfig }
  return [ordered]@{ config = (Get-SynConfig); rejected = $rejected; broken = $broken; backup = $backup }
}

# Same rule as the hook (Get-PersonIdFor): letters, digits, . _ -, 6 to 80 characters.
function Test-SynPersonIdText([string]$id) {
  return [bool](([string]$id).Trim() -cmatch '^[A-Za-z0-9._-]{6,80}$')
}

# ---------- state (values to restore later) ----------

function Get-SynStatePath { return (Join-Path (Get-SynHome) 'state.json') }

function Get-SynState {
  $s = $null
  try { $s = Read-SynJson (Get-SynStatePath) } catch { $s = $null }
  if (-not $s) { $s = [pscustomobject]@{} }
  return $s
}

function Save-SynState($state) { Write-SynJson (Get-SynStatePath) $state }

# ---------- external programs ----------
# In Windows PowerShell 5.1, "exe 2>$null" THROWS when $ErrorActionPreference is Stop
# and the program writes to stderr. Always call programs through this helper.
function Invoke-SynExe([string]$exe, [string[]]$argList) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $out = @()
  $code = -1
  try {
    $out = @(& $exe @argList 2>$null)
    $code = $LASTEXITCODE
  } catch {
    $out = @()
    $code = -1
  } finally {
    $ErrorActionPreference = $old
  }
  return [pscustomobject]@{ code = $code; lines = $out; text = (($out | ForEach-Object { [string]$_ }) -join "`n") }
}

# ---------- misc ----------

# Folders directly under the code folder (Move tab, and "Open a file": choose where a project is). Read only.
function Get-SynCodeFolders {
  $root = [string](Get-SynConfig).codeRoot
  $list = @()
  if ($root -and (Test-Path -LiteralPath $root)) {
    $list = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { -not $_.Name.StartsWith('.') } | Sort-Object Name | ForEach-Object { $_.FullName })
  }
  return @{ root = $root; folders = $list }
}

function Get-SynNowIso { return (Get-Date).ToUniversalTime().ToString('o') }

function Test-SynClaudeRunning {
  # Desktop app (Claude.exe) and Claude Code CLI (claude.exe) have the same process name.
  return [bool](Get-Process -Name 'claude' -ErrorAction SilentlyContinue)
}

function Write-SynLog([string]$file, [string]$msg) {
  try {
    $dir = Get-SynSubDir 'logs'
    $p = Join-Path $dir $file
    if ((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p).Length -gt 1MB)) {
      Move-Item -LiteralPath $p -Destination ($p + '.old') -Force
    }
    [System.IO.File]::AppendAllText($p, ((Get-Date).ToString('s') + ' ' + $msg + "`r`n"), $script:Utf8NoBom)
  } catch { }
}

# ---------- languages ----------
# Every locales\<code>.json is one language. Its own name is the key meta.language.
# A new file appears in the language list by itself (reload the page).
# True when locales\<code>.json exists in the repo (any language someone added, for example de or pt-BR).
function Test-SynLanguageCode([string]$code) {
  if (-not $code -or $code -cnotmatch '^[a-z]{2,3}(-([A-Z]{2}|[A-Z][a-z]{3}))?$') { return $false }
  $dir = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'locales'
  return (Test-Path -LiteralPath (Join-Path $dir ($code + '.json')))
}

function Get-SynLanguages([string]$dir) {
  $list = New-Object System.Collections.Generic.List[object]
  foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
    $code = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
    if ($code -cnotmatch '^[a-z]{2,3}(-([A-Z]{2}|[A-Z][a-z]{3}))?$') { continue }
    $o = $null
    try { $o = Read-SynJson $f.FullName } catch { $o = $null }
    if (-not $o) { continue }
    $name = [string](Get-SynProp $o 'meta.language' '')
    if (-not $name) { $name = $code }
    $mt = $false
    if ((Get-SynProp $o 'meta.machineTranslated' $false) -eq $true) { $mt = $true }
    $list.Add([ordered]@{ code = $code; name = $name; machineTranslated = $mt })
  }
  # English first (the base language and the default), Greek second, then the others by code.
  $first = @('en', 'el')
  $sorted = @($list | Sort-Object @{ Expression = { $i = [Array]::IndexOf($first, [string]$_['code']); if ($i -lt 0) { 99 } else { $i } } }, @{ Expression = { [string]$_['code'] } })
  return @{ ok = $true; languages = $sorted }
}
