# retention.ps1 - the automatic deletion of old conversations by Claude Code (cleanupPeriodDays in ~/.claude/settings.json).
# Shows how many conversations of this computer pass the limit soon, and raises the limit with one click.
# ASCII only. Target: Windows PowerShell 5.1.
#
# The rule (https://code.claude.com/docs/en/settings-reference#cleanupperioddays and
# https://code.claude.com/docs/en/claude-directory#cleaned-up-automatically, read 23 Dec 2026):
#   - The deletion runs in the background after a session starts. Default 30 days, a whole number, at least 1.
#   - A value that is not valid (0, a text), or a settings.json that cannot be read, pauses the deletion.
#   - Claude Code 2.1.248 or newer keeps a conversation that started or was last continued in Claude Desktop, unless
#     desktopSessionCleanupPeriodDays sets a limit (then the longer of the two counts), or managed settings
#     set cleanupPeriodDays.
#   - Managed settings win over every other file. A settings file of a project wins over the file of the person: when a
#     session starts in that project, its value counts for the conversations of ALL projects. So the smallest value of the
#     known projects is the limit here. On Windows both files are read from the folder where the session starts.
# The documentation does not say which date counts. Claude Code 2.1.337 compares the "last modified" time of the .jsonl
# file, and it reads "entrypoint" in the first and the last 64 KB to know if Claude Desktop wrote the conversation.
# Only the one key is read out of a settings file. No other value goes into an answer, a message or a log.

$script:SynKeepDays = 3650
$script:SynKeepDefault = 30
$script:SynKeepSoon = 14
$script:SynKeepDesktopFrom = '2.1.248'
$script:RxSynEntrypoint = New-Object System.Text.RegularExpressions.Regex('"entrypoint"\s*:\s*"([^"]*)"')
$script:RxSynDesktopEntry = '^(claude-desktop(-3p)?|local[-_]agent)\z'

# The value of a top-level key that is a number of days. valid: a whole number, $min or more.
function Get-SynDaysValue([string]$text, [string]$key, [int]$min) {
  $r = @{ has = $false; raw = ''; valid = $false; days = [double]0 }
  $top = Get-SynJsonTop $text
  if (-not $top.ContainsKey($key)) { return $r }
  $r.has = $true
  $r.raw = $text.Substring($top[$key][0], $top[$key][1])
  $n = [double]0
  if ($r.raw -match '\A-?\d+(\.\d+)?([eE][+-]?\d+)?\z' -and [double]::TryParse($r.raw, [System.Globalization.NumberStyles]::Float, $script:Inv, [ref]$n)) {
    $r.days = $n
    $r.valid = ($n -ge $min -and $n -eq [Math]::Floor($n) -and -not [double]::IsInfinity($n))
  }
  return $r
}

# settings.json of the person, as text and as the bytes on the disk. error: 'missing' (also an empty file), 'locked' (the
# file does not open: another program, no permission) or 'unreadable' (its contents).
function Read-SynSettingsText {
  $r = @{ path = (Get-ClaudeSettingsPath); error = ''; text = ''; bytes = $null; bom = $false }
  if (-not (Test-Path -LiteralPath $r.path)) { $r.error = 'missing'; return $r }
  try { $r.bytes = [System.IO.File]::ReadAllBytes($r.path) } catch { $r.error = 'locked'; return $r }
  try {
    $b = $r.bytes
    $r.bom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
    $skip = $(if ($r.bom) { 3 } else { 0 })
    # Strict: a file in another encoding must not lose a character.
    $r.text = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($b, $skip, $b.Length - $skip)
    if (-not $r.text.Trim()) { $r.error = 'missing'; return $r }
    # The same reader as the presence check and Remote Control, and the stricter one that finds the place of a key.
    if ((Read-SynClaudeSettings).error) { throw 'not valid' }
    $null = Get-SynJsonTop $r.text
  } catch { $r.error = 'unreadable' }
  return $r
}

