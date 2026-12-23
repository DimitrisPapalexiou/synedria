# transfer.ps1 - send ONE conversation to another computer as ONE zip file in a shared folder,
# and take it on the other computer: the transcript (.jsonl), its sibling folder and the
# Claude Desktop record (local_*.json), so the conversation shows in the Claude Desktop list.
# The sending side copies only. The receiving side never overwrites without a backup and never
# deletes. Session ids stay the same (it is a transfer, not a new conversation).
# ASCII only. Target: Windows PowerShell 5.1.

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$script:SynTransferFormat = 'synedria-transfer'
$script:SynTransferVersion = 1
$script:RxSynId = '^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$'
# In a package only the real form of an id is accepted: a UUID. An id is a file name and a folder name next to
# "memory", which Claude reads in every new conversation: the word "memory" must never pass as an id.
$script:RxSynUuid = '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z'
$script:RxSynDesktopId = '^local_[A-Za-z0-9-]{1,80}$'
$script:RxSynFolderId = '^[A-Za-z0-9_-]{1,80}$'
$script:RxSynPackage = '^[A-Za-z0-9][A-Za-z0-9._-]{0,180}\.zip$'
$script:RxSynImportManifest = '^\d{8}-\d{6}-\d{3}-transfer-import\.json$'
$script:RxSynLastTs = New-Object System.Text.RegularExpressions.Regex('"timestamp":"([^"]+)"', [System.Text.RegularExpressions.RegexOptions]::RightToLeft)
$script:SynPackageCache = @{}

# ---------- small helpers ----------

# The folder where the packages wait. Config key transferDir; default: next to the presence folder.
function Get-SynTransferDir {
  $cfg = Get-SynConfig
  $t = ([string]$cfg.transferDir).Trim()
  if ($t -match '^([A-Za-z]:\\|\\\\)') { return $t }
  return (Get-SynAutoTransferDir $cfg)
}

# The automatic folder: _synedria-transfer next to the presence folder.
function Get-SynAutoTransferDir($cfg) {
  $parent = ''
  $p = ([string]$cfg.presenceDir).TrimEnd('\', '/')
  if ($p) { try { $parent = [System.IO.Path]::GetDirectoryName($p) } catch { $parent = '' } }
  if (-not $parent) { $parent = [System.IO.Path]::Combine($env:USERPROFILE, 'Synedria') }
  return [System.IO.Path]::Combine($parent, '_synedria-transfer')
}

# Why a conversation must not go to the transfer folder yet ('' = it may). The person must first choose a
# transfer folder (transferDir) when:
#   transfer.err.teamFolder   Synedria is set up for work with other people: the folder next to the shared
#                             presence folder can be open to the whole team, and the package is not encrypted
#   transfer.err.localFolder  no shared folder was chosen at all: the default is a folder of this computer,
#                             and the package would never reach the other computer
# The automatic folder saved as transferDir (one click on "Save the folder") is not a choice: it is the
# same folder with the same problem. In a team the presence folder itself is open to everybody too.
function Get-SynTransferDirProblem {
  $cfg = Get-SynConfig
  $t = ([string]$cfg.transferDir).Trim()
  $team = ([string]$cfg.workMode -eq 'team')
  if ($t -match '^([A-Za-z]:\\|\\\\)' -and -not (Test-SynSamePath $t (Get-SynAutoTransferDir $cfg))) {
    $pd = [string]$cfg.presenceDir
    if (-not $team -or -not ((Test-SynSamePath $t $pd) -or (Test-SynUnderRoot $t $pd))) { return '' }
  }
  if ($team) { return 'transfer.err.teamFolder' }
  $p = ([string]$cfg.presenceDir).Trim()
  if (-not $p -or (Test-SynDefaultPresenceDir $p)) { return 'transfer.err.localFolder' }
  return ''
}

function ConvertTo-SynHex([byte[]]$bytes) {
  return ([System.BitConverter]::ToString($bytes) -replace '-', '').ToLower()
}

function Open-SynSharedRead([string]$path) {
  return (New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'ReadWrite, Delete'), 1048576))
}

function Get-SynSha256File([string]$path) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $fs = Open-SynSharedRead $path
  try { $h = $sha.ComputeHash([System.IO.Stream]$fs) } finally { $fs.Close(); $sha.Dispose() }
  return (ConvertTo-SynHex $h)
}

function Get-SynSha256Bytes([byte[]]$bytes) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  try { $h = $sha.ComputeHash($bytes) } finally { $sha.Dispose() }
  return (ConvertTo-SynHex $h)
}

function Read-SynSharedBytes([string]$path) {
  $fs = Open-SynSharedRead $path
  try {
    $ms = New-Object System.IO.MemoryStream
    $fs.CopyTo($ms)
    return , $ms.ToArray()
  } finally { $fs.Close() }
}

