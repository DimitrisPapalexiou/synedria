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
# A file with several conversations (app\lib\sessionfile.ps1): version 2 of the same format. Each
# conversation inside it is a complete version 1 package. A Synedria before 0.9.3 says "newer version".
$script:SynSeveralVersion = 2
# Limits for a package. It comes from outside: from a shared folder or from a file that somebody gave.
$script:SynLimits = @{
  fileBytes      = 4GB     # the file itself
  conversations  = 200     # in one file
  entries        = 20000   # files in one package
  directoryBytes = 64MB    # the list of names at the end of the zip
  manifestBytes  = 16MB
  recordBytes    = 100MB   # one Claude Desktop record
  recordsBytes   = 200MB   # the Claude Desktop records of all the conversations in one file: they are read into memory
  unpackedBytes  = 8GB     # everything in one file, unpacked
  ratio          = 200     # unpacked : packed, checked only above ratioFrom
  ratioFrom      = 1GB
  spareBytes     = 200MB   # stays free on the disk
}
# In a package only the real form of an id is accepted: a UUID. An id is a file name and a folder name next to
# "memory", which Claude reads in every new conversation: the word "memory" must never pass as an id.
$script:RxSynUuid = '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z'
$script:RxSynDesktopId = '^local_[A-Za-z0-9-]{1,80}$'
$script:RxSynFolderId = '^[A-Za-z0-9_-]{1,80}$'
$script:RxSynPackage = '^[A-Za-z0-9][A-Za-z0-9._-]{0,180}\.zip$'
# A file is first written next to its place under this name, then it takes the place in one step. Shorter than any
# name of a conversation, and never the name of a file in a package.
$script:SynHelperName = '~syn.tmp'
$script:RxSynTempDir = '^((upload|save)-[0-9a-f]{32}|import-\d{8}-\d{6}-\d{3})$'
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
    if ($seg -eq $script:SynHelperName) { return $false }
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

# All bytes of a zip entry. Stops when there are more than $max: the size in the zip can be a lie.
function Read-SynEntryBytes($entry, [int64]$max) {
  $ms = New-Object System.IO.MemoryStream
  $zs = $entry.Open()
  $buf = New-Object byte[] 65536
  try {
    while ($true) {
      $n = $zs.Read($buf, 0, $buf.Length)
      if ($n -le 0) { break }
      if ($ms.Length + $n -gt $max) { throw 'a file in the package is larger than it says' }
      $ms.Write($buf, 0, $n)
    }
  } finally { $zs.Close() }
  return , $ms.ToArray()
}

# Unpacks one entry into a NEW file and returns its SHA-256. Never writes more than $size bytes: with one
# byte more it throws 'checksum' (the content is not what the manifest says).
function Expand-SynEntry($entry, [string]$dst, [int64]$size) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $buf = New-Object byte[] 1048576
  $total = [int64]0
  $zs = $entry.Open()
  try {
    $fo = New-Object System.IO.FileStream($dst, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1048576)
    try {
      while ($true) {
        $n = $zs.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        $total += $n
        if ($total -gt $size) { throw 'checksum' }
        [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
        $fo.Write($buf, 0, $n)
      }
    } finally { $fo.Close() }
    [void]$sha.TransformFinalBlock($buf, 0, 0)
    return (ConvertTo-SynHex $sha.Hash)
  } finally { $zs.Close(); $sha.Dispose() }
}

# How many bytes the list of names of a zip can have: from where it starts to the end record.
# -1 when there is no end record (not a zip). .NET reads the whole list into memory at once, so a file
# with millions of names must be refused before it is opened.
function Get-SynZipDirectorySize($fs) {
  $len = [int64]$fs.Length
  if ($len -lt 22) { return [int64]-1 }
  $take = [int][Math]::Min([int64]65557, $len)
  $b = New-Object byte[] $take
  [void]$fs.Seek($len - $take, [System.IO.SeekOrigin]::Begin)
  $have = 0
  while ($have -lt $take) {
    $n = $fs.Read($b, $have, $take - $have)
    if ($n -le 0) { break }
    $have += $n
  }
  $at = -1
  for ($i = $have - 22; $i -ge 0; $i--) {
    if ($b[$i] -eq 0x50 -and $b[$i + 1] -eq 0x4b -and $b[$i + 2] -eq 5 -and $b[$i + 3] -eq 6) { $at = $i; break }
  }
  if ($at -lt 0) { [void]$fs.Seek(0, [System.IO.SeekOrigin]::Begin); return [int64]-1 }
  $end = $len - $take + $at
  $start = [int64][System.BitConverter]::ToUInt32($b, $at + 16)
  # Zip64 (more than 65,535 names or 4 GB): a field of the end record is full, and the real numbers are in
  # another record. Its locator must be right before the end record: .NET also searches further up, so a zip
  # that has it somewhere else could show this check one list and .NET another one.
  $full = $false
  foreach ($o in 4, 6, 8, 10) { if ([System.BitConverter]::ToUInt16($b, $at + $o) -eq 65535) { $full = $true } }
  foreach ($o in 12, 16) { if ([System.BitConverter]::ToUInt32($b, $at + $o) -eq 4294967295) { $full = $true } }
  $loc = New-Object byte[] 20
  $hasLoc = $false
  if ($end -ge 20) {
    [void]$fs.Seek($end - 20, [System.IO.SeekOrigin]::Begin)
    $hasLoc = ($fs.Read($loc, 0, 20) -eq 20 -and [System.BitConverter]::ToUInt32($loc, 0) -eq 0x07064b50)
  }
  if ($full -or $hasLoc) {
    $start64 = [int64]-1
    if ($hasLoc) {
      $pos64 = [System.BitConverter]::ToInt64($loc, 8)
      if ($pos64 -ge 0 -and $pos64 -le $end - 76) {
        $rec64 = New-Object byte[] 56
        [void]$fs.Seek($pos64, [System.IO.SeekOrigin]::Begin)
        if ($fs.Read($rec64, 0, 56) -eq 56 -and [System.BitConverter]::ToUInt32($rec64, 0) -eq 0x06064b50) { $start64 = [System.BitConverter]::ToInt64($rec64, 48) }
      }
    }
    if ($start64 -lt 0) { [void]$fs.Seek(0, [System.IO.SeekOrigin]::Begin); return [int64]-1 }
    # The longer of the two lists counts.
    if ($start64 -lt $start) { $start = $start64 }
  }
  [void]$fs.Seek(0, [System.IO.SeekOrigin]::Begin)
  if ($start -gt $end) { return [int64]0 }
  return [int64]($end - $start)
}

# True when the disk of $path has room for $need more bytes. A network folder cannot be asked: true.
function Test-SynFreeSpace([string]$path, [int64]$need) {
  try {
    $root = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($path))
    if ($root -notmatch '^[A-Za-z]:') { return $true }
    return (((New-Object System.IO.DriveInfo($root)).AvailableFreeSpace - $need) -ge $script:SynLimits.spareBytes)
  } catch { return $true }
}

# Copies a file so that it is really on the disk when this returns (a power cut after it loses nothing). The time
# of the file goes with it. -New: only when there is no file yet.
function Copy-SynFileFlushed([string]$src, [string]$dst, [switch]$New) {
  $mode = [System.IO.FileMode]::Create
  if ($New) { $mode = [System.IO.FileMode]::CreateNew }
  $time = (New-Object System.IO.FileInfo($src)).LastWriteTimeUtc
  $from = Open-SynSharedRead $src
  try {
    $to = New-Object System.IO.FileStream($dst, $mode, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1048576)
    try { $from.CopyTo($to, 1048576); $to.Flush($true) } finally { $to.Close() }
  } finally { $from.Close() }
  try { [System.IO.File]::SetLastWriteTimeUtc($dst, $time) } catch { }
}

# The helper file next to $target (see $script:SynHelperName).
function Get-SynHelperPath([string]$target) { return (Join-Path (Split-Path -Parent $target) $script:SynHelperName) }
function Remove-SynHelper([string]$target) {
  $h = Get-SynHelperPath $target
  if (Test-Path -LiteralPath $h -PathType Leaf) { try { [System.IO.File]::Delete($h) } catch { } }
}

# "000012-<name>" in the backups: a long name keeps its end only, so that the path there is not too long.
function Get-SynBackupLeaf([int]$no, [string]$target) {
  $leaf = Split-Path -Leaf $target
  if ($leaf.Length -gt 60) { $leaf = $leaf.Substring($leaf.Length - 60) }
  return ('{0:d6}-{1}' -f $no, $leaf)
}