# cleanupPeriodDays of an organization: the first source that sets it, in the order of Claude Code (server, HKLM, file, HKCU).
# SYNEDRIA_MANAGED_DIR (tests): this folder in the place of C:\Program Files\ClaudeCode, and no registry.
function Get-SynManagedDays {
  $texts = New-Object System.Collections.Generic.List[string]
  $dir = [string]$env:SYNEDRIA_MANAGED_DIR
  $reg = {
    param($root)
    try { return [string](Get-ItemProperty -LiteralPath ($root + '\SOFTWARE\Policies\ClaudeCode') -Name 'Settings' -ErrorAction Stop).Settings } catch { return '' }
  }
  try { $texts.Add((Read-SynText (Join-Path (Split-Path -Parent (Get-ClaudeSettingsPath)) 'remote-settings.json'))) } catch { }
  if (-not $dir) { $texts.Add((& $reg 'HKLM:')) }
  $base = $dir
  if (-not $base) { $base = Join-Path ([string]$env:ProgramFiles) 'ClaudeCode' }
  # A later file of managed-settings.d wins over an earlier one and over managed-settings.json.
  $files = @(Get-ChildItem -LiteralPath (Join-Path $base 'managed-settings.d') -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending | ForEach-Object { $_.FullName })
  foreach ($f in $files + @(Join-Path $base 'managed-settings.json')) { try { $texts.Add((Read-SynText $f)) } catch { } }
  if (-not $dir) { $texts.Add((& $reg 'HKCU:')) }
  foreach ($t in $texts) {
    if (-not $t) { continue }
    try { $v = Get-SynDaysValue $t 'cleanupPeriodDays' 1 } catch { continue }
    if ($v.valid) { return $v.days }
  }
  return $null
}

# What the counting needs from one conversation. desk: it started in Claude Desktop, or was last continued there (the rule
# of Claude Code). cwd: the folder where it started. Kept in a cache by size and date: the file is read once.
function Get-SynKeepFacts($f, $cache, $newCache) {
  $hit = $cache[$f.FullName]
  if ($hit -and [int64]$hit.len -eq $f.Length -and [int64]$hit.ticks -eq $f.LastWriteTimeUtc.Ticks) { $newCache[$f.FullName] = $hit; return $hit }
  $x = [pscustomobject][ordered]@{ len = $f.Length; ticks = $f.LastWriteTimeUtc.Ticks; desk = $false; cwd = '' }
  try {
    $fs = Open-SynSharedRead $f.FullName
    try {
      $buf = New-Object byte[] 65536
      foreach ($part in 'head', 'tail') {
        if ($part -eq 'tail') { [void]$fs.Seek([Math]::Max([int64]0, $fs.Length - $buf.Length), [System.IO.SeekOrigin]::Begin) }
        $n = 0
        while ($n -lt $buf.Length) { $k = $fs.Read($buf, $n, $buf.Length - $n); if ($k -le 0) { break }; $n += $k }
        $text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
        if ($part -eq 'head') { $m = $script:RxCwd.Match($text); if ($m.Success) { $x.cwd = ConvertFrom-SynJsonFragment $m.Groups[1].Value } }
        $found = $script:RxSynEntrypoint.Matches($text)
        if ($found.Count -eq 0) { continue }
        $m = $found[0]
        if ($part -eq 'tail') { $m = $found[$found.Count - 1] }
        if ($m.Groups[1].Value -match $script:RxSynDesktopEntry) { $x.desk = $true }
      }
    } finally { $fs.Close() }
  } catch { return $x }
  $newCache[$f.FullName] = $x
  return $x
}

# The value of a project: settings.local.json wins over settings.json. $null when none is there. The folder comes from a
# conversation, which can come from another person: only a folder of a drive, never a network path (\\server\...).
function Get-SynProjectDays([string]$cwd) {
  if ($cwd -notmatch '\A([A-Za-z]:[\\/]|/(?![/\\]))') { return $null }
  foreach ($name in 'settings.local.json', 'settings.json') {
    try {
      $p = [System.IO.Path]::Combine($cwd, '.claude', $name)
      if (-not [System.IO.File]::Exists($p) -or (Test-SynSamePath $p (Get-ClaudeSettingsPath))) { continue }
      $v = Get-SynDaysValue (Read-SynText $p) 'cleanupPeriodDays' 1
      if ($v.valid) { return @{ days = $v.days; path = $p } }
    } catch { }
  }
  return $null
}

function Test-SynOlderVersion([string]$have, [string]$than) {
  try { return ([version]$have -lt [version]$than) } catch { return $false }
}