function ConvertTo-SynUtc([string]$iso) {
  if (-not $iso) { return [datetime]::MinValue }
  $d = [datetime]::MinValue
  $styles = [System.Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal'
  if ([datetime]::TryParse($iso, $script:Inv, $styles, [ref]$d)) { return $d }
  return [datetime]::MinValue
}

function ConvertFrom-SynEpochMs($ms) {
  try {
    $n = [int64]$ms
    if ($n -le 0) { return '' }
    return ([DateTimeOffset]::FromUnixTimeMilliseconds($n)).UtcDateTime.ToString('o')
  } catch { return '' }
}

# Name of a file inside a package: forward slashes only, no "..", not absolute, no drive, no odd characters.
function Test-SynSafeEntry([string]$name) {
  if (-not $name) { return $false }
  if ($name.Length -gt 400) { return $false }
  if ($name.Contains('\') -or $name.Contains(':')) { return $false }
  if ($name.StartsWith('/')) { return $false }
  foreach ($seg in $name.Split('/')) {
    if ($seg -eq '' -or $seg -eq '.' -or $seg -eq '..') { return $false }
    if ($seg -match '[\x00-\x1f<>"|?*]') { return $false }
    if ($seg.EndsWith(' ') -or $seg.EndsWith('.')) { return $false }
    if ($seg -match '^(?i)(con|prn|aux|nul|com[0-9]|lpt[0-9])(\..*)?$') { return $false }
  }
  return $true
}

# The same folder: capital letters, a slash at the end, / or \ and ".." do not matter.
function Test-SynSamePath([string]$a, [string]$b) {
  if (-not $a -or -not $b) { return $false }
  try {
    $x = [System.IO.Path]::GetFullPath($a).TrimEnd('\', '/')
    $y = [System.IO.Path]::GetFullPath($b).TrimEnd('\', '/')
    return [string]::Equals($x, $y, [System.StringComparison]::OrdinalIgnoreCase)
  } catch { return $false }
}

function Test-SynUnderRoot([string]$path, [string]$root) {
  if (-not $path -or -not $root) { return $false }
  try {
    $p = [System.IO.Path]::GetFullPath($path)
    $r = [System.IO.Path]::GetFullPath($root).TrimEnd('\') + '\'
    return $p.StartsWith($r, [System.StringComparison]::OrdinalIgnoreCase)
  } catch { return $false }
}

# The time that says how new a file is. Transcripts: the last "timestamp" inside the file
# (the file time changes when a file is copied). Desktop record: lastActivityAt. Other files: the file time.
function Get-SynFileStamp([string]$path, [string]$kind) {
  $fi = New-Object System.IO.FileInfo($path)
  $fallback = $fi.LastWriteTimeUtc.ToString('o')
  try {
    if ($kind -eq 'desktop') {
      $info = Get-SynRecordInfo ([System.Text.Encoding]::UTF8.GetString((Read-SynSharedBytes $path)))
      $s = ConvertFrom-SynEpochMs $info.lastActivityAt
      if ($s) { return $s }
      return $fallback
    }
    if ($path.EndsWith('.jsonl')) {
      $fs = Open-SynSharedRead $path
      try {
        $start = [Math]::Max([int64]0, $fs.Length - 262144)
        [void]$fs.Seek($start, [System.IO.SeekOrigin]::Begin)
        $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $false, 65536)
        $tail = $sr.ReadToEnd()
      } finally { $fs.Close() }
      $m = $script:RxSynLastTs.Match($tail)
      if ($m.Success) {
        $d = ConvertTo-SynUtc $m.Groups[1].Value
        if ($d -ne [datetime]::MinValue) { return $d.ToString('o') }
      }
    }
  } catch { }
  return $fallback
}

# ---------- Claude Desktop records ----------

# The few top-level fields of a Desktop record that Synedria reads. The format is undocumented.
function Get-SynRecordInfo([string]$text) {
  $info = [ordered]@{
    sessionId = ''; cliSessionId = ''; lastAssistantCliSessionId = ''; prior = @()
    cwd = ''; originCwd = ''; title = ''; archived = $false
    lastActivityAt = [int64]0; createdAt = [int64]0; worktree = $false; bridge = 0
  }
  $o = $null
  try { $o = ConvertFrom-Json -InputObject $text } catch { $o = $null }
  if ($o) {
    foreach ($k in 'sessionId', 'cliSessionId', 'lastAssistantCliSessionId', 'cwd', 'originCwd', 'title') {
      $v = Get-SynProp $o $k ''
      if ($v -is [string]) { $info[$k] = $v }
    }
    $info.prior = @(@(Get-SynProp $o 'priorCliSessionIds' @()) | Where-Object { $_ -is [string] -and $_ })
    $info.archived = ((Get-SynProp $o 'isArchived' $false) -eq $true)
    foreach ($k in 'lastActivityAt', 'createdAt') { try { $info[$k] = [int64](Get-SynProp $o $k 0) } catch { } }
    $info.worktree = [bool](Get-SynProp $o 'worktreePath' '')
    $info.bridge = @(@(Get-SynProp $o 'bridgeSessionIds' @()) | Where-Object { $_ }).Count
    return $info
  }
  # Fallback when the JSON parser of PowerShell 5.1 refuses the file: the first match is the top-level key.
  $get = {
    param($key)
    $m = [regex]::Match($text, '"' + $key + '":\s*("((?:[^"\\]|\\.)*)"|true|false|-?\d+)')
    if (-not $m.Success) { return '' }
    if ($m.Groups[2].Success) { return (ConvertFrom-SynJsonFragment $m.Groups[2].Value) }
    return $m.Groups[1].Value
  }
  foreach ($k in 'sessionId', 'cliSessionId', 'lastAssistantCliSessionId', 'cwd', 'originCwd', 'title') { $info[$k] = [string](& $get $k) }
  $info.archived = ((& $get 'isArchived') -eq 'true')
  foreach ($k in 'lastActivityAt', 'createdAt') { $v = [string](& $get $k); if ($v -match '^\d+$') { $info[$k] = [int64]$v } }
  $pm = [regex]::Match($text, '"priorCliSessionIds":\s*\[([^\]]*)\]')
  if ($pm.Success) { $info.prior = @([regex]::Matches($pm.Groups[1].Value, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) }
  $info.worktree = $text.Contains('"worktreePath":"')
  $bm = [regex]::Match($text, '"bridgeSessionIds":\s*\[([^\]]*)\]')
  if ($bm.Success) { $info.bridge = [regex]::Matches($bm.Groups[1].Value, '"[^"]+"').Count }
  return $info
}

# Every <DesktopData>\claude-code-sessions\<account>\<org> folder on this computer.
function Get-SynDesktopSessionDirs {
  $out = New-Object System.Collections.Generic.List[object]
  foreach ($d in (Get-SynDesktopDataDirs)) {
    $root = Join-Path $d 'claude-code-sessions'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
    foreach ($a in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
      foreach ($o in @(Get-ChildItem -LiteralPath $a.FullName -Directory -ErrorAction SilentlyContinue)) {
        $out.Add([ordered]@{ dataDir = $d; account = $a.Name; org = $o.Name; path = $o.FullName; lastWrite = $o.LastWriteTimeUtc })
      }
    }
  }
  # Plain array output: callers wrap it in @(...).
  return $out.ToArray()
}

# The Desktop record of a Claude Code session id, or $null.
function Find-SynDesktopRecord([string]$cliId) {
  $best = $null
  $needle = '"' + $cliId + '"'
  foreach ($sd in @(Get-SynDesktopSessionDirs)) {
    foreach ($f in @(Get-ChildItem -LiteralPath $sd.path -Filter 'local_*.json' -File -ErrorAction SilentlyContinue)) {
      $txt = ''
      try { $txt = [System.Text.Encoding]::UTF8.GetString((Read-SynSharedBytes $f.FullName)) } catch { continue }
      if (-not $txt.Contains($needle)) { continue }
      $info = Get-SynRecordInfo $txt
      $ids = @($info.cliSessionId, $info.lastAssistantCliSessionId) + @($info.prior)
      if ($ids -notcontains $cliId) { continue }
      $rank = 1
      if ($info.cliSessionId -eq $cliId) { $rank = 2 }
      if (-not $best -or $rank -gt $best.rank -or ($rank -eq $best.rank -and $info.lastActivityAt -gt $best.info.lastActivityAt)) {
        $best = @{ rank = $rank; file = $f.FullName; name = $f.Name; info = $info; dir = $sd }
      }
    }
  }
  return $best
}

# What changes in a Desktop record when it goes to another computer. Text edits only, so every
# other byte of the (undocumented) record stays as Claude Desktop wrote it.
#  - bridgeSessionIds (Remote Control links of the sending computer) become [].
#  - Only when the project is in another folder here: the values of cwd and originCwd, and the
#    worktree fields are removed (the worktree of the sending computer does not exist here).
function Convert-SynDesktopRecord([string]$text, [string[]]$oldPaths, [string]$newCwd) {
  $r = @{ text = $text; bridgeCleared = 0; pathsChanged = 0 }
  $rxB = New-Object System.Text.RegularExpressions.Regex('"bridgeSessionIds":\[[^\]]+\]')
  $r.bridgeCleared = $rxB.Matches($r.text).Count
  if ($r.bridgeCleared -gt 0) { $r.text = $rxB.Replace($r.text, '"bridgeSessionIds":[]') }
  if (-not $newCwd) { return $r }
  $newEsc = (ConvertTo-SynJsonString $newCwd $false)
  $newEsc = $newEsc.Substring(1, $newEsc.Length - 2)
  foreach ($old in @($oldPaths | Where-Object { $_ } | Sort-Object -Unique)) {
    if ($old -eq $newCwd) { continue }
    $oldEsc = (ConvertTo-SynJsonString $old $false)
    $oldEsc = $oldEsc.Substring(1, $oldEsc.Length - 2)
    $rx = New-Object System.Text.RegularExpressions.Regex('"(cwd|originCwd)":"' + [regex]::Escape($oldEsc) + '"')
    $n = $rx.Matches($r.text).Count
    if ($n -gt 0) {
      $r.pathsChanged += $n
      $eval = [System.Text.RegularExpressions.MatchEvaluator] { param($m) '"' + $m.Groups[1].Value + '":"' + $newEsc + '"' }.GetNewClosure()
      $r.text = $rx.Replace($r.text, $eval)
    }
  }
  foreach ($k in 'worktreePath', 'worktreeName') {
    $val = '"' + $k + '":"(?:[^"\\]|\\.)*"'
    $rxA = New-Object System.Text.RegularExpressions.Regex($val + ',')
    $rxZ = New-Object System.Text.RegularExpressions.Regex(',' + $val)
    if ($rxA.IsMatch($r.text)) { $r.text = $rxA.Replace($r.text, '', 1); $r.pathsChanged++ }
    elseif ($rxZ.IsMatch($r.text)) { $r.text = $rxZ.Replace($r.text, '', 1); $r.pathsChanged++ }
  }
  return $r
}

# ---------- send (this computer -> transfer folder) ----------

# Streams one file into the zip and returns its size and SHA-256 (of the bytes that went in).
function Add-SynZipFile($zip, [string]$src, [string]$entryName) {
  $fi = New-Object System.IO.FileInfo($src)
  $before = $fi.Length
  $entry = $zip.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Fastest)
  try { $entry.LastWriteTime = [DateTimeOffset]$fi.LastWriteTime } catch { }
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $buf = New-Object byte[] 1048576
  $total = [int64]0
  $fs = Open-SynSharedRead $src
  $out = $entry.Open()
  try {
    while ($true) {
      $n = $fs.Read($buf, 0, $buf.Length)
      if ($n -le 0) { break }
      [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
      $out.Write($buf, 0, $n)
      $total += $n
    }
    [void]$sha.TransformFinalBlock($buf, 0, 0)
    $hash = ConvertTo-SynHex $sha.Hash
  } finally { $out.Close(); $fs.Close(); $sha.Dispose() }
  $fi.Refresh()
  return @{ size = $total; sha256 = $hash; changed = ($fi.Length -ne $before -or $total -ne $before); modifiedAt = $fi.LastWriteTimeUtc.ToString('o') }
}

function Get-SynSlug([string]$s, [int]$max, [string]$fallback) {
  $x = ($s -replace '[^A-Za-z0-9]+', '-').Trim('-')
  if ($x.Length -gt $max) { $x = $x.Substring(0, $max).Trim('-') }
  if (-not $x) { $x = $fallback }
  return $x
}

# Send one session: one zip in the transfer folder. The source is only read.
function Export-SynSession([string]$Project, [string]$Id) {
  $r = [ordered]@{ ok = $false; exported = $false; message = $null; warnings = @() }
  if ($Project -notmatch '^[A-Za-z0-9-]{1,260}$' -or $Id -notmatch $script:RxSynId) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }
  $projDir = Join-Path (Get-ClaudeProjectsRoot) $Project
  $mainFile = Join-Path $projDir ($Id + '.jsonl')
  if (-not (Test-Path -LiteralPath $mainFile -PathType Leaf)) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }
  $dir = Get-SynTransferDir
  $r.dir = $dir
  # Before any file is written: a team folder or a folder of this computer needs a choice first (C, H).
  $why = Get-SynTransferDirProblem
  if ($why) { $r.message = @{ key = $why; vars = @{ dir = $dir } }; $r.needsFolder = $true; return $r }
  try { Initialize-SynDir $dir | Out-Null } catch { }
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) { $r.message = @{ key = 'transfer.err.noFolder'; vars = @{ dir = $dir } }; return $r }

  $warn = New-Object System.Collections.Generic.List[string]
  $tmpZip = ''
  try {
    $sinfo = Read-SynSessionFile (Get-Item -LiteralPath $mainFile)
    $rec = Find-SynDesktopRecord $Id
    $recBytes = $null
    $recInfo = $null
    if ($rec) {
      # Claude Desktop rewrites this file often. Take one complete copy in memory.
      for ($try = 0; $try -lt 3; $try++) {
        $recBytes = Read-SynSharedBytes $rec.file
        $t = [System.Text.Encoding]::UTF8.GetString($recBytes).Trim()
        if ($t.StartsWith('{') -and $t.EndsWith('}')) { $recInfo = Get-SynRecordInfo $t; break }
        $recBytes = $null
        Start-Sleep -Milliseconds 300
      }
      if (-not $recBytes -or $recInfo.sessionId -notmatch $script:RxSynDesktopId) { $rec = $null; $recBytes = $null; $recInfo = $null }
    }
    if (-not $rec) { $warn.Add('transfer.warn.noDesktop') }

    # Session ids of this conversation: the current one first, then older ones (priorCliSessionIds).
    $ids = New-Object System.Collections.Generic.List[string]
    $mainId = $Id
    if ($recInfo) {
      if ($recInfo.cliSessionId -match $script:RxSynId) { $mainId = $recInfo.cliSessionId }
      foreach ($x in @($mainId, $recInfo.lastAssistantCliSessionId) + @($recInfo.prior) + @($Id)) {
        if ($x -and $x -match $script:RxSynId -and -not $ids.Contains($x)) { $ids.Add($x) }
      }
    } else { $ids.Add($Id) }

    # The code folder: the one whose history folder name is this project folder.
    $cwd = ''
    foreach ($c in @($(if ($recInfo) { $recInfo.cwd } else { '' }), [string]$sinfo.cwd)) {
      if ($c -and (Get-ClaudeFolderName $c) -eq $Project) { $cwd = $c; break }
    }
    if (-not $cwd) { if ($recInfo -and $recInfo.cwd) { $cwd = $recInfo.cwd } else { $cwd = [string]$sinfo.cwd } }
    if (-not $cwd) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }
    $originCwd = ''
    if ($recInfo) { $originCwd = $recInfo.originCwd }

    $title = ''
    if ($recInfo -and $recInfo.title) { $title = $recInfo.title }
    elseif ($sinfo.customTitle) { $title = $sinfo.customTitle }
    elseif ($sinfo.summary) { $title = $sinfo.summary }
    elseif ($sinfo.first) { $title = $sinfo.first }
    $title = Get-SynShort $title 160

    # Files to pack: (source path, name inside the zip, kind)
    $todo = New-Object System.Collections.Generic.List[object]
    $usedIds = New-Object System.Collections.Generic.List[string]
    $skipped = 0
    foreach ($sid in $ids) {
      $jf = Join-Path $projDir ($sid + '.jsonl')
      if (-not (Test-Path -LiteralPath $jf -PathType Leaf)) { continue }
      $usedIds.Add($sid)
      $todo.Add(@{ src = $jf; entry = 'projects/' + $sid + '.jsonl'; kind = 'transcript' })
      $side = Join-Path $projDir $sid
      if (Test-Path -LiteralPath $side -PathType Container) {
        $base = (Get-Item -LiteralPath $side).FullName.TrimEnd('\') + '\'
        foreach ($p in [System.IO.Directory]::EnumerateFiles($base, '*', [System.IO.SearchOption]::AllDirectories)) {
          $rel = $p.Substring($base.Length).Replace('\', '/')
          $en = 'projects/' + $sid + '/' + $rel
          if (-not (Test-SynSafeEntry $en)) { $skipped++; continue }
          $todo.Add(@{ src = $p; entry = $en; kind = 'sidecar' })
        }
      }
    }
    if ($usedIds.Count -eq 0) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }

    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $name = 'synedria-{0}-{1}-{2}-{3}.zip' -f (Get-SynSlug (Split-Path -Leaf $cwd) 40 'project'), (Get-SynSlug $mainId 8 'session'), (Get-SynSlug $env:COMPUTERNAME 20 'pc'), $stamp
    $final = [System.IO.Path]::Combine($dir, $name)
    if (Test-Path -LiteralPath $final) { $r.message = @{ key = 'transfer.err.exportFailed'; vars = @{ error = 'file exists: ' + $name } }; return $r }

    # Build the zip on the local disk first, then put ONE finished file in the shared folder.
    $tmpZip = Join-Path (Get-SynSubDir 'tmp') ($name + '.tmp')
    $files = New-Object System.Collections.Generic.List[object]
    $bytes = [int64]0
    $changed = $false
    $fsOut = New-Object System.IO.FileStream($tmpZip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    $zip = New-Object System.IO.Compression.ZipArchive($fsOut, [System.IO.Compression.ZipArchiveMode]::Create, $false, [System.Text.Encoding]::UTF8)
    try {
      foreach ($it in $todo) {
        $a = Add-SynZipFile $zip $it.src $it.entry
        if ($a.changed) { $changed = $true }
        $bytes += $a.size
        $files.Add([ordered]@{ entry = $it.entry; kind = $it.kind; size = $a.size; sha256 = $a.sha256; modifiedAt = $a.modifiedAt; stamp = (Get-SynFileStamp $it.src $it.kind) })
      }
      if ($recBytes) {
        $en = 'desktop/' + $recInfo.sessionId + '.json'
        $e = $zip.CreateEntry($en, [System.IO.Compression.CompressionLevel]::Fastest)
        $s = $e.Open()
        try { $s.Write($recBytes, 0, $recBytes.Length) } finally { $s.Close() }
        $bytes += $recBytes.Length
        $st = ConvertFrom-SynEpochMs $recInfo.lastActivityAt
        $mod = (New-Object System.IO.FileInfo($rec.file)).LastWriteTimeUtc.ToString('o')
        if (-not $st) { $st = $mod }
        $files.Add([ordered]@{ entry = $en; kind = 'desktop'; size = [int64]$recBytes.Length; sha256 = (Get-SynSha256Bytes $recBytes); modifiedAt = $mod; stamp = $st })
      }
      $cc = Find-SynClaudeCode
      $dk = Get-SynDesktopInfo
      $manifest = [ordered]@{
        format        = $script:SynTransferFormat
        formatVersion = $script:SynTransferVersion
        createdAt     = (Get-SynNowIso)
        source        = [ordered]@{
          computer = [string]$env:COMPUTERNAME; user = [string]$env:USERNAME; synedria = $script:SynVersion
          claudeCode = [string]$cc.version; desktop = [string]$dk.version; desktopKind = [string]$dk.kind
        }
        session       = [ordered]@{
          title = $title; cwd = $cwd; originCwd = $originCwd
          projectName = (Split-Path -Leaf $cwd); projectFolder = $Project
          mainCliSessionId = $mainId; cliSessionIds = $usedIds.ToArray()
          desktopSessionId = $(if ($recInfo) { $recInfo.sessionId } else { '' })
          accountId = $(if ($rec) { $rec.dir.account } else { '' })
          orgId = $(if ($rec) { $rec.dir.org } else { '' })
          archived = $(if ($recInfo) { $recInfo.archived } else { $false })
          worktree = [bool](($recInfo -and $recInfo.worktree) -or ($cwd -match '\\\.claude\\worktrees\\'))
          startedAt = [string]$sinfo.start; lastActivityAt = [string]$sinfo.last
        }
        totalBytes    = $bytes
        files         = $files.ToArray()
      }
      $mb = $script:Utf8NoBom.GetBytes((ConvertTo-SynJson $manifest) + "`n")
      $e = $zip.CreateEntry('manifest.json', [System.IO.Compression.CompressionLevel]::Fastest)
      $s = $e.Open()
      try { $s.Write($mb, 0, $mb.Length) } finally { $s.Close() }
    } finally { if ($zip) { $zip.Dispose() }; $fsOut.Close() }

    # One sequential copy into the shared folder, then a rename: the other computer never sees half a zip.
    $part = $final + '.part'
    [System.IO.File]::Copy($tmpZip, $part, $true)
    $len = (New-Object System.IO.FileInfo($tmpZip)).Length
    if ((New-Object System.IO.FileInfo($part)).Length -ne $len) { throw 'the copy in the transfer folder has another size' }
    [System.IO.File]::Move($part, $final)
    try { [System.IO.File]::Delete($tmpZip) } catch { }
    $tmpZip = ''
    $chk = Read-SynPackage $name
    if (-not $chk.valid) { throw ('the package cannot be read back: ' + $chk.detail) }

    if ($changed) { $warn.Add('transfer.warn.changed') }
    if ($skipped -gt 0) { $warn.Add('transfer.warn.skipped') }
    Write-SynLog 'actions.log' ("transfer export {0} {1}: {2} files, {3} bytes, package {4}" -f $Project, $mainId, $files.Count, $len, $name)
    $r.ok = $true
    $r.exported = $true
    $r.package = $name
    $r.path = $final
    $r.sizeBytes = $len
    $r.files = $files.Count
    $r.hasDesktop = [bool]$rec
    $r.warnings = $warn.ToArray()
    $r.message = @{ key = 'transfer.exported'; vars = @{ file = $name; size = ('{0} MB' -f ([math]::Round($len / 1MB, 1)).ToString($script:Inv)) } }
    return $r
  } catch {
    if ($tmpZip -and (Test-Path -LiteralPath $tmpZip)) { try { [System.IO.File]::Delete($tmpZip) } catch { } }
    Write-SynLog 'actions.log' ("transfer export FAILED {0} {1}: {2}" -f $Project, $Id, $_.Exception.Message)
    $r.ok = $false
    $r.message = @{ key = 'transfer.err.exportFailed'; vars = @{ error = $_.Exception.Message } }
    return $r
  }
}

# ---------- packages in the transfer folder ----------

# Checks a manifest. Returns '' when it is good, 'newer' for a newer format, else what is wrong.
function Test-SynManifest($m, $entries) {
  if (-not $m) { return 'no manifest' }
  if ([string](Get-SynProp $m 'format' '') -ne $script:SynTransferFormat) { return 'not a Synedria package' }
  $ver = 0
  if (-not [int]::TryParse([string](Get-SynProp $m 'formatVersion' ''), [ref]$ver) -or $ver -lt 1) { return 'bad format version' }
  if ($ver -gt $script:SynTransferVersion) { return 'newer' }
  $s = Get-SynProp $m 'session' $null
  if (-not $s) { return 'no session' }
  $cwd = [string](Get-SynProp $s 'cwd' '')
  if ($cwd.Length -gt 400 -or $cwd -notmatch '^[A-Za-z]:\\' -or $cwd -match '[\x00-\x1f<>"|?*]' -or $cwd.Substring(2).Contains(':')) { return 'bad cwd' }
  foreach ($seg in $cwd.Substring(3).Split('\')) { if ($seg -eq '..' -or $seg -eq '.') { return 'bad cwd' } }
  $origin = [string](Get-SynProp $s 'originCwd' '')
  if ($origin -and ($origin.Length -gt 400 -or $origin -notmatch '^[A-Za-z]:\\' -or $origin -match '[\x00-\x1f<>"|?*]')) { return 'bad originCwd' }
  $ids = @(@(Get-SynProp $s 'cliSessionIds' @()) | ForEach-Object { [string]$_ })
  if ($ids.Count -lt 1 -or $ids.Count -gt 50) { return 'bad session ids' }
  foreach ($id in $ids) { if ($id -notmatch $script:RxSynUuid) { return 'bad session id' } }
  $dsid = [string](Get-SynProp $s 'desktopSessionId' '')
  if ($dsid -and $dsid -notmatch $script:RxSynDesktopId) { return 'bad desktop session id' }
  foreach ($k in 'accountId', 'orgId') {
    $v = [string](Get-SynProp $s $k '')
    if ($v -and $v -notmatch $script:RxSynFolderId) { return "bad $k" }
  }
  $files = @(Get-SynProp $m 'files' @())
  if ($files.Count -lt 1) { return 'no files' }
  $transcripts = 0; $desktop = 0
  $seen = @{}
  foreach ($f in $files) {
    $en = [string](Get-SynProp $f 'entry' '')
    $kind = [string](Get-SynProp $f 'kind' '')
    if (-not (Test-SynSafeEntry $en)) { return 'unsafe file name' }
    if ($seen.ContainsKey($en)) { return 'file listed twice' }
    $seen[$en] = 1
    if ([string](Get-SynProp $f 'sha256' '') -notmatch '^[0-9a-f]{64}$') { return 'bad checksum field' }
    $ze = $entries[$en]
    if (-not $ze) { return 'a listed file is not in the package' }
    $size = [int64]-1
    try { $size = [int64](Get-SynProp $f 'size' -1) } catch { }
    if ($size -lt 0 -or $ze.Length -ne $size) { return 'a file has another size than the manifest says' }
    if ($kind -eq 'transcript') {
      if ($en -notmatch '^projects/([^/]+)\.jsonl$' -or $ids -notcontains $Matches[1]) { return 'unexpected transcript name' }
      $transcripts++
    } elseif ($kind -eq 'sidecar') {
      if ($en -notmatch '^projects/([^/]+)/.+' -or $ids -notcontains $Matches[1]) { return 'unexpected file name' }
    } elseif ($kind -eq 'desktop') {
      if (-not $dsid -or $en -ne ('desktop/' + $dsid + '.json')) { return 'unexpected record name' }
      $desktop++
    } else { return 'unknown kind of file' }
  }
  if ($transcripts -lt 1) { return 'no transcript' }
  if ($desktop -gt 1) { return 'more than one record' }
  return ''
}

# Opens a package and checks it. The caller must call Close-SynPackage. Fields:
# valid, error (locale key), detail, path, manifest, entries (name -> zip entry).
function Open-SynPackage([string]$name) {
  $p = @{ valid = $false; error = 'transfer.err.noPackage'; detail = ''; path = ''; zip = $null; fs = $null; manifest = $null; entries = @{} }
  if ($name -notmatch $script:RxSynPackage -or $name.Contains('..')) { return $p }
  $path = [System.IO.Path]::Combine((Get-SynTransferDir), $name)
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $p }
  $p.path = $path
  $p.error = 'transfer.err.badPackage'
  try {
    $p.fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'Read, Delete'))
    $p.zip = New-Object System.IO.Compression.ZipArchive($p.fs, [System.IO.Compression.ZipArchiveMode]::Read, $false, [System.Text.Encoding]::UTF8)
    foreach ($e in $p.zip.Entries) {
      # Reject the whole package when ANY name could leave the target folder.
      if (-not (Test-SynSafeEntry $e.FullName)) { $p.detail = 'unsafe name inside the package'; return $p }
      if ($p.entries.ContainsKey($e.FullName)) { $p.detail = 'a name is twice inside the package'; return $p }
      $p.entries[$e.FullName] = $e
    }
    $me = $p.entries['manifest.json']
    if (-not $me) { $p.detail = 'no manifest.json'; return $p }
    if ($me.Length -gt 50MB) { $p.detail = 'manifest too large'; return $p }
    $s = $me.Open()
    try {
      $sr = New-Object System.IO.StreamReader($s, [System.Text.Encoding]::UTF8)
      $txt = $sr.ReadToEnd()
    } finally { $s.Close() }
    $p.manifest = ConvertFrom-Json -InputObject $txt
    $bad = Test-SynManifest $p.manifest $p.entries
    if ($bad -eq 'newer') { $p.error = 'transfer.err.newerFormat'; $p.detail = 'newer format'; return $p }
    if ($bad) { $p.detail = $bad; return $p }
    $p.valid = $true
    $p.error = ''
    return $p
  } catch {
    $p.detail = $_.Exception.Message
    return $p
  }
}

function Close-SynPackage($p) {
  if (-not $p) { return }
  try { if ($p.zip) { $p.zip.Dispose() } } catch { }
  try { if ($p.fs) { $p.fs.Close() } } catch { }
  $p.zip = $null; $p.fs = $null; $p.entries = @{}
}

# Opens, reads the manifest, closes. For the list.
function Read-SynPackage([string]$name) {
  $p = Open-SynPackage $name
  try { return @{ valid = $p.valid; error = $p.error; detail = $p.detail; manifest = $p.manifest } }
  finally { Close-SynPackage $p }
}

function Get-SynTransferList {
  $dir = Get-SynTransferDir
  $r = [ordered]@{
    ok = $true; dir = $dir; dirExists = (Test-Path -LiteralPath $dir -PathType Container)
    dirProblem = (Get-SynTransferDirProblem)
    computer = [string]$env:COMPUTERNAME; claudeRunning = (Test-SynMoveBlocked)
    desktopFound = (@(Get-SynDesktopSessionDirs).Count -gt 0)
    packages = @(); imports = @()
  }
  $list = New-Object System.Collections.Generic.List[object]
  if ($r.dirExists) {
    $root = Get-ClaudeProjectsRoot
    $newCache = @{}
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.zip' -File -ErrorAction SilentlyContinue)) {
      if ($f.Name -notmatch $script:RxSynPackage) { continue }
      $key = '{0}|{1}|{2}' -f $f.FullName, $f.Length, $f.LastWriteTimeUtc.Ticks
      $pk = $script:SynPackageCache[$key]
      if (-not $pk) { $pk = Read-SynPackage $f.Name }
      $newCache[$key] = $pk
      $row = [ordered]@{ name = $f.Name; sizeBytes = $f.Length; modified = $f.LastWriteTimeUtc.ToString('o'); valid = [bool]$pk.valid; error = [string]$pk.error }
      if ($pk.valid) {
        $m = $pk.manifest
        $s = $m.session
        $cwd = [string]$s.cwd
        $row.title = [string]$s.title
        $row.project = [string]$s.projectName
        $row.cwd = $cwd
        $row.fromComputer = [string]$m.source.computer
        $row.fromUser = [string]$m.source.user
        $row.createdAt = [string]$m.createdAt
        $row.lastActivityAt = [string]$s.lastActivityAt
        $row.files = @($m.files).Count
        $row.totalBytes = [int64](Get-SynProp $m 'totalBytes' 0)
        $row.hasDesktop = [bool]([string]$s.desktopSessionId)
        $row.sessionKey = [string]$s.mainCliSessionId
        $row.sameComputer = ([string]$m.source.computer -eq [string]$env:COMPUTERNAME)
        $row.cwdExists = (Test-Path -LiteralPath $cwd -PathType Container)
        $row.present = (Test-Path -LiteralPath (Join-Path (Join-Path $root (Get-ClaudeFolderName $cwd)) ([string]$s.mainCliSessionId + '.jsonl')) -PathType Leaf)
        $row.older = $false
      }
      $list.Add($row)
    }
    $script:SynPackageCache = $newCache
  }
  # Readable packages first, newest first; files that cannot be read at the end.
  $sorted = @($list | Sort-Object -Property @{ Expression = { if ($_.valid) { 0 } else { 1 } } }, @{ Expression = { if ($_.createdAt) { $_.createdAt } else { $_.modified } }; Descending = $true })
  # An older package of the same conversation from the same computer.
  $seen = @{}
  foreach ($row in $sorted) {
    if (-not $row.valid) { continue }
    $k = $row.sessionKey + '|' + $row.fromComputer
    if ($seen.ContainsKey($k)) { $row.older = $true } else { $seen[$k] = 1 }
  }
  $r.packages = $sorted

  $hist = New-Object System.Collections.Generic.List[object]
  $bdir = Join-Path (Get-SynHome) 'backups'
  if (Test-Path -LiteralPath $bdir) {
    foreach ($f in @(Get-ChildItem -LiteralPath $bdir -Filter '*-transfer-import.json' -File | Sort-Object Name -Descending | Select-Object -First 30)) {
      try {
        $m = Read-SynJson $f.FullName
        $hist.Add([ordered]@{ manifest = $f.Name; at = [string]$m.at; title = [string]$m.title; fromComputer = [string]$m.fromComputer; files = @($m.items).Count; undoneAt = [string]$m.undoneAt })
      } catch { }
    }
  }
  $r.imports = $hist.ToArray()
  return $r
}

# ---------- take (transfer folder -> this computer) ----------

# Where the project of a package is on this computer.
function Get-SynTransferTargets($manifest) {
  $s = $manifest.session
  $cwd = [string]$s.cwd
  $t = @{ same = $false; candidates = @() }
  if (Test-Path -LiteralPath $cwd -PathType Container) { $t.same = $true; $t.candidates = @($cwd); return $t }
  $cands = New-Object System.Collections.Generic.List[string]
  $root = ([string](Get-SynConfig).codeRoot).TrimEnd('\', '/')
  $origin = [string](Get-SynProp $s 'originCwd' '')
  $names = New-Object System.Collections.Generic.List[string]
  foreach ($p in @($cwd, $origin)) {
    if (-not $p) { continue }
    $leaf = [System.IO.Path]::GetFileName($p.TrimEnd('\', '/'))
    if ($leaf -and -not $names.Contains($leaf)) { $names.Add($leaf) }
  }
  if ($origin -and $origin -ne $cwd -and (Test-Path -LiteralPath $origin -PathType Container)) { $cands.Add($origin) }
  if ($root) {
    foreach ($leaf in $names) {
      $p = [System.IO.Path]::Combine($root, $leaf)
      if ((Test-Path -LiteralPath $p -PathType Container) -and -not ($cands | Where-Object { $_ -ieq $p })) { $cands.Add($p) }
    }
  }
  $t.candidates = $cands.ToArray()
  return $t
}

# Where the Desktop record goes: same account and organization as on the sending computer,
# else the only account folder of this computer, else nowhere.
function Resolve-SynDesktopTarget($manifest) {
  $s = $manifest.session
  $d = [ordered]@{ mode = 'noRecord'; dir = ''; sameAccount = $false; tombstone = $false }
  if (-not [string]$s.desktopSessionId) { return $d }
  $dirs = @(Get-SynDesktopSessionDirs)
  if ($dirs.Count -eq 0) { $d.mode = 'none'; return $d }
  $match = @($dirs | Where-Object { $_.account -eq [string]$s.accountId -and $_.org -eq [string]$s.orgId } | Sort-Object -Property { $_.lastWrite } -Descending)
  $pick = $null
  if ($match.Count -ge 1) { $pick = $match[0]; $d.sameAccount = $true }
  elseif ($dirs.Count -eq 1) { $pick = $dirs[0] }
  else { $d.mode = 'ambiguous'; return $d }
  $d.mode = 'record'
  $d.dir = $pick.path
  # Claude Desktop leaves a small file "deleted_<id>" when a session is deleted in its list.
  $uuid = ([string]$s.desktopSessionId) -replace '^local_', ''
  $d.tombstone = (Test-Path -LiteralPath (Join-Path $pick.path ('deleted_' + $uuid)))
  return $d
}

# SHA-256 of the first $count bytes of a zip entry ('' when the entry is shorter).
function Get-SynEntryPrefixSha($entry, [int64]$count) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $zs = $entry.Open()
  $buf = New-Object byte[] 1048576
  $left = $count
  try {
    while ($left -gt 0) {
      $want = $buf.Length
      if ($left -lt $want) { $want = [int]$left }
      $n = $zs.Read($buf, 0, $want)
      if ($n -le 0) { return '' }
      [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
      $left -= $n
    }
    [void]$sha.TransformFinalBlock($buf, 0, 0)
    return (ConvertTo-SynHex $sha.Hash)
  } finally { $zs.Close(); $sha.Dispose() }
}

# SHA-256 of the first $count bytes of a file on this computer ('' when the file is shorter).
function Get-SynFilePrefixSha([string]$path, [int64]$count) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $fs = Open-SynSharedRead $path
  $buf = New-Object byte[] 1048576
  $left = $count
  try {
    while ($left -gt 0) {
      $want = $buf.Length
      if ($left -lt $want) { $want = [int]$left }
      $n = $fs.Read($buf, 0, $want)
      if ($n -le 0) { return '' }
      [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
      $left -= $n
    }
    [void]$sha.TransformFinalBlock($buf, 0, 0)
    return (ConvertTo-SynHex $sha.Hash)
  } finally { $fs.Close(); $sha.Dispose() }
}

# True when the file on this computer is exactly the start of the incoming copy: the other computer only
# added to it, so nothing of this computer is lost by the replace.
function Test-SynLocalIsStart($pkg, $w, [string]$path) {
  $len = (New-Object System.IO.FileInfo($path)).Length
  if ($len -ge $w.size) { return $false }
  if ($len -eq 0) { return $true }
  $want = Get-SynSha256File $path
  if ($w.bytes) {
    $part = New-Object byte[] $len
    [System.Array]::Copy([byte[]]$w.bytes, $part, $len)
    return ((Get-SynSha256Bytes $part) -eq $want)
  }
  return ((Get-SynEntryPrefixSha $pkg.entries[$w.entry] $len) -eq $want)
}

# The plan of an import. Nothing is written. Returns @{ plan (for the page); work (for apply) }.
function Get-SynTransferPlan($pkg, [string]$TargetCwd) {
  $m = $pkg.manifest
  $s = $m.session
  $cwd = [string]$s.cwd
  $plan = [ordered]@{
    ok = $false; applied = $false; package = (Split-Path -Leaf $pkg.path)
    title = [string]$s.title; fromComputer = [string]$m.source.computer; createdAt = [string]$m.createdAt
    cwd = $cwd; targetCwd = ''; pathMode = ''; candidates = @(); experimental = $false
    projectPath = ''; desktop = $null; archived = [bool](Get-SynProp $s 'archived' $false)
    items = @(); add = 0; same = 0; replace = 0; conflict = 0; both = 0; sidecar = 0; bridgeCleared = 0
    claudeRunning = (Test-SynMoveBlocked); needsConfirm = $false; message = $null
  }
  $out = @{ plan = $plan; work = @() }

  $tg = Get-SynTransferTargets $m
  $plan.candidates = @($tg.candidates)
  if ($tg.same) { $plan.pathMode = 'same'; $plan.targetCwd = $cwd }
  elseif ($tg.candidates.Count -eq 0) {
    $plan.pathMode = 'missing'
    $plan.message = @{ key = 'transfer.err.noCwd'; vars = @{ cwd = $cwd } }
    return $out
  } elseif (-not $TargetCwd) {
    $plan.pathMode = 'choose'
    $plan.ok = $true
    return $out
  } else {
    $hit = @($tg.candidates | Where-Object { $_ -ieq $TargetCwd.TrimEnd('\', '/') })
    if ($hit.Count -eq 0) { $plan.pathMode = 'choose'; $plan.message = @{ key = 'transfer.err.badTarget' }; return $out }
    $plan.pathMode = 'changed'; $plan.targetCwd = $hit[0]; $plan.experimental = $true
  }

  $dt = Resolve-SynDesktopTarget $m
  $plan.desktop = $dt
  if ($dt.mode -eq 'ambiguous') { $plan.message = @{ key = 'transfer.err.manyAccounts' }; return $out }
  if ($dt.mode -eq 'record' -and -not $dt.sameAccount) { $plan.experimental = $true }

  $projPath = Join-Path (Get-ClaudeProjectsRoot) (Get-ClaudeFolderName $plan.targetCwd)
  $plan.projectPath = $projPath
  $work = New-Object System.Collections.Generic.List[object]
  $shown = New-Object System.Collections.Generic.List[object]
  foreach ($f in @($m.files)) {
    $en = [string]$f.entry
    $kind = [string]$f.kind
    if ($kind -eq 'desktop' -and $dt.mode -ne 'record') { continue }
    $w = @{ entry = $en; kind = $kind; rawSha = [string]$f.sha256; expectedSha = [string]$f.sha256; size = [int64]$f.size; stamp = [string]$f.stamp; bytes = $null; target = ''; name = ''; action = '' }
    if ($kind -eq 'desktop') {
      $w.name = $en.Substring('desktop/'.Length)
      $w.target = Join-Path $dt.dir $w.name
      # The record is small: read it now, check it, and apply the text edits.
      $ms = New-Object System.IO.MemoryStream
      $zs = $pkg.entries[$en].Open()
      try { $zs.CopyTo($ms) } finally { $zs.Close() }
      $raw = $ms.ToArray()
      if ((Get-SynSha256Bytes $raw) -ne $w.rawSha) { $plan.message = @{ key = 'transfer.err.hash' }; return $out }
      $newCwd = ''
      if ($plan.pathMode -eq 'changed') { $newCwd = $plan.targetCwd }
      $conv = Convert-SynDesktopRecord ([System.Text.Encoding]::UTF8.GetString($raw)) @($cwd, [string](Get-SynProp $s 'originCwd' '')) $newCwd
      $plan.bridgeCleared = $conv.bridgeCleared
      if ($conv.text -ne [System.Text.Encoding]::UTF8.GetString($raw)) {
        $w.bytes = $script:Utf8NoBom.GetBytes($conv.text)
        $w.expectedSha = Get-SynSha256Bytes $w.bytes
        $w.size = [int64]$w.bytes.Length
      } else { $w.bytes = $raw }
    } else {
      $rel = $en.Substring('projects/'.Length)
      $w.name = $rel
      $w.target = Join-Path $projPath ($rel.Replace('/', '\'))
    }
    if (-not (Test-Path -LiteralPath $w.target)) { $w.action = 'add' }
    elseif (Test-Path -LiteralPath $w.target -PathType Container) { $plan.message = @{ key = 'transfer.err.badPackage'; vars = @{ error = 'a folder is in the way: ' + $w.target } }; return $out }
    else {
      $fi = New-Object System.IO.FileInfo($w.target)
      $same = $false
      if ($fi.Length -eq $w.size) { $same = ((Get-SynSha256File $w.target) -eq $w.expectedSha) }
      if ($same) { $w.action = 'same' }
      elseif ($kind -eq 'desktop') {
        # Decided below, after the files of the conversation.
        $w.action = 'pending'
        $w.newer = ((ConvertTo-SynUtc $w.stamp) -gt (ConvertTo-SynUtc (Get-SynFileStamp $w.target $kind)))
      } else {
        # Replace without a question only when the copy here is the start of the incoming copy (the
        # other computer only added to it). A conversation that went on on BOTH computers is a
        # conflict, also when the incoming copy has the later time: Synedria asks first.
        if (Test-SynLocalIsStart $pkg $w $w.target) { $w.action = 'replace' }
        else {
          $w.action = 'conflict'
          # Not "both" when the incoming copy is only the start of the copy here (an older package).
          $lenHere = (New-Object System.IO.FileInfo($w.target)).Length
          $older = ($lenHere -gt $w.size) -and ((Get-SynFilePrefixSha $w.target $w.size) -eq $w.expectedSha)
          if (-not $older) { $w.both = $true }
        }
      }
    }
    $work.Add($w)
  }
  # The Desktop record follows the conversation: a conflict there is a conflict here; a conversation that
  # only grew replaces its record too. Only when every file of the conversation is the same does the
  # time of the record decide (a record that is newer here is never replaced without a question).
  $anyConflict = @($work | Where-Object { $_.kind -ne 'desktop' -and $_.action -eq 'conflict' }).Count -gt 0
  $anyNew = @($work | Where-Object { $_.kind -ne 'desktop' -and ($_.action -eq 'replace' -or $_.action -eq 'add') }).Count -gt 0
  foreach ($w in $work) {
    if ($w.action -ne 'pending') { continue }
    if ($anyConflict) { $w.action = 'conflict' }
    elseif ($anyNew -or $w.newer) { $w.action = 'replace' }
    else { $w.action = 'conflict' }
  }
  foreach ($w in $work) {
    $plan[$w.action]++
    if ($w.kind -eq 'sidecar') { $plan.sidecar++ }
    if ($w.both) { $plan.both++ }
    if ($w.kind -ne 'sidecar' -or ($w.action -ne 'add' -and $w.action -ne 'same' -and $shown.Count -lt 60)) {
      $shown.Add([ordered]@{ name = $w.name; kind = $w.kind; action = $w.action; target = $w.target; size = $w.size })
    }
  }
  $plan.items = $shown.ToArray()
  $plan.needsConfirm = ($plan.conflict -gt 0)
  $plan.ok = $true
  $out.work = $work.ToArray()
  return $out
}

# Our own temporary folders only (never user data).
function Remove-SynStaging([string]$dir) {
  $tmp = Join-Path (Get-SynHome) 'tmp'
  if (-not (Test-SynUnderRoot $dir $tmp) -or (Split-Path -Leaf $dir) -notmatch '^import-\d{8}-\d{6}-\d{3}$') { return }
  try {
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) { [System.IO.File]::Delete($f.FullName) }
    [System.IO.Directory]::Delete($dir, $false)
  } catch { }
}

function Invoke-SynTransferImport([string]$Package, [string]$TargetCwd, [switch]$Apply, [switch]$Force) {
  $pkg = Open-SynPackage $Package
  try {
    if (-not $pkg.valid) {
      $msg = @{ key = $pkg.error }
      if ($pkg.error -eq 'transfer.err.badPackage') { $msg.vars = @{ error = $pkg.detail } }
      return [ordered]@{ ok = $false; applied = $false; package = $Package; message = $msg }
    }
    $pw = Get-SynTransferPlan $pkg $TargetCwd
    $plan = $pw.plan
    if (-not $plan.ok -or -not $Apply) { return $plan }
    if ($plan.pathMode -eq 'choose') { $plan.ok = $false; $plan.message = @{ key = 'transfer.err.chooseTarget' }; return $plan }
    if (Test-SynMoveBlocked) { $plan.ok = $false; $plan.message = @{ key = 'transfer.err.claudeRunning' }; return $plan }
    $todo = @($pw.work | Where-Object { $_.action -ne 'same' })
    if ($todo.Count -eq 0) { $plan.ok = $false; $plan.message = @{ key = 'transfer.err.nothing' }; return $plan }
    if ($plan.conflict -gt 0 -and -not $Force) { $plan.ok = $false; $plan.message = @{ key = 'transfer.err.localNewer'; vars = @{ n = $plan.conflict } }; return $plan }

    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
    $stage = Join-Path (Get-SynSubDir 'tmp') ('import-' + $stamp)
    Initialize-SynDir $stage | Out-Null

    # Step 1: unpack everything into our own temporary folder and check every SHA-256.
    # Until this is done, nothing in the Claude folders is touched.
    $i = 0
    $buf = New-Object byte[] 1048576
    try {
      foreach ($w in $todo) {
        $i++
        $w.staged = Join-Path $stage ('{0:d6}' -f $i)
        if ($w.kind -eq 'desktop') {
          [System.IO.File]::WriteAllBytes($w.staged, $w.bytes)
          $got = Get-SynSha256File $w.staged
        } else {
          $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
          $zs = $pkg.entries[$w.entry].Open()
          $fo = New-Object System.IO.FileStream($w.staged, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1048576)
          try {
            while ($true) {
              $n = $zs.Read($buf, 0, $buf.Length)
              if ($n -le 0) { break }
              [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
              $fo.Write($buf, 0, $n)
            }
            [void]$sha.TransformFinalBlock($buf, 0, 0)
            $got = ConvertTo-SynHex $sha.Hash
          } finally { $fo.Close(); $zs.Close(); $sha.Dispose() }
        }
        if ($got -ne $w.expectedSha) { throw 'checksum' }
      }
    } catch {
      Remove-SynStaging $stage
      $plan.ok = $false
      if ($_.Exception.Message -eq 'checksum') { $plan.message = @{ key = 'transfer.err.hash' } }
      else { $plan.message = @{ key = 'transfer.err.badPackage'; vars = @{ error = $_.Exception.Message } } }
      Write-SynLog 'actions.log' ("transfer import FAILED before any change {0}: {1}" -f $Package, $_.Exception.Message)
      return $plan
    }

    # Step 2: put the files in place. An existing file is first copied to backups.
    # Order: files of the sibling folder, then transcripts, the Desktop record last.
    $order = @{ sidecar = 0; transcript = 1; desktop = 2 }
    $todo = @($todo | Sort-Object -Property { $order[$_.kind] })
    $backupDir = Join-Path (Get-SynSubDir 'backups') ($stamp + '-transfer')
    $done = New-Object System.Collections.Generic.List[object]
    $errors = New-Object System.Collections.Generic.List[string]
    $n = 0
    foreach ($w in $todo) {
      $n++
      try {
        $backup = ''
        $backupSha = ''
        $placing = $false
        Initialize-SynDir (Split-Path -Parent $w.target) | Out-Null
        if (Test-Path -LiteralPath $w.target -PathType Leaf) {
          Initialize-SynDir $backupDir | Out-Null
          $copy = Join-Path $backupDir ('{0:d6}-{1}' -f $n, (Split-Path -Leaf $w.target))
          [System.IO.File]::Copy($w.target, $copy, $false)
          $backupSha = Get-SynSha256File $copy
          if ($backupSha -ne (Get-SynSha256File $w.target)) { throw 'the backup copy is not complete' }
          # Only now: until here the file of this computer is untouched and must not be in the record.
          $backup = $copy
          # The backup exists: now the old file may be replaced.
          [System.IO.File]::Copy($w.staged, $w.target, $true)
          [System.IO.File]::Delete($w.staged)
        } else {
          $placing = $true
          [System.IO.File]::Move($w.staged, $w.target)
        }
        if ((Get-SynSha256File $w.target) -ne $w.expectedSha) { throw 'checksum after the copy' }
        $act = 'add'
        if ($backup) { $act = 'replace' }
        $done.Add([ordered]@{ kind = $w.kind; target = $w.target; action = $act; backup = $backup; backupSha256 = $backupSha; sha256 = $w.expectedSha })
      } catch {
        $errors.Add($w.name + ': ' + $_.Exception.Message)
        if ($backup -or ($placing -and (Test-Path -LiteralPath $w.target))) {
          # Keep it in the record, so "Undo" also handles a half-done file.
          $done.Add([ordered]@{ kind = $w.kind; target = $w.target; action = 'error'; backup = $backup; backupSha256 = $backupSha; sha256 = $w.expectedSha })
        }
        break
      }
    }
    Remove-SynStaging $stage

    $record = [ordered]@{
      at = (Get-SynNowIso); computer = [string]$env:COMPUTERNAME; package = $plan.package
      fromComputer = $plan.fromComputer; title = $plan.title
      cwd = $plan.cwd; targetCwd = $plan.targetCwd; pathMode = $plan.pathMode
      desktopSessionId = [string]$pkg.manifest.session.desktopSessionId
      cliSessionIds = @($pkg.manifest.session.cliSessionIds)
      desktopDir = [string]$plan.desktop.dir; bridgeCleared = $plan.bridgeCleared
      backupDir = $backupDir; items = $done.ToArray(); errors = $errors.ToArray(); undoneAt = ''
    }
    $mname = $stamp + '-transfer-import.json'
    Write-SynJson (Join-Path (Get-SynSubDir 'backups') $mname) $record
    Write-SynLog 'actions.log' ("transfer import {0}: {1} files, errors {2}, record {3}" -f $Package, $done.Count, $errors.Count, $mname)

    $plan.applied = $true
    $plan.manifest = $mname
    $plan.copied = $done.Count
    $plan.errors = $errors.ToArray()
    if ($errors.Count -gt 0) {
      $plan.ok = $false
      $plan.message = @{ key = 'transfer.importedErrors'; vars = @{ n = @($done | Where-Object { $_.action -ne 'error' }).Count } }
    } elseif ($plan.desktop.mode -eq 'record') {
      $plan.message = @{ key = 'transfer.imported'; vars = @{ title = $plan.title } }
    } else {
      $plan.message = @{ key = 'transfer.importedTerminal' }
    }
    return $plan
  } finally { Close-SynPackage $pkg }
}

# Undo of an import: the copied files move into a subfolder of backups, the files that were
# there before come back from their backup. Nothing is deleted.
function Undo-SynTransferImport([string]$manifest) {
  if ($manifest -notmatch $script:RxSynImportManifest) { return [ordered]@{ ok = $false; message = @{ key = 'transfer.err.noManifest' } } }
  $path = Join-Path (Join-Path (Get-SynHome) 'backups') $manifest
  if (-not (Test-Path -LiteralPath $path)) { return [ordered]@{ ok = $false; message = @{ key = 'transfer.err.noManifest' } } }
  if (Test-SynMoveBlocked) { return [ordered]@{ ok = $false; message = @{ key = 'transfer.err.claudeRunning' } } }
  $m = Read-SynJson $path
  if ([string]$m.undoneAt) { return [ordered]@{ ok = $false; message = @{ key = 'transfer.err.alreadyUndone' } } }

  $roots = New-Object System.Collections.Generic.List[string]
  $roots.Add((Get-ClaudeProjectsRoot))
  foreach ($d in (Get-SynDesktopDataDirs)) { $roots.Add((Join-Path $d 'claude-code-sessions')) }
  $backups = Join-Path (Get-SynHome) 'backups'
  $undoDir = Join-Path $backups ($manifest.Substring(0, 19) + '-transfer-undo')
  $back = 0
  $errors = New-Object System.Collections.Generic.List[string]
  $items = @($m.items)
  for ($i = $items.Count - 1; $i -ge 0; $i--) {
    $it = $items[$i]
    if (-not $it) { continue }
    $target = [string]$it.target
    $backup = [string]$it.backup
    $leaf = Split-Path -Leaf $target
    try {
      if (-not @($roots | Where-Object { Test-SynUnderRoot $target $_ }).Count) { throw 'the path is outside the Claude folders' }
      if ($backup -and -not (Test-SynUnderRoot $backup $backups)) { throw 'the backup path is outside the backups folder' }
      # First a complete copy of the backup next to the file. Only then the file of now moves away: when the
      # backup is missing or damaged, nothing changes.
      $fresh = ''
      if ($backup) {
        if (-not (Test-Path -LiteralPath $backup -PathType Leaf)) { throw 'the backup copy was not found' }
        $want = [string](Get-SynProp $it 'backupSha256' '')
        if (-not $want) { $want = Get-SynSha256File $backup }
        Initialize-SynDir (Split-Path -Parent $target) | Out-Null
        $fresh = $target + '.synedria-undo'
        [System.IO.File]::Copy($backup, $fresh, $true)
        if ((Get-SynSha256File $fresh) -ne $want) { [System.IO.File]::Delete($fresh); throw 'the backup copy is damaged' }
      }
      if (Test-Path -LiteralPath $target -PathType Leaf) {
        Initialize-SynDir $undoDir | Out-Null
        [System.IO.File]::Move($target, (Join-Path $undoDir ('{0:d6}-{1}' -f ($i + 1), $leaf)))
      }
      if ($fresh) { [System.IO.File]::Move($fresh, $target) }
      $back++
    } catch { $errors.Add($leaf + ': ' + $_.Exception.Message) }
  }
  Set-SynProp $m 'undoneAt' (Get-SynNowIso)
  Set-SynProp $m 'undoDir' $undoDir
  Set-SynProp $m 'undoErrors' $errors.ToArray()
  Write-SynJson $path $m
  Write-SynLog 'actions.log' ("undo transfer import {0}: {1} files, errors {2}" -f $manifest, $back, $errors.Count)
  $ok = ($errors.Count -eq 0)
  return [ordered]@{ ok = $ok; back = $back; errors = $errors.ToArray(); message = @{ key = $(if ($ok) { 'transfer.undone' } else { 'transfer.undoneErrors' }); vars = @{ n = $back; e = $errors.Count } } }
}