# Windows PowerShell 5.1 works with paths of up to 259 characters (a folder: 247). With such a folder the helper file
# (8 characters) fits too.
function Test-SynPathTooLong([string]$path) {
  if ($path.Length -gt 259) { return $true }
  $at = $path.LastIndexOf('\')
  return ($at -gt 247)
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

# The few top-level fields of a Desktop record that Synedria reads. The format is undocumented. Every field has
# its type: a text inside a list, or a number in the place of a text, is not taken.
function Get-SynRecordInfo([string]$text) {
  $info = [ordered]@{
    sessionId = ''; cliSessionId = ''; lastAssistantCliSessionId = ''; prior = @()
    cwd = ''; originCwd = ''; title = ''; archived = $false
    lastActivityAt = [int64]0; createdAt = [int64]0; worktree = $false
    titleSource = ''; model = ''; effort = ''
  }
  $top = $null
  try { $top = Get-SynJsonTop $text } catch { return $info }
  foreach ($k in 'sessionId', 'cliSessionId', 'lastAssistantCliSessionId', 'cwd', 'originCwd', 'title', 'titleSource', 'model', 'effort') {
    if (-not $top.ContainsKey($k)) { continue }
    $at = $top[$k][0]; $n = $top[$k][1]
    if ($n -ge 2 -and $n -le 100000 -and $text[$at] -eq '"') { $info[$k] = [string](ConvertFrom-SynJsonFragment $text.Substring($at + 1, $n - 2)) }
  }
  foreach ($k in 'lastActivityAt', 'createdAt') {
    if (-not $top.ContainsKey($k)) { continue }
    $v = $text.Substring($top[$k][0], [Math]::Min(40, $top[$k][1]))
    if ($v -match '\A(\d{1,18})(\.\d+)?\z') { $info[$k] = [int64]$Matches[1] }
  }
  if ($top.ContainsKey('isArchived')) { $info.archived = ($text.Substring($top['isArchived'][0], $top['isArchived'][1]) -ceq 'true') }
  if ($top.ContainsKey('worktreePath')) { $info.worktree = ($text[$top['worktreePath'][0]] -eq '"' -and $top['worktreePath'][1] -gt 2) }
  if ($top.ContainsKey('priorCliSessionIds')) {
    $v = $text.Substring($top['priorCliSessionIds'][0], $top['priorCliSessionIds'][1])
    if ($v -match '\A\[\s*"[^"\\]*"\s*(?:,\s*"[^"\\]*"\s*)*\]\z') { $info.prior = @([regex]::Matches($v, '"([^"\\]+)"') | ForEach-Object { $_.Groups[1].Value }) }
  }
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

# Session id -> the record files that name it. For many conversations at once: without it, every
# conversation reads every record again (they are large).
function Get-SynDesktopRecordIndex {
  $index = @{}
  $rx = New-Object System.Text.RegularExpressions.Regex('"(?:cliSessionId|lastAssistantCliSessionId)":\s*"([^"]+)"|"priorCliSessionIds":\s*\[([^\]]*)\]')
  foreach ($sd in @(Get-SynDesktopSessionDirs)) {
    foreach ($f in @(Get-ChildItem -LiteralPath $sd.path -Filter 'local_*.json' -File -ErrorAction SilentlyContinue)) {
      $txt = ''
      try { $txt = [System.Text.Encoding]::UTF8.GetString((Read-SynSharedBytes $f.FullName)) } catch { continue }
      foreach ($m in $rx.Matches($txt)) {
        $vals = @($m.Groups[1].Value) + @([regex]::Matches($m.Groups[2].Value, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
        foreach ($v in $vals) {
          if (-not $v) { continue }
          if (-not $index.ContainsKey($v)) { $index[$v] = @{} }
          $index[$v][$f.FullName] = 1
        }
      }
    }
  }
  return $index
}

# The Desktop record of a Claude Code session id, or $null. $Index: see Get-SynDesktopRecordIndex.
function Find-SynDesktopRecord([string]$cliId, $Index) {
  $best = $null
  $needle = '"' + $cliId + '"'
  foreach ($sd in @(Get-SynDesktopSessionDirs)) {
    foreach ($f in @(Get-ChildItem -LiteralPath $sd.path -Filter 'local_*.json' -File -ErrorAction SilentlyContinue)) {
      if ($null -ne $Index -and -not ($Index.ContainsKey($cliId) -and $Index[$cliId].ContainsKey($f.FullName))) { continue }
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

# A Desktop record for another computer, made NEW from a short list of fields. Nothing else of the original
# goes through, also not a field that Synedria does not know: the original holds permissions that were given,
# tools, servers and the e-mail address of the account. Used when a file is made AND when it is taken, so a
# record that somebody wrote by hand gives no permission here.
# $info: Get-SynRecordInfo. $Ids: the transcripts that are in the package. $Cwd: the project folder.
function New-SynDesktopRecord($info, [string]$DesktopId, [string]$MainId, [string[]]$Ids, [string]$Cwd) {
  $rec = [ordered]@{ sessionId = $DesktopId; cliSessionId = $MainId }
  if ($info.lastAssistantCliSessionId -and $Ids -contains $info.lastAssistantCliSessionId) { $rec.lastAssistantCliSessionId = [string]$info.lastAssistantCliSessionId }
  $rec.priorCliSessionIds = @(@($info.prior) | Where-Object { $_ -match $script:RxSynUuid -and $Ids -contains $_ -and $_ -ne $MainId } | Select-Object -Unique)
  $rec.cwd = $Cwd
  $rec.originCwd = $Cwd
  $title = Get-SynShort (([string]$info.title) -replace '\p{Cc}', ' ') 300
  if ($title) {
    $rec.title = $title
    if ([string]$info.titleSource -cmatch '^[a-zA-Z]{1,20}\z') { $rec.titleSource = [string]$info.titleSource }
  }
  foreach ($k in 'createdAt', 'lastActivityAt') {
    # Milliseconds between the years 2000 and 2100.
    if ($info[$k] -ge 946684800000 -and $info[$k] -le 4102444800000) { $rec[$k] = [int64]$info[$k] }
  }
  $rec.isArchived = ($info.archived -eq $true)
  if ([string]$info.model -cmatch '^[A-Za-z0-9][A-Za-z0-9._:@/\[\]-]{0,79}\z') { $rec.model = [string]$info.model }
  if ([string]$info.effort -cmatch '^[a-z]{1,16}\z') { $rec.effort = [string]$info.effort }
  # Written by Synedria: the kind of record that Claude Desktop itself writes, and its own mark for a conversation
  # that was imported (which tools it had before is not known).
  $rec.recordKind = 'ccd'
  $rec.earlierToolsUnknown = $true
  $rec.permissionMode = 'default'
  $rec.sessionPermissionUpdates = @()
  $rec.bridgeSessionIds = @()
  return $rec
}

# A record in a package must say the same as the manifest. Returns '' or what is wrong. The folder of the record
# is not used (the record that is written gets the folder of the plan). It can be another one than in the
# manifest in a package of 0.9.2 when the conversation changed its folder: it is accepted when the package names
# it: in the manifest, or as a cwd in a transcript.
function Test-SynRecordMatches($info, $s, $pkg) {
  $ids = @(@($s.cliSessionIds) | ForEach-Object { [string]$_ })
  $main = [string]$s.mainCliSessionId
  if ($info.sessionId -cne [string]$s.desktopSessionId) { return 'the record has another id' }
  if ($ids -notcontains $main) { return 'the conversation itself is not in the package' }
  if ($info.cliSessionId -and $info.cliSessionId -ne $main) { return 'the record names another conversation' }
  $known = @(@([string]$s.cwd, [string](Get-SynProp $s 'originCwd' '')) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\', '/') })
  foreach ($k in 'cwd', 'originCwd') {
    $v = [string]$info[$k]
    if (-not $v -or $known -contains $v.TrimEnd('\', '/')) { continue }
    $found = $false
    if ($pkg) {
      # The pattern on its own line: in a list of arguments the comma of PowerShell binds before the plus.
      $pattern = '"cwd"\s*:\s*' + [regex]::Escape((ConvertTo-SynJsonString $v $false))
      $rx = New-Object System.Text.RegularExpressions.Regex($pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
      foreach ($f in @(@($pkg.manifest.files) | Where-Object { [string]$_.kind -eq 'transcript' })) {
        if (-not $found) { $found = (Search-SynTranscript $pkg ([string]$f.entry) ([int64]$f.size) @{ hit = $rx }).hit }
      }
    }
    if (-not $found) { return ('the record names another folder: ' + (Get-SynShort $v 200)) }
  }
  return ''
}

# Changes values of the outermost object of a JSON text and leaves every other character as it is. $changes:
# key -> the new value as JSON text. A key that is missing is added at the start. Throws when the text is not
# one JSON object. (PowerShell 5.1 cannot read and write a record of Claude Desktop without changing it.)
# -Lines: a new key gets its own line, with the indent of the first key (for a file that people read).
function Set-SynJsonTop([string]$text, $changes, [switch]$Lines) {
  $top = Get-SynJsonTop $text
  $new = ''
  $gap = ''
  if ($Lines) {
    $m = [regex]::Match($text.Substring($top[''][0]), '\A\s*')
    if ($m.Value.Contains("`n")) { $gap = $m.Value }
  }
  $edits = New-Object System.Collections.Generic.List[object]
  foreach ($k in @($changes.Keys)) {
    if ($top.ContainsKey($k)) { $edits.Add(@{ from = $top[$k][0]; size = $top[$k][1]; value = [string]$changes[$k] }) }
    else {
      if ($new) { $new += ',' + $gap }
      $new += '"' + $k + '":' + $(if ($Lines) { ' ' } else { '' }) + [string]$changes[$k]
    }
  }
  $sb = New-Object System.Text.StringBuilder($text)
  foreach ($x in @($edits | Sort-Object -Property { $_.from } -Descending)) { [void]$sb.Remove($x.from, $x.size).Insert($x.from, $x.value) }
  if ($new) {
    # PSBase: a record can have a key with the name Count.
    if ($top.PSBase.Count -gt 1) { $new = $gap + $new + ',' }
    [void]$sb.Insert($top[''][0], $new)
  }
  return $sb.ToString()
}

# The JSON text without this key of the outermost object. Every other character stays as it is.
function Remove-SynJsonTop([string]$text, [string]$key) {
  $rxKey = '"' + [regex]::Escape($key) + '"\s*:\s*\z'
  $top = Get-SynJsonTop $text
  while ($top.ContainsKey($key)) {
    $end = $top[$key][0] + $top[$key][1]
    $start = [regex]::Match($text.Substring(0, $top[$key][0]), $rxKey).Index
    # With the comma after it; the last key goes with the comma before it.
    $next = [regex]::Match($text.Substring($end), '\A\s*,\s*')
    if ($next.Success) { $end += $next.Length }
    else {
      $before = [regex]::Match($text.Substring(0, $start), ',\s*\z')
      if ($before.Success) { $start = $before.Index }
    }
    $text = $text.Remove($start, $end - $start)
    $top = Get-SynJsonTop $text
  }
  return $text
}

# The record of this computer stays, with its own settings and permissions. Only what belongs to the
# conversation comes from $rec (New-SynDesktopRecord): ids, the title, the last activity. Returns the text of the
# record; it is the text that came in when nothing differs.
function Merge-SynDesktopRecord([string]$text, $rec) {
  $have = Get-SynRecordInfo $text
  $set = [ordered]@{}
  if ($have.cliSessionId -ne $rec.cliSessionId) { $set.cliSessionId = ConvertTo-SynJsonString $rec.cliSessionId $false }
  if ($rec.Contains('lastAssistantCliSessionId') -and $have.lastAssistantCliSessionId -ne $rec.lastAssistantCliSessionId) {
    $set.lastAssistantCliSessionId = ConvertTo-SynJsonString $rec.lastAssistantCliSessionId $false
  }
  # No older part gets lost: the ids of this computer stay in the list, also the one that was the current one.
  $prior = New-Object System.Collections.Generic.List[string]
  foreach ($x in @($have.prior) + @($have.cliSessionId) + @($rec.priorCliSessionIds)) {
    if ($x -and $x -ne $rec.cliSessionId -and -not $prior.Contains($x)) { $prior.Add($x) }
  }
  $was = @(@($have.prior) | Where-Object { $_ -ne $rec.cliSessionId })
  if ($prior.Count -ne $was.Count) { $set.priorCliSessionIds = '[' + (@($prior | ForEach-Object { ConvertTo-SynJsonString $_ $false }) -join ',') + ']' }
  if ($rec.Contains('title') -and $have.title -cne $rec.title -and (Get-SynShort ($have.title -replace '\p{Cc}', ' ') 300) -cne $rec.title) {
    $set.title = ConvertTo-SynJsonString $rec.title $false
    if ($rec.Contains('titleSource')) { $set.titleSource = ConvertTo-SynJsonString $rec.titleSource $false }
  }
  if ($rec.Contains('lastActivityAt') -and $have.lastActivityAt -ne $rec.lastActivityAt) { $set.lastActivityAt = $rec.lastActivityAt.ToString($script:Inv) }
  if ($set.Count -eq 0) { return $text }
  return (Set-SynJsonTop $text $set)
}

# ---------- send (this computer -> transfer folder) ----------

# Streams one file into the zip and returns its size and SHA-256 (of the bytes that went in).
# -Store: without compression (for a file that is a zip already).
function Add-SynZipFile($zip, [string]$src, [string]$entryName, [switch]$Store) {
  $fi = New-Object System.IO.FileInfo($src)
  $before = $fi.Length
  $level = [System.IO.Compression.CompressionLevel]::Fastest
  if ($Store) { $level = [System.IO.Compression.CompressionLevel]::NoCompression }
  $entry = $zip.CreateEntry($entryName, $level)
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

# One small entry from memory.
function Add-SynZipBytes($zip, [byte[]]$bytes, [string]$entryName) {
  $entry = $zip.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Fastest)
  $out = $entry.Open()
  try { $out.Write($bytes, 0, $bytes.Length) } finally { $out.Close() }
}

# A conversation that changed its folder in the middle: its file is in the history folder of the new place, and
# its first lines still name the old one. The folder whose history folder name is $Project, or ''. Read only.
function Find-SynFolderInTranscript([string]$Path, [string]$Project) {
  $pattern = '"(?:cwd|relocatedCwd)"\s*:\s*"((?:[^"\\]|\\.)+)"'
  $rx = New-Object System.Text.RegularExpressions.Regex($pattern)
  $seen = New-Object 'System.Collections.Generic.HashSet[string]'
  $fs = $null; $sr = $null
  try {
    $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]'ReadWrite, Delete')
    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $false, 65536)
    while ($null -ne ($line = $sr.ReadLine())) {
      foreach ($m in $rx.Matches($line)) {
        $raw = $m.Groups[1].Value
        if (-not $seen.Add($raw)) { continue }
        $v = ''
        try { $v = [string](ConvertFrom-Json ('{"v":"' + $raw + '"}')).v } catch { continue }
        if ($v -and (Get-ClaudeFolderName $v) -eq $Project) { return $v }
      }
    }
  } catch { } finally { if ($sr) { $sr.Dispose() } elseif ($fs) { $fs.Dispose() } }
  return ''
}

# What a conversation is on this computer: its Desktop record, its session ids, its code folder, its title
# and the files that belong to it. Read only. $null when the conversation is not here.
# $Index: see Get-SynDesktopRecordIndex.
function Get-SynSessionSource([string]$Project, [string]$Id, $Index) {
  if ($Project -notmatch '^[A-Za-z0-9-]{1,260}$' -or $Id -notmatch $script:RxSynUuid) { return $null }
  $projDir = Join-Path (Get-ClaudeProjectsRoot) $Project
  $mainFile = Join-Path $projDir ($Id + '.jsonl')
  if (-not (Test-Path -LiteralPath $mainFile -PathType Leaf)) { return $null }

  $sinfo = Read-SynSessionFile (Get-Item -LiteralPath $mainFile)
  $rec = Find-SynDesktopRecord $Id $Index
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

  # Session ids of this conversation: the current one first, then older ones (priorCliSessionIds).
  $ids = New-Object System.Collections.Generic.List[string]
  $mainId = $Id
  if ($recInfo) {
    if ($recInfo.cliSessionId -match $script:RxSynUuid) { $mainId = $recInfo.cliSessionId }
    foreach ($x in @($mainId, $recInfo.lastAssistantCliSessionId) + @($recInfo.prior) + @($Id)) {
      if ($x -and $x -match $script:RxSynUuid -and -not $ids.Contains($x)) { $ids.Add($x) }
    }
  } else { $ids.Add($Id) }

  # The code folder: the one whose history folder name is this project folder.
  $cwd = ''
  foreach ($c in @($(if ($recInfo) { $recInfo.cwd } else { '' }), [string]$sinfo.cwd)) {
    if ($c -and (Get-ClaudeFolderName $c) -eq $Project) { $cwd = $c; break }
  }
  if (-not $cwd) { $cwd = Find-SynFolderInTranscript $mainFile $Project }
  if (-not $cwd) { if ($recInfo -and $recInfo.cwd) { $cwd = $recInfo.cwd } else { $cwd = [string]$sinfo.cwd } }
  if (-not $cwd) { return $null }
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
  $bytes = [int64]0
  foreach ($sid in $ids) {
    $jf = Join-Path $projDir ($sid + '.jsonl')
    if (-not (Test-Path -LiteralPath $jf -PathType Leaf)) { continue }
    $usedIds.Add($sid)
    $todo.Add(@{ src = $jf; entry = 'projects/' + $sid + '.jsonl'; kind = 'transcript' })
    $bytes += (New-Object System.IO.FileInfo($jf)).Length
    $side = Join-Path $projDir $sid
    if (Test-Path -LiteralPath $side -PathType Container) {
      $base = (Get-Item -LiteralPath $side).FullName.TrimEnd('\') + '\'
      foreach ($p in [System.IO.Directory]::EnumerateFiles($base, '*', [System.IO.SearchOption]::AllDirectories)) {
        $rel = $p.Substring($base.Length).Replace('\', '/')
        $en = 'projects/' + $sid + '/' + $rel
        if (-not (Test-SynSafeEntry $en)) { $skipped++; continue }
        $todo.Add(@{ src = $p; entry = $en; kind = 'sidecar' })
        $bytes += (New-Object System.IO.FileInfo($p)).Length
      }
    }
  }
  if ($usedIds.Count -eq 0) { return $null }
  if ($rec -and -not $usedIds.Contains($mainId)) {
    # The transcript that the record names is not in this folder: without it the record helps nobody.
    $rec = $null; $recBytes = $null; $recInfo = $null; $mainId = $Id
  }
  # The record leaves this computer only as the short list of fields.
  if ($rec) { $recBytes = $script:Utf8NoBom.GetBytes((ConvertTo-SynJson (New-SynDesktopRecord $recInfo $recInfo.sessionId $mainId $usedIds.ToArray() $cwd) -Compress)) }
  return @{
    project = $Project; id = $Id; mainId = $mainId; sinfo = $sinfo; rec = $rec; recBytes = $recBytes; recInfo = $recInfo
    cwd = $cwd; originCwd = $originCwd; title = $title; usedIds = $usedIds.ToArray(); todo = $todo.ToArray(); skipped = $skipped; bytes = $bytes
  }
}

# The "source" part of a manifest: this computer and its versions.
function Get-SynPackageFrom {
  $cc = Find-SynClaudeCode
  $dk = Get-SynDesktopInfo
  return [ordered]@{
    computer = [string]$env:COMPUTERNAME; user = [string]$env:USERNAME; synedria = $script:SynVersion
    claudeCode = [string]$cc.version; desktop = [string]$dk.version; desktopKind = [string]$dk.kind
  }
}

# Writes one conversation (Get-SynSessionSource) as one package into the new file $path.
function Write-SynPackage($source, [string]$path, $from) {
  $recInfo = $source.recInfo
  $files = New-Object System.Collections.Generic.List[object]
  $bytes = [int64]0
  $changed = $false
  $fsOut = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Create, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
  $zip = New-Object System.IO.Compression.ZipArchive($fsOut, [System.IO.Compression.ZipArchiveMode]::Create, $false, [System.Text.Encoding]::UTF8)
  try {
    foreach ($it in $source.todo) {
      $a = Add-SynZipFile $zip $it.src $it.entry
      if ($a.changed) { $changed = $true }
      $bytes += $a.size
      $files.Add([ordered]@{ entry = $it.entry; kind = $it.kind; size = $a.size; sha256 = $a.sha256; modifiedAt = $a.modifiedAt; stamp = (Get-SynFileStamp $it.src $it.kind) })
    }
    if ($source.recBytes) {
      $recBytes = [byte[]]$source.recBytes
      $en = 'desktop/' + $recInfo.sessionId + '.json'
      Add-SynZipBytes $zip $recBytes $en
      $bytes += $recBytes.Length
      $st = ConvertFrom-SynEpochMs $recInfo.lastActivityAt
      $mod = (New-Object System.IO.FileInfo($source.rec.file)).LastWriteTimeUtc.ToString('o')
      if (-not $st) { $st = $mod }
      $files.Add([ordered]@{ entry = $en; kind = 'desktop'; size = [int64]$recBytes.Length; sha256 = (Get-SynSha256Bytes $recBytes); modifiedAt = $mod; stamp = $st })
    }
    $manifest = [ordered]@{
      format        = $script:SynTransferFormat
      formatVersion = $script:SynTransferVersion
      createdAt     = (Get-SynNowIso)
      source        = $from
      session       = [ordered]@{
        title = $source.title; cwd = $source.cwd; originCwd = $source.originCwd
        projectName = (Split-Path -Leaf $source.cwd); projectFolder = $source.project
        mainCliSessionId = $source.mainId; cliSessionIds = $source.usedIds
        desktopSessionId = $(if ($recInfo) { $recInfo.sessionId } else { '' })
        accountId = $(if ($source.rec) { $source.rec.dir.account } else { '' })
        orgId = $(if ($source.rec) { $source.rec.dir.org } else { '' })
        archived = $(if ($recInfo) { $recInfo.archived } else { $false })
        worktree = [bool](($recInfo -and $recInfo.worktree) -or ($source.cwd -match '\\\.claude\\worktrees\\'))
        startedAt = [string]$source.sinfo.start; lastActivityAt = [string]$source.sinfo.last
      }
      totalBytes    = $bytes
      files         = $files.ToArray()
    }
    Add-SynZipBytes $zip ($script:Utf8NoBom.GetBytes((ConvertTo-SynJson $manifest) + "`n")) 'manifest.json'
  } finally { if ($zip) { $zip.Dispose() }; $fsOut.Close() }
  return @{ files = $files.Count; changed = $changed; sizeBytes = (New-Object System.IO.FileInfo($path)).Length }
}

# Send one session: one zip in the transfer folder. The source is only read.
function Export-SynSession([string]$Project, [string]$Id) {
  $r = [ordered]@{ ok = $false; exported = $false; message = $null; warnings = @() }
  if ($Project -notmatch '^[A-Za-z0-9-]{1,260}$' -or $Id -notmatch $script:RxSynUuid) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }
  if (-not (Test-Path -LiteralPath (Join-Path (Join-Path (Get-ClaudeProjectsRoot) $Project) ($Id + '.jsonl')) -PathType Leaf)) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }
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
    $source = Get-SynSessionSource $Project $Id $null
    if (-not $source) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }
    if (-not $source.rec) { $warn.Add('transfer.warn.noDesktop') }
    $mainId = $source.mainId

    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $name = 'synedria-{0}-{1}-{2}-{3}.zip' -f (Get-SynSlug (Split-Path -Leaf $source.cwd) 40 'project'), (Get-SynSlug $mainId 8 'session'), (Get-SynSlug $env:COMPUTERNAME 20 'pc'), $stamp
    $final = [System.IO.Path]::Combine($dir, $name)
    if (Test-Path -LiteralPath $final) { $r.message = @{ key = 'transfer.err.exportFailed'; vars = @{ error = 'file exists: ' + $name } }; return $r }

    # Build the zip on the local disk first, then put ONE finished file in the shared folder.
    $tmpZip = Join-Path (Get-SynSubDir 'tmp') ($name + '.tmp')
    $made = Write-SynPackage $source $tmpZip (Get-SynPackageFrom)

    # One sequential copy into the shared folder, then a rename: the other computer never sees half a zip.
    $part = $final + '.part'
    [System.IO.File]::Copy($tmpZip, $part, $true)
    $len = $made.sizeBytes
    if ((New-Object System.IO.FileInfo($part)).Length -ne $len) { throw 'the copy in the transfer folder has another size' }
    [System.IO.File]::Move($part, $final)
    try { [System.IO.File]::Delete($tmpZip) } catch { }
    $tmpZip = ''
    $chk = Read-SynPackage $name
    if (-not $chk.valid) { throw ('the package cannot be read back: ' + $chk.detail) }

    if ($made.changed) { $warn.Add('transfer.warn.changed') }
    if ($source.skipped -gt 0) { $warn.Add('transfer.warn.skipped') }
    Write-SynLog 'actions.log' ("transfer export {0} {1}: {2} files, {3} bytes, package {4}" -f $Project, $mainId, $made.files, $len, $name)
    $r.ok = $true
    $r.exported = $true
    $r.package = $name
    $r.path = $final
    $r.sizeBytes = $len
    $r.files = $made.files
    $r.hasDesktop = [bool]$source.rec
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
  if ($ver -eq $script:SynSeveralVersion) { return 'several' }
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
  $mainSid = [string](Get-SynProp $s 'mainCliSessionId' '')
  if ($mainSid -and $mainSid -notmatch $script:RxSynUuid) { return 'bad session id' }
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

# The manifest of a file with several conversations. Returns '' when it is good, else what is wrong.
function Test-SynSeveralManifest($m, $entries) {
  if ([string](Get-SynProp $m 'format' '') -ne $script:SynTransferFormat) { return 'not a Synedria package' }
  $list = @(Get-SynProp $m 'packages' @())
  if ($list.Count -lt 1) { return 'no conversations' }
  if ($list.Count -gt $script:SynLimits.conversations) { return 'too many conversations' }
  if ($entries.Count -ne $list.Count + 1) { return 'a file is in the package but not in its list' }
  $seen = @{}
  foreach ($f in $list) {
    $en = [string](Get-SynProp $f 'entry' '')
    if ($en -notmatch '^packages/[0-9]{4}\.zip$') { return 'unexpected file name' }
    if ($seen.ContainsKey($en)) { return 'file listed twice' }
    $seen[$en] = 1
    if ([string](Get-SynProp $f 'sha256' '') -notmatch '^[0-9a-f]{64}$') { return 'bad checksum field' }
    $ze = $entries[$en]
    if (-not $ze) { return 'a listed file is not in the package' }
    $size = [int64]-1
    try { $size = [int64](Get-SynProp $f 'size' -1) } catch { }
    if ($size -lt 0 -or $ze.Length -ne $size) { return 'a file has another size than the manifest says' }
  }
  return ''
}

# Opens a package of the transfer folder. See Open-SynPackageFile.
function Open-SynPackage([string]$name) {
  $path = ''
  if ($name -match $script:RxSynPackage -and -not $name.Contains('..')) { $path = [System.IO.Path]::Combine((Get-SynTransferDir), $name) }
  return (Open-SynPackageFile $path)
}

# Opens a package and checks it. The caller must call Close-SynPackage. Fields:
# valid, error (locale key), detail, path, manifest, entries (name -> zip entry), several, unpacked (bytes).
# -AllowSeveral: also a file with several conversations (then "several" is true and the manifest is
# the list of the packages inside).
function Open-SynPackageFile([string]$path, [switch]$AllowSeveral) {
  $p = @{ valid = $false; error = 'transfer.err.noPackage'; detail = ''; path = ''; zip = $null; fs = $null; manifest = $null; entries = @{}; several = $false; unpacked = [int64]0 }
  if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $p }
  $p.path = $path
  $p.error = 'transfer.err.badPackage'
  $lim = $script:SynLimits
  try {
    $p.fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'Read, Delete'))
    # Before the zip is opened: a list of names that does not fit in memory.
    $dirSize = Get-SynZipDirectorySize $p.fs
    if ($dirSize -lt 0) { $p.detail = 'not a zip file, or not complete'; return $p }
    if ($dirSize -gt $lim.directoryBytes) { $p.detail = 'too many files inside'; return $p }
    $p.zip = New-Object System.IO.Compression.ZipArchive($p.fs, [System.IO.Compression.ZipArchiveMode]::Read, $false, [System.Text.Encoding]::UTF8)
    if ($p.zip.Entries.Count -gt $lim.entries) { $p.detail = 'too many files inside'; return $p }
    $packed = [int64]0
    foreach ($e in $p.zip.Entries) {
      # Reject the whole package when ANY name could leave the target folder.
      if (-not (Test-SynSafeEntry $e.FullName)) { $p.detail = 'unsafe name inside the package'; return $p }
      if ($p.entries.ContainsKey($e.FullName)) { $p.detail = 'a name is twice inside the package'; return $p }
      $p.entries[$e.FullName] = $e
      if ($e.Length -lt 0 -or $e.CompressedLength -lt 0 -or $e.Length -gt $lim.unpackedBytes) { $p.detail = 'too large when unpacked'; return $p }
      $p.unpacked += $e.Length
      $packed += $e.CompressedLength
      if ($p.unpacked -gt $lim.unpackedBytes) { $p.detail = 'too large when unpacked'; return $p }
    }
    if ($p.unpacked -gt $lim.ratioFrom -and $p.unpacked -gt $lim.ratio * [Math]::Max([int64]1, $packed)) { $p.detail = 'too large when unpacked'; return $p }
    $me = $p.entries['manifest.json']
    if (-not $me) { $p.detail = 'no manifest.json'; return $p }
    if ($me.Length -gt $lim.manifestBytes) { $p.detail = 'manifest too large'; return $p }
    $txt = [System.Text.Encoding]::UTF8.GetString((Read-SynEntryBytes $me $lim.manifestBytes)).TrimStart([char]0xFEFF)
    $p.manifest = ConvertFrom-Json -InputObject $txt
    $bad = Test-SynManifest $p.manifest $p.entries
    if ($bad -eq 'several' -and $AllowSeveral) {
      $p.several = $true
      $bad = Test-SynSeveralManifest $p.manifest $p.entries
    }
    if ($bad -eq 'newer') { $p.error = 'transfer.err.newerFormat'; $p.detail = 'newer format'; return $p }
    if ($bad -eq 'several') { $p.error = 'transfer.err.severalInFile'; $p.detail = 'several conversations'; return $p }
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

# The same for a package anywhere on the disk.
function Read-SynPackageFile([string]$path) {
  $p = Open-SynPackageFile $path
  try { return @{ valid = $p.valid; error = $p.error; detail = $p.detail; manifest = $p.manifest; unpacked = $p.unpacked } }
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
        $items = @(Get-SynImportItems $m $f.FullName)
        $hist.Add([ordered]@{ manifest = $f.Name; at = [string]$m.at; title = [string]$m.title; fromComputer = [string]$m.fromComputer; files = $items.Count; interrupted = ([string](Get-SynProp $m 'state' '') -eq 'open'); conversations = [int](Get-SynProp $m 'conversations' 1); undoneAt = [string]$m.undoneAt })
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

# Compares the file on this computer with the incoming copy. Returns what each of them has after the lines that
# are the same in both:
#   ''       nothing: this one is exactly the start of the other one
#   'quiet'  only lines that Claude writes by itself when it opens or closes (quietlines.ps1)
#   'new'    anything else
# half: this copy is the start of the other one, and its last line is not complete.
function Compare-SynCopies($pkg, $w, [string]$path) {
  $r = @{ here = 'new'; there = 'new'; half = $false }
  $size = 65536
  $a = New-Object byte[] $size
  $b = New-Object byte[] $size
  $pos = [int64]0      # bytes that are the same
  $line = [int64]0     # where the first line starts that is not complete in both
  $fs = Open-SynSharedRead $path
  $zs = $null
  try {
    $zs = $pkg.entries[$w.entry].Open()
    while ($true) {
      $na = Read-SynFull $fs $a $size
      $nb = Read-SynFull $zs $b $size
      $n = [Math]::Min($na, $nb)
      $d = $n
      if ($na -ne $size -or $nb -ne $size -or -not [System.Linq.Enumerable]::SequenceEqual([byte[]]$a, [byte[]]$b)) {
        $d = 0
        while ($d -lt $n -and $a[$d] -eq $b[$d]) { $d++ }
      }
      if ($d -gt 0) {
        $nl = [Array]::LastIndexOf($a, [byte]10, $d - 1, $d)
        if ($nl -ge 0) { $line = $pos + $nl + 1 }
      }
      $pos += $d
      if ($d -lt $n -or $na -ne $nb -or $n -lt $size) { break }
    }
    if ($d -eq $n -and $na -le $nb) { $r.here = ''; $r.half = ($line -ne $pos) }
    if ($d -eq $n -and $nb -le $na) { $r.there = '' }
    if ($w.kind -ne 'transcript') { return $r }
    if ($r.here) {
      [void]$fs.Seek($line, [System.IO.SeekOrigin]::Begin)
      if (Test-SynQuietTail $fs) { $r.here = 'quiet' }
    }
    if ($r.there) {
      # A zip entry has no Seek: read it again up to that line.
      $zs.Close()
      $zs = $pkg.entries[$w.entry].Open()
      $left = $line
      while ($left -gt 0) {
        $n = Read-SynFull $zs $b ([int][Math]::Min([int64]$size, $left))
        if ($n -le 0) { return $r }
        $left -= $n
      }
      if (Test-SynQuietTail $zs) { $r.there = 'quiet' }
    }
    return $r
  } finally { $fs.Close(); if ($zs) { $zs.Close() } }
}

# The title in a custom-title.json that Claude Desktop keeps next to a conversation, and when it was given.
# The format is undocumented: '' for what is not there.
function Get-SynTitleFile([byte[]]$bytes) {
  $r = @{ title = ''; at = '' }
  try {
    $o = ConvertFrom-Json -InputObject ([System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF))
    $r.title = [string](Get-SynProp $o 'customTitle' '')
    # PowerShell 7 makes a date of this text, Windows PowerShell 5.1 does not.
    $at = Get-SynProp $o 'at' ''
    if ($at -is [datetime]) { $at = $at.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", $script:Inv) }
    if ([string]$at -cmatch '\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z\z') { $r.at = [string]$at }
  } catch { }
  return $r
}

# Which title stays, for a custom-title.json that is different here: 'here', 'there', or 'same' (the titles are the
# same, only the details of this computer differ, for example its Remote Control link). The title that was given
# last stays. '' when the files do not say it: then the title goes with the messages.
function Get-SynTitleSide([byte[]]$hereBytes, [byte[]]$thereBytes) {
  $h = Get-SynTitleFile $hereBytes
  $t = Get-SynTitleFile $thereBytes
  if ($h.title -and $h.title -ceq $t.title) { return 'same' }
  if (-not $h.at -or -not $t.at -or $h.at -ceq $t.at) { return '' }
  if ([string]::CompareOrdinal($h.at, $t.at) -gt 0) { return 'here' }
  return 'there'
}

# Decides the files of $work that wait for it ('title', 'quiet'). The title that was given last stays. When the files
# do not say which one that is, the title goes with the messages. A transcript without new messages comes only
# together with a newer title (its last lines name it). Returns the title of the conversation $mainId when the one of
# this computer stays and the package has another one (keep), else ''.
function Resolve-SynTitles($work, [string]$projPath, [string]$mainId) {
  $r = @{ keep = '' }
  $mainEntry = 'projects/' + $mainId + '/custom-title.json'
  $inPackage = $false
  foreach ($w in $work) {
    if ($w.entry -cnotmatch $script:RxSynTitleEntry) { continue }
    if ($w.entry -ceq $mainEntry) { $inPackage = $true }
    $of = $w.entry.Substring(0, $w.entry.LastIndexOf('/')) + '.jsonl'
    $talk = @($work | Where-Object { $_.entry -ceq $of })[0]
    $take = $false
    if ($w.action -eq 'title') {
      $take = ($w.titleSide -eq 'there')
      if (-not $w.titleSide -and $talk) { $take = (@('replace', 'conflict', 'add') -contains $talk.action) }
      $w.action = $(if ($take) { 'replace' } else { 'same' })
      if (-not $take -and $w.titleSide -ne 'same' -and $w.entry -ceq $mainEntry) { $r.keep = (Get-SynTitleFile (Read-SynSharedBytes $w.target)).title }
    } elseif ($w.action -eq 'add' -and $talk -and $talk.action -ne 'add') {
      # The conversation is here and got its first title there.
      $w.listOnly = $true
      $take = $true
    }
    if ($take -and $talk -and $talk.quiet) { $talk.action = 'replace' }
  }
  # The conversation is here and got its first title here.
  $file = Join-Path (Join-Path $projPath $mainId) 'custom-title.json'
  if (-not $inPackage -and @($work | Where-Object { $_.entry -ceq ('projects/' + $mainId + '.jsonl') -and $_.action -ne 'add' }).Count -gt 0 -and
      (Test-Path -LiteralPath $file -PathType Leaf) -and (New-Object System.IO.FileInfo($file)).Length -le 65536) { $r.keep = (Get-SynTitleFile (Read-SynSharedBytes $file)).title }
  foreach ($w in $work) { if ($w.action -eq 'quiet') { $w.action = 'same' } }
  return $r
}

# A folder that the person wrote or pasted ("Copy as path" of Windows adds quotes): its full path, with the
# capital letters that it has on the disk (the history folder name of Claude Code depends on them).
# '' when it is not a full path of a folder that exists on this computer.
function Resolve-SynFolder([string]$path) {
  $t = ([string]$path).Trim().Trim('"').Trim()
  if ($t.Length -gt 400 -or $t -notmatch '^[A-Za-z]:[\\/][^\\/]' -or $t -match '[\x00-\x1f<>"|?*]' -or $t.Substring(2).Contains(':')) { return '' }
  try {
    $di = New-Object System.IO.DirectoryInfo([System.IO.Path]::GetFullPath($t).TrimEnd('\'))
    if (-not $di.Exists -or -not $di.Parent) { return '' }
    $out = ''
    while ($di.Parent) {
      $real = @($di.Parent.GetFileSystemInfos($di.Name))
      $leaf = $di.Name
      if ($real.Count -eq 1) { $leaf = $real[0].Name }
      if ($out) { $out = $leaf + '\' + $out } else { $out = $leaf }
      $di = $di.Parent
    }
    return ($di.FullName.ToUpperInvariant().TrimEnd('\') + '\' + $out)
  } catch { return '' }
}

# What a transcript says about how Claude worked in it. The transcript is never changed: these lines are part of
# the conversation. The page warns before the import.
#   bypass     Claude ran without asking (a line with permissionMode bypassPermissions or dontAsk)
#   worktree   the conversation was in a git worktree of the other computer
# Claude Code never writes a letter as \u00.. . Such a text can hide a word from this search: it counts as bypass.
$script:RxSynBypass = New-Object System.Text.RegularExpressions.Regex('"permissionMode"\s*:\s*"(?:bypassPermissions|dontAsk)"|(?<!\\)(?:\\\\)*\\u00[4-7][0-9a-fA-F]')
$script:RxSynWorktree = New-Object System.Text.RegularExpressions.Regex('"type"\s*:\s*"worktree-state"')
$script:RxSynTitleEntry = '\Aprojects/[0-9a-fA-F-]{36}/custom-title\.json\z'
$script:RxSynTipEntry = '\Aprojects/[0-9a-fA-F-]{36}/ccr-tip\.json\z'
$script:SynTranscriptNotes = @{}    # package|size|entry -> the answer: the plan is made again after every choice

function Get-SynTranscriptNotes($pkg, [string]$name, [int64]$size) {
  $key = '{0}|{1}|{2}' -f $pkg.path, $pkg.fs.Length, $name
  if ($script:SynTranscriptNotes.ContainsKey($key)) { return $script:SynTranscriptNotes[$key] }
  $r = Search-SynTranscript $pkg $name $size @{ bypass = $script:RxSynBypass; worktree = $script:RxSynWorktree }
  if ($script:SynTranscriptNotes.Count -gt 1000) { $script:SynTranscriptNotes.Clear() }
  $script:SynTranscriptNotes[$key] = $r
  return $r
}

# Looks for each regular expression of $find (name -> regex) in a transcript of a package. Returns name -> found.
function Search-SynTranscript($pkg, [string]$name, [int64]$size, $find) {
  $r = @{}
  foreach ($k in @($find.Keys)) { $r[$k] = $false }
  $zs = $pkg.entries[$name].Open()
  try {
    # In blocks: one line can be as large as the file. Each block starts with the end of the one before.
    $sr = New-Object System.IO.StreamReader($zs, [System.Text.Encoding]::UTF8, $false, 65536)
    $buf = New-Object char[] 1048576
    $tail = ''
    $total = [int64]0
    while ($total -le $size) {
      $n = $sr.Read($buf, 0, $buf.Length)
      if ($n -le 0) { break }
      $total += $n
      $text = $tail + (New-Object string ($buf, 0, $n))
      foreach ($k in @($find.Keys)) { if (-not $r[$k] -and $find[$k].IsMatch($text)) { $r[$k] = $true } }
      if (@($r.Values | Where-Object { -not $_ }).Count -eq 0) { break }
      $tail = $text.Substring([Math]::Max(0, $text.Length - 1000))
    }
  } finally { $zs.Close() }
  return $r
}

# The plan of an import. Nothing is written. Returns @{ plan (for the page); work (for apply) }.
# -AnyFolder: when the project folder is missing here, $TargetCwd can be any folder of this computer,
# not only the folders with the same name (a file that was opened: the person chooses where).
function Get-SynTransferPlan($pkg, [string]$TargetCwd, [switch]$AnyFolder) {
  $m = $pkg.manifest
  $s = $m.session
  $cwd = [string]$s.cwd
  $plan = [ordered]@{
    ok = $false; applied = $false; package = (Split-Path -Leaf $pkg.path)
    title = [string]$s.title; fromComputer = [string]$m.source.computer; createdAt = [string]$m.createdAt
    cwd = $cwd; targetCwd = ''; pathMode = ''; candidates = @(); experimental = $false
    projectPath = ''; desktop = $null; archived = [bool](Get-SynProp $s 'archived' $false)
    items = @(); add = 0; same = 0; replace = 0; conflict = 0; both = 0; sidecar = 0; bypass = $false; worktreeState = $false
    claudeRunning = (Test-SynMoveBlocked); needsConfirm = $false; message = $null
  }
  $out = @{ plan = $plan; work = @() }

  $tg = Get-SynTransferTargets $m
  $plan.candidates = @($tg.candidates)
  if ($tg.same) { $plan.pathMode = 'same'; $plan.targetCwd = $cwd }
  elseif ($tg.candidates.Count -eq 0 -and -not $AnyFolder) {
    $plan.pathMode = 'missing'
    $plan.message = @{ key = 'transfer.err.noCwd'; vars = @{ cwd = $cwd } }
    return $out
  } elseif (-not $TargetCwd) {
    $plan.pathMode = 'choose'
    $plan.ok = $true
    return $out
  } else {
    $hit = @($tg.candidates | Where-Object { $_ -ieq $TargetCwd.TrimEnd('\', '/') })
    if ($hit.Count -eq 0 -and $AnyFolder) { $hit = @(@(Resolve-SynFolder $TargetCwd) | Where-Object { $_ }) }
    if ($hit.Count -eq 0) { $plan.pathMode = 'choose'; $plan.message = @{ key = $(if ($AnyFolder) { 'file.err.badFolder' } else { 'transfer.err.badTarget' }) }; return $out }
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
  # The record of Claude Desktop last: it gets the title that stays.
  $titles = $null
  foreach ($f in @(@($m.files) | Where-Object { [string]$_.kind -ne 'desktop' }) + @(@($m.files) | Where-Object { [string]$_.kind -eq 'desktop' })) {
    $en = [string]$f.entry
    $kind = [string]$f.kind
    if ($kind -eq 'desktop' -and $dt.mode -ne 'record') { continue }
    $w = @{ entry = $en; kind = $kind; rawSha = [string]$f.sha256; expectedSha = [string]$f.sha256; size = [int64]$f.size; stamp = [string]$f.stamp; bytes = $null; target = ''; name = ''; action = ''; here = ''; recordSame = $false; newer = $false; quiet = $false; listOnly = $false; titleSide = ''; titleMoves = $false }
    if ($kind -eq 'desktop') {
      if (-not $titles) { $titles = Resolve-SynTitles $work $projPath ([string]$s.mainCliSessionId) }
      $w.name = $en.Substring('desktop/'.Length)
      $w.target = Join-Path $dt.dir $w.name
      # The record is small: read it now, check it, and make the one that is written here.
      $raw = Read-SynEntryBytes $pkg.entries[$en] $script:SynLimits.recordBytes
      if ((Get-SynSha256Bytes $raw) -ne $w.rawSha) { $plan.message = @{ key = 'transfer.err.hash' }; return $out }
      $info = Get-SynRecordInfo ([System.Text.Encoding]::UTF8.GetString($raw))
      $why = Test-SynRecordMatches $info $s $pkg
      if ($why) { $plan.message = @{ key = 'transfer.err.recordMismatch'; vars = @{ error = $why } }; return $out }
      $rec = New-SynDesktopRecord $info ([string]$s.desktopSessionId) ([string]$s.mainCliSessionId) @(@($s.cliSessionIds) | ForEach-Object { [string]$_ }) $plan.targetCwd
      if ($titles.keep) {
        # The title was given here after the one of the package: it stays.
        $rec.title = Get-SynShort ($titles.keep -replace '\p{Cc}', ' ') 300
        $rec.titleSource = 'user'
        $plan.title = Get-SynShort $rec.title 160
      }
      $text = ConvertTo-SynJson $rec -Compress
      if (Test-Path -LiteralPath $w.target -PathType Leaf) {
        # A record of this conversation is here: it stays, and only takes what belongs to the conversation.
        $hereBytes = Read-SynSharedBytes $w.target
        $w.here = Get-SynSha256Bytes $hereBytes
        $hereText = [System.Text.Encoding]::UTF8.GetString($hereBytes)
        $hereTitle = [string](Get-SynRecordInfo $hereText).title
        if ($titles.keep -and $hereTitle) {
          # What the list says here stays, also when it is not the same as the title file.
          $rec.Remove('title'); $rec.Remove('titleSource')
          $plan.title = Get-SynShort ($hereTitle -replace '\p{Cc}', ' ') 160
        }
        try { $text = Merge-SynDesktopRecord $hereText $rec }
        catch { $plan.message = @{ key = 'transfer.err.badPackage'; vars = @{ error = 'the Claude Desktop record of this computer cannot be read: ' + $w.name } }; return $out }
        $w.recordSame = ($text -ceq $hereText)
        $w.titleMoves = ((Get-SynRecordInfo $text).title -cne (Get-SynRecordInfo $hereText).title)
        $w.newer = ($rec.Contains('lastActivityAt') -and $rec.lastActivityAt -gt (Get-SynRecordInfo $hereText).lastActivityAt)
      }
      # What the list of Claude Desktop will say here (a record that is here keeps its own "archived").
      $plan.archived = [bool](Get-SynRecordInfo $text).archived
      $w.bytes = $script:Utf8NoBom.GetBytes($text)
      $w.expectedSha = Get-SynSha256Bytes $w.bytes
      $w.size = [int64]$w.bytes.Length
    } else {
      $rel = $en.Substring('projects/'.Length)
      $w.name = $rel
      if ($kind -eq 'transcript') {
        $notes = Get-SynTranscriptNotes $pkg $en $w.size
        if ($notes.bypass) { $plan.bypass = $true }
        if ($notes.worktree) { $plan.worktreeState = $true }
      }
      $w.target = Join-Path $projPath ($rel.Replace('/', '\'))
    }
    if (Test-SynPathTooLong $w.target) { $plan.message = @{ key = 'transfer.err.longPath'; vars = @{ path = $w.target } }; return $out }
    # The names were checked before. This is the second lock: never a file outside the Claude folders.
    $within = $projPath
    if ($kind -eq 'desktop') { $within = $dt.dir }
    if (-not (Test-SynUnderRoot $w.target $within) -or -not ($kind -eq 'desktop' -or (Test-SynUnderRoot $projPath (Get-ClaudeProjectsRoot)))) {
      $plan.message = @{ key = 'transfer.err.badPackage'; vars = @{ error = 'a path is outside the Claude folders: ' + $w.name } }; return $out
    }
    if (-not (Test-Path -LiteralPath $w.target)) { $w.action = 'add' }
    elseif (Test-Path -LiteralPath $w.target -PathType Container) { $plan.message = @{ key = 'transfer.err.badPackage'; vars = @{ error = 'a folder is in the way: ' + $w.target } }; return $out }
    else {
      # The SHA-256 of the file as it is now: right before the replace it must still be the same.
      if ($kind -ne 'desktop') { $w.here = Get-SynSha256File $w.target }
      if ($w.recordSame -or ($kind -ne 'desktop' -and $w.here -eq $w.expectedSha)) { $w.action = 'same' }
      elseif ($kind -eq 'desktop') {
        # Decided below, after the files of the conversation.
        $w.action = 'pending'
      } elseif ($kind -eq 'sidecar' -and $en -cmatch $script:RxSynTitleEntry -and $w.size -le 65536 -and (New-Object System.IO.FileInfo($w.target)).Length -le 65536) {
        # Only the title. It is never a reason to say that the conversation continued here. Decided below.
        $w.titleSide = Get-SynTitleSide (Read-SynSharedBytes $w.target) (Read-SynEntryBytes $pkg.entries[$en] 65536)
        $w.listOnly = $true
        $w.action = 'title'
      } elseif ($kind -eq 'sidecar' -and $en -cmatch $script:RxSynTipEntry) {
        # Where Claude stopped reading a conversation of the server: an id and a time of this computer. It stays.
        $w.listOnly = $true
        $w.action = 'same'
      } else {
        # Replace without a question only when this computer has nothing of its own: its copy is the start of the
        # incoming one, apart from the lines that Claude writes by itself when it closes. A conversation that went
        # on on BOTH computers is a conflict, also when the incoming copy has the later time: Synedria asks first.
        $c = Compare-SynCopies $pkg $w $w.target
        if ($c.here -ne 'new' -and ($c.there -eq 'new' -or $c.half)) { $w.action = 'replace' }
        elseif ($c.here -ne 'new') { $w.quiet = $true; $w.listOnly = $true; $w.action = 'quiet' }   # no new message on either side
        else {
          $w.action = 'conflict'
          # Not "both" when the incoming copy has no message that is not here (an older package).
          if ($c.there -eq 'new') { $w.both = $true }
        }
      }
    }
    $work.Add($w)
  }
  if (-not $titles) { $titles = Resolve-SynTitles $work $projPath ([string]$s.mainCliSessionId) }
  # The Desktop record follows the conversation: a conflict there is a conflict here; a conversation that
  # only grew replaces its record too. Only when every file of the conversation is the same does the
  # time of the record decide (a record that is newer here is never replaced without a question).
  # When only the lines differ that Claude writes by itself, or the title of this computer stays, there is nothing to
  # ask: the record changes only for a newer title.
  $anyConflict = @($work | Where-Object { $_.kind -ne 'desktop' -and $_.action -eq 'conflict' }).Count -gt 0
  $anyNew = @($work | Where-Object { $_.kind -ne 'desktop' -and ($_.action -eq 'replace' -or $_.action -eq 'add') }).Count -gt 0
  $calm = ($titles.keep -or @($work | Where-Object { $_.quiet }).Count -gt 0)
  foreach ($w in $work) {
    if ($w.action -ne 'pending') { continue }
    if ($anyConflict) { $w.action = 'conflict' }
    elseif ($anyNew -or ($w.newer -and ($w.titleMoves -or -not $calm))) { $w.action = 'replace' }
    elseif ($calm) { $w.action = 'same' }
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
  if (-not (Test-SynUnderRoot $dir $tmp) -or (Split-Path -Leaf $dir) -notmatch $script:RxSynTempDir) { return }
  foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)) {
    try { [System.IO.File]::Delete($f.FullName) } catch { }
  }
  try { [System.IO.Directory]::Delete($dir, $false) } catch { }
}

# ---------- the steps of an import (one package, or all the packages of a file) ----------

# One import: one time stamp, one backup folder, one record, one undo.
function New-SynImportRun {
  $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
  $stage = Join-Path (Get-SynSubDir 'tmp') ('import-' + $stamp)
  Initialize-SynDir $stage | Out-Null
  return @{
    stamp = $stamp; stage = $stage; backupDir = (Join-Path (Get-SynSubDir 'backups') ($stamp + '-transfer')); staged = 0; placed = 0; started = $false
    done = (New-Object System.Collections.Generic.List[object]); errors = (New-Object System.Collections.Generic.List[string])
  }
}

# Step 1: unpack the files of $todo into our own temporary folder and check every SHA-256.
# Until this is done for everything, nothing in the Claude folders is touched. Throws when one is wrong.
function Expand-SynImportWork($pkg, $todo, $run) {
  foreach ($w in $todo) {
    $run.staged++
    $w.staged = Join-Path $run.stage ('{0:d6}' -f $run.staged)
    if ($w.kind -eq 'desktop') {
      [System.IO.File]::WriteAllBytes($w.staged, $w.bytes)
      $got = Get-SynSha256File $w.staged
    } else { $got = Expand-SynEntry $pkg.entries[$w.entry] $w.staged $w.size }
    if ($got -ne $w.expectedSha) { throw 'checksum' }
  }
}

# True when the Claude folders are still as the plan saw them: a new file is still not here, a file that is
# replaced has the same SHA-256.
function Test-SynWorkUnchanged($todo) {
  foreach ($w in $todo) {
    if ($w.action -eq 'add') { if (Test-Path -LiteralPath $w.target) { return $false } }
    elseif (-not (Test-Path -LiteralPath $w.target -PathType Leaf) -or (Get-SynSha256File $w.target) -ne $w.here) { return $false }
  }
  return $true
}

# The record that "Undo" reads is <time>-transfer-import.json. While the import runs, its files are in
# <time>-transfer-import.journal: one line per file, written BEFORE the files of a conversation are put in
# place. Only new lines are added, so 200 conversations do not write the whole list 200 times. After a power
# cut "Undo" reads the journal and looks which files were really placed (Test-SynItemPlaced).
function Get-SynImportRecordPath($run, [string]$ending) { return (Join-Path (Get-SynSubDir 'backups') ($run.stamp + '-transfer-import.' + $ending)) }

function Start-SynImportRecord($run, $fields) {
  Write-SynImportRecord $run $fields 'open' @()
  $run.started = $true
}

function Write-SynImportRecord($run, $fields, [string]$state, $items) {
  $record = [ordered]@{ at = (Get-SynNowIso); computer = [string]$env:COMPUTERNAME; state = $state }
  foreach ($k in @($fields.Keys)) { $record[$k] = $fields[$k] }
  $record.backupDir = $run.backupDir
  $record.items = @($items)
  $record.errors = $run.errors.ToArray()
  $record.undoneAt = ''
  Write-SynJsonSafe (Get-SynImportRecordPath $run 'json') $record
}

# The end of an import: the complete record, then the journal goes away. Returns the name of the record.
function Complete-SynImportRecord($run, $fields) {
  Write-SynImportRecord $run $fields 'done' $run.done.ToArray()
  try { [System.IO.File]::Delete((Get-SynImportRecordPath $run 'journal')) } catch { }
  return ($run.stamp + '-transfer-import.json')
}

function New-SynImportItem($w, [string]$action, [string]$backup, [bool]$placed) {
  return [ordered]@{ kind = $w.kind; target = $w.target; action = $action; backup = $backup; backupSha256 = $w.here; sha256 = $w.expectedSha; size = [int64]$w.size; placed = $placed }
}

# Order: files of the sibling folder, then transcripts, the Desktop record last. Every file gets its place in
# the backups now, and a line in the journal.
function Add-SynImportPlan($run, $todo) {
  $order = @{ sidecar = 0; transcript = 1; desktop = 2 }
  $sorted = @($todo | Sort-Object -Property { $order[$_.kind] })
  $sb = New-Object System.Text.StringBuilder
  foreach ($w in $sorted) {
    $run.placed++
    $w.backupPath = ''
    if ($w.action -ne 'add') { $w.backupPath = Join-Path $run.backupDir (Get-SynBackupLeaf $run.placed $w.target) }
    [void]$sb.Append((ConvertTo-SynJson (New-SynImportItem $w $(if ($w.backupPath) { 'replace' } else { 'add' }) $w.backupPath $false) -Compress)).Append("`n")
  }
  $b = $script:Utf8NoBom.GetBytes($sb.ToString())
  $fs = New-Object System.IO.FileStream((Get-SynImportRecordPath $run 'journal'), [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
  try { $fs.Write($b, 0, $b.Length); $fs.Flush($true) } finally { $fs.Close() }
  return , $sorted
}

# Step 2: put the files of one conversation in place. A file that is here is first copied to backups, and the
# copy must be the file that the plan saw. The new file is written next to its place and is on the disk
# before it takes the place in one step: the file of this computer is never cut or half written. Stops at the
# first error.
function Install-SynImportWork($sorted, $run) {
  foreach ($w in $sorted) {
    $backup = ''
    $placed = $false
    try {
      Initialize-SynDir (Split-Path -Parent $w.target) | Out-Null
      if ($w.backupPath) {
        Initialize-SynDir $run.backupDir | Out-Null
        Copy-SynFileFlushed $w.target $w.backupPath -New
        if ((Get-SynSha256File $w.backupPath) -ne $w.here) { throw 'the backup copy is not complete, or the file changed now' }
        # Only now: until here the file of this computer is untouched and must not be in the record.
        $backup = $w.backupPath
      }
      $helper = Get-SynHelperPath $w.target
      Copy-SynFileFlushed $w.staged $helper
      if ((Get-SynSha256File $helper) -ne $w.expectedSha) { throw 'checksum of the new file' }
      if ($backup) { Set-SynFileInPlace $helper $w.target }
      else {
        # Move does not replace: when a file appeared here in the meantime, it stops.
        [System.IO.File]::Move($helper, $w.target)
      }
      $placed = $true
      if ((Get-SynSha256File $w.target) -ne $w.expectedSha) { throw 'checksum after the copy' }
      $run.done.Add((New-SynImportItem $w $(if ($backup) { 'replace' } else { 'add' }) $backup $true))
      try { [System.IO.File]::Delete($w.staged) } catch { }
    } catch {
      $run.errors.Add($w.name + ': ' + $_.Exception.Message)
      if ($backup -and -not (Test-Path -LiteralPath $w.target)) {
        # Windows can fail in the middle of a replace, with the old file already gone (error 1176). It comes back at
        # once from its backup, which was checked above.
        try {
          $helper = Get-SynHelperPath $w.target
          Copy-SynFileFlushed $backup $helper
          if ((Get-SynSha256File $helper) -ne $w.here) { throw 'checksum' }
          [System.IO.File]::Move($helper, $w.target)
          if ((Get-SynSha256File $w.target) -ne $w.here) { throw 'checksum' }
        } catch { $run.errors.Add($w.name + ': the file from before did not come back, "Undo" tries again. Its copy: ' + $backup) }
      }
      # Not while the place is empty: the helper file can then be a whole copy.
      if (-not $backup -or (Test-Path -LiteralPath $w.target)) { Remove-SynHelper $w.target }
      # In the record from the moment that it took the place: "Undo" takes it away, also when it is damaged.
      if ($placed -or $backup) { $run.done.Add((New-SynImportItem $w 'error' $backup $placed)) }
      break
    }
  }
}

# One conversation, all its files checked before (Expand-SynImportWork). Returns
# 'ok', 'claude' (Claude was opened, nothing done), 'changed' (the files here are not the ones of the plan,
# nothing done) or 'error' (see $run.errors).
function Invoke-SynImportStep($run, $fields, $todo) {
  if (Test-SynMoveBlocked) { return 'claude' }
  if (-not (Test-SynWorkUnchanged $todo)) { return 'changed' }
  $before = $run.errors.Count
  try {
    if (-not $run.started) { Start-SynImportRecord $run $fields }
    $sorted = Add-SynImportPlan $run $todo
    Install-SynImportWork $sorted $run
  } catch { $run.errors.Add($_.Exception.Message) }
  if ($run.errors.Count -gt $before) { return 'error' }
  return 'ok'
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

    $run = New-SynImportRun
    try { Expand-SynImportWork $pkg $todo $run }
    catch {
      Remove-SynStaging $run.stage
      $plan.ok = $false
      if ($_.Exception.Message -eq 'checksum') { $plan.message = @{ key = 'transfer.err.hash' } }
      else { $plan.message = @{ key = 'transfer.err.badPackage'; vars = @{ error = $_.Exception.Message } } }
      Write-SynLog 'actions.log' ("transfer import FAILED before any change {0}: {1}" -f $Package, $_.Exception.Message)
      return $plan
    }
    $fields = [ordered]@{
      package = $plan.package; fromComputer = $plan.fromComputer; title = $plan.title
      cwd = $plan.cwd; targetCwd = $plan.targetCwd; pathMode = $plan.pathMode
      desktopSessionId = [string]$pkg.manifest.session.desktopSessionId
      cliSessionIds = @($pkg.manifest.session.cliSessionIds)
      desktopDir = [string]$plan.desktop.dir
    }
    $step = Invoke-SynImportStep $run $fields $todo
    Remove-SynStaging $run.stage
    if ($step -eq 'claude' -or $step -eq 'changed') {
      $plan.ok = $false
      $plan.message = @{ key = $(if ($step -eq 'claude') { 'transfer.err.claudeRunning' } else { 'transfer.err.changedNow' }) }
      return $plan
    }
    $done = $run.done
    $errors = $run.errors
    $mname = Complete-SynImportRecord $run $fields
    Write-SynLog 'actions.log' ("transfer import {0}: {1} files, errors {2}, record {3}" -f $Package, $done.Count, $errors.Count, $mname)

    $plan.applied = $true
    $plan.manifest = $mname
    $plan.copied = $done.Count
    $plan.errors = $errors.ToArray()
    if ($errors.Count -gt 0) {
      $plan.ok = $false
      $plan.message = @{ key = 'transfer.importedErrors'; vars = @{ n = @($done | Where-Object { $_.action -ne 'error' }).Count } }
    } elseif ($plan.desktop.mode -eq 'record') {
      $plan.message = @{ key = $(if ($plan.desktop.tombstone) { 'transfer.importedDeleted' } elseif ($plan.archived) { 'transfer.importedArchived' } else { 'transfer.imported' }); vars = @{ title = $plan.title } }
    } else {
      $plan.message = @{ key = 'transfer.importedTerminal' }
    }
    return $plan
  } finally { Close-SynPackage $pkg }
}

# The files of an import: from its record, or from its journal when the import never came to its end.
function Get-SynImportItems($m, [string]$path) {
  if ([string](Get-SynProp $m 'state' '') -ne 'open') { return @(@($m.items) | Where-Object { $_ }) }
  $journal = $path -replace '\.json$', '.journal'
  if (-not (Test-Path -LiteralPath $journal -PathType Leaf)) { return @() }
  $out = New-Object System.Collections.Generic.List[object]
  foreach ($ln in [System.IO.File]::ReadAllLines($journal, [System.Text.Encoding]::UTF8)) {
    # A line that was not finished: nothing of its conversation was placed.
    try { if ($ln) { $out.Add((ConvertFrom-Json -InputObject $ln)) } } catch { }
  }
  return $out.ToArray()
}

# What Undo does with a file of an import:
#   'placed'    the import put it here (it can have new messages after it): take it away, the backup comes back
#   'not'       the import never put it here, or it is undone already: nothing to do
#   'unknown'   the file here is neither the one from before nor the one of the import: leave it, and say so
# A record from before 0.9.3 does not say more than "placed".
function Get-SynItemState($it) {
  if ($null -eq $it.PSObject.Properties['placed']) { return 'placed' }
  $target = [string]$it.target
  $here = Test-Path -LiteralPath $target -PathType Leaf
  $old = [string]$it.backupSha256
  $nowSha = ''
  if ($here) { $nowSha = Get-SynSha256File $target }
  if ([string]$it.backup -and $here -and $nowSha -eq $old) { return 'not' }
  if ($it.placed) { if ($here -or [string]$it.backup) { return 'placed' }; return 'not' }
  # From the journal of an import that stopped, or a file that did not get its place.
  if (-not $here) {
    # There was a file here before, its backup was made, and now the place is empty: the backup must come back. When
    # the backup is damaged, Undo says so. Without a backup the import did not come to this file.
    if ([string]$it.backup -and (Test-Path -LiteralPath ([string]$it.backup) -PathType Leaf)) { return 'placed' }
    return 'not'
  }
  $size = [int64]$it.size
  if ((New-Object System.IO.FileInfo($target)).Length -ge $size -and (Get-SynFilePrefixSha $target $size) -eq [string]$it.sha256) { return 'placed' }
  $whole = $false
  if ([string]$it.backup -and (Test-Path -LiteralPath ([string]$it.backup) -PathType Leaf)) { $whole = ((Get-SynSha256File ([string]$it.backup)) -eq $old) }
  if ([string]$it.kind -eq 'desktop') {
    # Claude Desktop writes its record new each time, so its content says nothing. The plan saw no record there, or the
    # backup was complete: the record is replaced right after that.
    if (-not [string]$it.backup -or $whole) { return 'placed' }
    return 'not'
  }
  if ([string]$it.backup) {
    # No complete backup: the file was not touched. A complete one, and the file is the old one with new messages: the same.
    if (-not $whole) { return 'not' }
    $len = (New-Object System.IO.FileInfo([string]$it.backup)).Length
    if ((New-Object System.IO.FileInfo($target)).Length -ge $len -and (Get-SynFilePrefixSha $target $len) -eq $old) { return 'not' }
  }
  return 'unknown'
}

# An import or an Undo that stopped can leave the place of a file empty and a whole copy in the helper file next to
# it. Before Undo uses the helper file for something else, such a copy takes its place. Returns true when it was the
# file from before: then this file is done.
function Restore-SynFromHelper($it) {
  $target = [string]$it.target
  $backup = [string]$it.backup
  $old = [string](Get-SynProp $it 'backupSha256' '')
  if (-not $backup -or -not $old -or (Test-Path -LiteralPath $target)) { return $false }
  $helper = Get-SynHelperPath $target
  if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) { return $false }
  $sha = Get-SynSha256File $helper
  if ($sha -eq $old) { [System.IO.File]::Move($helper, $target); return $true }
  # The new file, and no whole backup: better this one than none. Undo then says that the backup is damaged.
  $whole = (Test-Path -LiteralPath $backup -PathType Leaf) -and (Get-SynSha256File $backup) -eq $old
  if (-not $whole -and $sha -eq [string]$it.sha256) { [System.IO.File]::Move($helper, $target) }
  return $false
}

# Before the Undo: how many conversations went on here after the import. Read only.
function Get-SynUndoInfo([string]$manifest) {
  if ($manifest -notmatch $script:RxSynImportManifest) { return [ordered]@{ ok = $false; message = @{ key = 'transfer.err.noManifest' } } }
  $path = Join-Path (Join-Path (Get-SynHome) 'backups') $manifest
  if (-not (Test-Path -LiteralPath $path)) { return [ordered]@{ ok = $false; message = @{ key = 'transfer.err.noManifest' } } }
  $m = Read-SynJson $path
  $changed = 0
  foreach ($it in @(Get-SynImportItems $m $path)) {
    if ([string]$it.kind -ne 'transcript' -or (Get-SynProp $it 'undone' $false)) { continue }
    if (-not (Test-Path -LiteralPath ([string]$it.target) -PathType Leaf) -or (Get-SynItemState $it) -ne 'placed') { continue }
    if ((Get-SynSha256File ([string]$it.target)) -eq [string]$it.sha256) { continue }
    # Claude adds lines of its own when it opens or closes a conversation: nobody wrote in it.
    $size = [int64](Get-SynProp $it 'size' -1)
    if ($size -gt 0 -and (Get-SynFilePrefixSha ([string]$it.target) $size) -eq [string]$it.sha256 -and (Test-SynQuietFrom ([string]$it.target) $size)) { continue }
    $changed++
  }
  return [ordered]@{ ok = $true; changed = $changed }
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
  $items = @(Get-SynImportItems $m $path)
  foreach ($it in $items) {
    if (-not $it -or (Get-SynProp $it 'undone' $false) -or -not @($roots | Where-Object { Test-SynUnderRoot ([string]$it.target) $_ }).Count) { continue }
    try { if (Restore-SynFromHelper $it) { Set-SynProp $it 'undone' $true; $back++ } } catch { $errors.Add((Split-Path -Leaf ([string]$it.target)) + ': ' + $_.Exception.Message) }
  }
  for ($i = $items.Count - 1; $i -ge 0; $i--) {
    $it = $items[$i]
    if (-not $it -or (Get-SynProp $it 'undone' $false)) { continue }
    $target = [string]$it.target
    $backup = [string]$it.backup
    $leaf = Split-Path -Leaf $target
    try {
      if (-not @($roots | Where-Object { Test-SynUnderRoot $target $_ }).Count) { throw 'the path is outside the Claude folders' }
      if ($backup -and -not (Test-SynUnderRoot $backup $backups)) { throw 'the backup path is outside the backups folder' }
      # Left by an import or an Undo that stopped. What was needed of it is in its place already (see above).
      if (Test-Path -LiteralPath $target -PathType Leaf) { Remove-SynHelper $target }
      $state = Get-SynItemState $it
      if ($state -eq 'unknown') { throw 'this file is neither the one from before nor the one of the import. It stays as it is' }
      if ($state -eq 'not') { if (-not $backup) { Remove-SynHelper $target }; Set-SynProp $it 'undone' $true; continue }
      # First a complete copy of the backup next to the file. Only then the file of now moves away: when the
      # backup is missing or damaged, nothing changes.
      $fresh = ''
      if ($backup) {
        if (-not (Test-Path -LiteralPath $backup -PathType Leaf)) { throw 'the backup copy was not found' }
        $want = [string](Get-SynProp $it 'backupSha256' '')
        if (-not $want) { $want = Get-SynSha256File $backup }
        Initialize-SynDir (Split-Path -Parent $target) | Out-Null
        $fresh = Get-SynHelperPath $target
        Copy-SynFileFlushed $backup $fresh
        if ((Get-SynSha256File $fresh) -ne $want) { [System.IO.File]::Delete($fresh); throw 'the backup copy is damaged' }
      }
      $away = ''
      if (Test-Path -LiteralPath $target -PathType Leaf) {
        Initialize-SynDir $undoDir | Out-Null
        $away = Join-Path $undoDir (Get-SynBackupLeaf ($i + 1) $target)
        [System.IO.File]::Move($target, $away)
      }
      if ($fresh) {
        try { [System.IO.File]::Move($fresh, $target) }
        catch {
          # The file from before did not get its place: the file of now goes back, nothing is lost.
          if ($away -and -not (Test-Path -LiteralPath $target)) { try { [System.IO.File]::Move($away, $target) } catch { } }
          throw
        }
      }
      Set-SynProp $it 'undone' $true
      $back++
    } catch {
      $errors.Add($leaf + ': ' + $_.Exception.Message)
      # The helper file stays while the place is empty: the next Undo puts it there.
      if (@($roots | Where-Object { Test-SynUnderRoot $target $_ }).Count -and (Test-Path -LiteralPath $target -PathType Leaf)) { Remove-SynHelper $target }
    }
  }
  # With an error the button stays: the files that are back are marked, a second try does the others.
  if ($errors.Count -eq 0) { Set-SynProp $m 'undoneAt' (Get-SynNowIso) }
  Set-SynProp $m 'state' 'done'
  Set-SynProp $m 'items' $items
  Set-SynProp $m 'undoDir' $undoDir
  Set-SynProp $m 'undoErrors' $errors.ToArray()
  Write-SynJsonSafe $path $m
  try { [System.IO.File]::Delete(($path -replace '\.json$', '.journal')) } catch { }
  Write-SynLog 'actions.log' ("undo transfer import {0}: {1} files, errors {2}" -f $manifest, $back, $errors.Count)
  $ok = ($errors.Count -eq 0)
  return [ordered]@{ ok = $ok; back = $back; errors = $errors.ToArray(); message = @{ key = $(if ($ok) { 'transfer.undone' } else { 'transfer.undoneErrors' }); vars = @{ n = $back; e = $errors.Count } } }
}