# Read only. state: ok, managed, invalid (the value is not valid), unreadable or locked (settings.json).
#   days: the value of the person (or of the organization). limit: the one that counts; smaller when a known project has a
#   smaller value (projectFile).
#   over: conversations older than the limit. soon: they pass it in the next 14 days, the first one at firstAt.
#   kept: they pass it too, but Claude Desktop wrote them and Claude Code keeps them.
function Get-SynRetention($ClaudeVersion) {
  $s = Read-SynSettingsText
  $r = [ordered]@{
    ok = $true; state = 'ok'; days = [double]$script:SynKeepDefault; isSet = $false; target = $script:SynKeepDays; soonDays = $script:SynKeepSoon
    limit = [double]0; projectFile = ''; settingsPath = $s.path; total = 0; over = 0; soon = 0; firstAt = ''; kept = 0; canRaise = $false; canUndo = $false
  }
  $desktopDays = [double]0
  if ($s.error -eq 'unreadable' -or $s.error -eq 'locked') { $r.state = $s.error }
  elseif (-not $s.error) {
    $v = Get-SynDaysValue $s.text 'cleanupPeriodDays' 1
    $r.isSet = $v.has
    if ($v.valid) { $r.days = $v.days } elseif ($v.has) { $r.state = 'invalid' }
    $d = Get-SynDaysValue $s.text 'desktopSessionCleanupPeriodDays' 0
    if ($d.valid) { $desktopDays = $d.days }
    $r.canUndo = [bool]((Get-SynKeepSaved) -and $v.raw -eq [string]$script:SynKeepDays)
  }
  $managed = Get-SynManagedDays
  if ($null -ne $managed) { $r.state = 'managed'; $r.days = $managed; $r.canUndo = $false }
  $r.canRaise = (($r.state -eq 'ok' -and $r.days -lt $script:SynKeepDays) -or $r.state -eq 'invalid')
  $rules = ($r.state -eq 'ok' -or $r.state -eq 'managed')

  # The conversations, and one facts entry per project folder (the newest conversation) for the folder of the project.
  $cachePath = Join-Path (Get-SynSubDir 'cache') 'retention-v1.json'
  $cache = @{}
  try { $c = Read-SynJson $cachePath; if ($c) { foreach ($p in $c.PSObject.Properties) { $cache[$p.Name] = $p.Value } } } catch { $cache = @{} }
  $newCache = [ordered]@{}
  $files = New-Object System.Collections.Generic.List[object]
  $asked = @{}
  foreach ($dir in @(Get-ChildItem -LiteralPath (Get-ClaudeProjectsRoot) -Directory -ErrorAction SilentlyContinue)) {
    $newest = $null
    foreach ($f in @(Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*.jsonl' -ErrorAction SilentlyContinue)) {
      # Not a conversation: agent-..., and a transcript that Claude Code set aside (.orphaned-...).
      if ($f.Extension -ne '.jsonl' -or $f.BaseName -notmatch $script:RxSynUuid) { continue }
      $files.Add($f)
      if (-not $newest -or $f.LastWriteTimeUtc -gt $newest.LastWriteTimeUtc) { $newest = $f }
    }
    if (-not $newest -or $r.state -ne 'ok') { continue }
    $cwd = [string](Get-SynKeepFacts $newest $cache $newCache).cwd
    if (-not $cwd -or $asked.ContainsKey($cwd)) { continue }
    $asked[$cwd] = 1
    $v = Get-SynProjectDays $cwd
    if ($v -and $v.days -lt $r.days -and (-not $r.projectFile -or $v.days -lt $r.limit)) { $r.limit = $v.days; $r.projectFile = $v.path }
  }
  $r.total = $files.Count
  if (-not $r.projectFile) { $r.limit = [double]$r.days }
  $limit = [double]$r.limit

  # Conversations of Claude Desktop: no limit, their own limit, or (an old Claude Code, managed settings) the same limit.
  $desktopLimit = [double]::PositiveInfinity
  if ($desktopDays -gt 0) { $desktopLimit = [Math]::Max($limit, $desktopDays) }
  if ($r.state -eq 'managed') { $desktopLimit = $limit }
  if ($null -eq $ClaudeVersion) { $ClaudeVersion = [string](Find-SynClaudeCode).version }
  # Not known which Claude Code deletes here: count as if it does not keep them.
  if (-not $ClaudeVersion -or (Test-SynOlderVersion $ClaudeVersion $script:SynKeepDesktopFrom)) { $desktopLimit = $limit }

  $now = [DateTime]::UtcNow
  $left = [double]::PositiveInfinity
  foreach ($f in $files) {
    if (-not $rules) { break }
    $rest = $limit - ($now - $f.LastWriteTimeUtc).TotalDays
    if ($rest -gt $script:SynKeepSoon) { continue }
    if ($desktopLimit -gt $limit) {
      # A mark that the conversation was deleted in the list of Claude Desktop: then the normal limit counts.
      $mark = [System.IO.Path]::Combine($f.DirectoryName, $f.BaseName + '.desktop-released.json')
      if ((Get-SynKeepFacts $f $cache $newCache).desk -and -not [System.IO.File]::Exists($mark)) {
        $rest += $desktopLimit - $limit
        if ($rest -gt $script:SynKeepSoon) { $r.kept++; continue }
      }
    }
    if ($rest -lt 0) { $r.over++ } else { $r.soon++; $left = [Math]::Min($left, $rest) }
  }
  try { Write-SynText $cachePath (ConvertTo-SynJson $newCache -Compress) } catch { }
  if ($r.soon) { $r.firstAt = $now.AddDays($left).ToString('o') }
  return $r
}

# What the button changed, for "Put the old limit back" (state.json of Synedria): the old value of this one key.
function Get-SynKeepSaved {
  $x = Get-SynProp (Get-SynState) 'cleanupPeriodDays' $null
  if ($x -and (Get-SynProp $x 'savedAt' '')) { return $x }
  return $null
}

function New-SynKeepAnswer([bool]$ok, [string]$key, [string]$backup) {
  return [ordered]@{ ok = $ok; message = @{ key = $key; vars = @{ days = $script:SynKeepDays } }; backup = $backup }
}

# A new file with these bytes, on the disk (not only in the memory of Windows) when it returns. -New: never over a file.
function Write-SynBytesSafe([string]$path, [byte[]]$bytes, [switch]$New) {
  $mode = $(if ($New) { [System.IO.FileMode]::CreateNew } else { [System.IO.FileMode]::Create })
  $fs = New-Object System.IO.FileStream($path, $mode, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
  try { $fs.Write($bytes, 0, $bytes.Length); $fs.Flush($true) } finally { $fs.Close() }
}

# Writes the new text of settings.json: first a copy into the backups folder, then the finished file takes the place of the
# old one in one step. Returns '' or the key of the message that says why nothing was changed. $done.backup: the copy.
# Old bytes never go over what another program wrote: they come back only when the file is gone, or when our own
# writing into a link stopped in the middle.
function Write-SynSettingsText($s, [string]$text, [string]$tag, $done) {
  $enc = New-Object System.Text.UTF8Encoding($s.bom)
  $new = [byte[]](@($enc.GetPreamble()) + @($enc.GetBytes($text)))
  try { $null = Get-SynJsonTop $text; $null = ConvertFrom-Json -InputObject $text } catch { return 'retention.err.unreadable' }
  $exists = ($null -ne $s.bytes)
  if ($exists) {
    try {
      if ((Get-SynSha256File $s.path) -ne (Get-SynSha256Bytes $s.bytes)) { return 'retention.err.changedNow' }
      $done.backup = Backup-SynFile $s.path $tag
      if ((Get-SynSha256File $done.backup) -ne (Get-SynSha256Bytes $s.bytes)) { throw 'not the same' }
    } catch { $done.backup = ''; return 'retention.err.backup' }
  }
  $tmp = $s.path + '.synedria-tmp'
  try {
    Initialize-SynDir (Split-Path -Parent $s.path) | Out-Null
    Write-SynBytesSafe $tmp $new
    # Claude Code writes this file too: look again right before the change.
    $now = $null
    if (Test-Path -LiteralPath $s.path) { $now = Get-SynSha256File $s.path }
    $was = $null
    if ($exists) { $was = Get-SynSha256Bytes $s.bytes }
    if ($now -ne $was) { return 'retention.err.changedNow' }
    if (-not $exists) { [System.IO.File]::Move($tmp, $s.path) }
    elseif ((Get-Item -LiteralPath $s.path -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
      # A link to a file in another folder stays a link.
      try { Write-SynBytesSafe $s.path $new }
      catch { try { Write-SynBytesSafe $s.path $s.bytes } catch { }; throw }
    } else {
      try { Set-SynFileInPlace $tmp $s.path }
      catch {
        # Windows can stop after it took the old file away (error 1176): the old contents come back at once.
        if (-not (Test-Path -LiteralPath $s.path)) {
          Write-SynBytesSafe $s.path $s.bytes -New
          if ((Get-SynSha256File $s.path) -ne (Get-SynSha256Bytes $s.bytes)) { throw 'the old contents are not back' }
        }
        throw
      }
    }
    if ((Get-SynSha256File $s.path) -eq (Get-SynSha256Bytes $new)) { return '' }
    # Another program wrote the file right after us: its contents stay. Is our value in them?
    try { if ((Get-SynDaysValue (Read-SynText $s.path) 'cleanupPeriodDays' 1).raw -ceq (Get-SynDaysValue $text 'cleanupPeriodDays' 1).raw) { return '' } } catch { }
    return 'retention.err.changedNow'
  } catch {
    return 'retention.err.write'
  } finally {
    # Our helper file goes only when settings.json is there.
    try { if ((Test-Path -LiteralPath $s.path) -or -not $exists) { [System.IO.File]::Delete($tmp) } } catch { }
  }
}

# The button: cleanupPeriodDays = 3650. Never lowers a value, changes only this key.
function Set-SynKeepLonger {
  $s = Read-SynSettingsText
  if ($s.error -eq 'unreadable' -or $s.error -eq 'locked') { return (New-SynKeepAnswer $false ('retention.err.' + $s.error) '') }
  $value = [string]$script:SynKeepDays
  $old = @{ has = $false; raw = ''; days = [double]0 }
  if ($s.error) { $text = "{`n  ""cleanupPeriodDays"": $value`n}`n" }
  else {
    $old = Get-SynDaysValue $s.text 'cleanupPeriodDays' 1
    if ($old.days -ge $script:SynKeepDays) { return (New-SynKeepAnswer $true 'retention.already' '') }
    $text = Set-SynJsonTop $s.text ([ordered]@{ cleanupPeriodDays = $value }) -Lines
  }
  $done = @{ backup = '' }
  $why = Write-SynSettingsText $s $text 'settings-before-keep-longer' $done
  if ($why) { return (New-SynKeepAnswer $false $why '') }
  $state = Get-SynState
  Set-SynProp $state 'cleanupPeriodDays' ([pscustomobject][ordered]@{ savedAt = (Get-SynNowIso); had = [bool]$old.has; raw = [string]$old.raw; backup = [string]$done.backup })
  try { Save-SynState $state } catch { }
  Write-SynLog 'actions.log' ('cleanupPeriodDays: ' + $(if ($old.has) { 'changed' } else { 'added' }) + ' to ' + $value + '; settings=' + $s.path + '; backup=' + $done.backup)
  return (New-SynKeepAnswer $true 'retention.ok' $done.backup)
}

# Puts the old value of this one key back (or takes the key away). What changed in the file since then stays.
function Undo-SynKeepLonger {
  $saved = Get-SynKeepSaved
  if (-not $saved) { return (New-SynKeepAnswer $false 'retention.err.nothing' '') }
  $s = Read-SynSettingsText
  if ($s.error -eq 'unreadable' -or $s.error -eq 'locked') { return (New-SynKeepAnswer $false ('retention.err.' + $s.error) '') }
  if ($s.error -or (Get-SynDaysValue $s.text 'cleanupPeriodDays' 1).raw -ne [string]$script:SynKeepDays) { return (New-SynKeepAnswer $false 'retention.err.changed' '') }
  if ($saved.had -eq $true) { $text = Set-SynJsonTop $s.text ([ordered]@{ cleanupPeriodDays = [string]$saved.raw }) }
  else { $text = Remove-SynJsonTop $s.text 'cleanupPeriodDays' }
  $done = @{ backup = '' }
  $why = Write-SynSettingsText $s $text 'settings-before-keep-undo' $done
  if ($why) { return (New-SynKeepAnswer $false $why '') }
  $state = Get-SynState
  Remove-SynProp $state 'cleanupPeriodDays'
  try { Save-SynState $state } catch { }
  Write-SynLog 'actions.log' ('cleanupPeriodDays: old value back; settings=' + $s.path + '; backup=' + $done.backup)
  return (New-SynKeepAnswer $true 'retention.undoOk' $done.backup)
}
