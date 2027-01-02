# sessionfile.ps1 - save conversations to ONE file, and open such a file on another computer, without a
# shared folder. Only what is new is here: packing, the checks of a package, the plan, the backup, the copy
# and the undo are the functions of transfer.ps1. Design: docs/SAVE-OPEN-FILE.md.
# ASCII only. Target: Windows PowerShell 5.1.

$script:SynOpenFile = $null    # the file that is open now: id, dir, packages (paths of the packages in it)
$script:SynSavedFile = ''      # the last file that was saved ("Show the file")

function New-SynTempId { return [guid]::NewGuid().ToString('N') }

# The Downloads folder of this person (it can be on another disk).
function Get-SynDownloadsDir {
  if ($env:SYNEDRIA_DOWNLOADS_DIR) { return $env:SYNEDRIA_DOWNLOADS_DIR }
  $p = ''
  try {
    $k = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop
    $p = [System.Environment]::ExpandEnvironmentVariables([string]$k.'{374DE290-123F-4565-9164-39C4925E467B}')
  } catch { $p = '' }
  if ($p -match '^([A-Za-z]:\\|\\\\)' -and (Test-Path -LiteralPath $p -PathType Container)) { return $p }
  return (Join-Path $env:USERPROFILE 'Downloads')
}

# Text of a title or a folder name that is safe in a file name (letters of every language stay).
function Get-SynFileNameText([string]$s, [int]$max) {
  $t = $s -replace '[\x00-\x1f\x7f-\x9f<>:"/\\|?*\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]', ' '
  $t = ($t -replace '\s+', ' ').Trim(' ', '.')
  if ($t.Length -gt $max) {
    $t = $t.Substring(0, $max)
    # Not half of a character that takes two places (an emoji).
    if ([char]::IsHighSurrogate($t[$t.Length - 1])) { $t = $t.Substring(0, $t.Length - 1) }
    $t = $t.Trim(' ', '.')
  }
  return $t
}

# "Synedria - <title> - 2026-12-23.zip", "Synedria - <project> (12) - 2026-12-23.zip".
function Get-SynSaveName($packed) {
  $list = @($packed)
  $what = ''
  if ($list.Count -eq 1) {
    # A title with a key or a password never becomes a file name.
    if (-not (Test-SynHasSecret $list[0].title)) { $what = Get-SynFileNameText $list[0].title 60 }
    if (-not $what) { $what = Get-SynFileNameText $list[0].projectName 60 }
  } else {
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($x in $list) { if (-not $names.Contains($x.projectName)) { $names.Add($x.projectName) } }
    $some = @($names | Select-Object -First 3) -join ', '
    if ($names.Count -gt 3) { $some += ', ...' }
    $what = '{0} ({1})' -f (Get-SynFileNameText $some 60), $list.Count
  }
  if (-not $what) { $what = 'conversation' }
  return ('Synedria - {0} - {1}' -f $what, (Get-Date).ToString('yyyy-MM-dd', $script:Inv))
}

# ---------- save ----------

# Puts the conversations of $Sessions ({project, id}) in one file in Downloads. The source is only read.
function Save-SynSessionsFile($Sessions) {
  $r = [ordered]@{ ok = $false; message = $null; conversations = 0; merged = 0; failed = @(); warnings = @() }
  $want = New-Object System.Collections.Generic.List[object]
  foreach ($x in @($Sessions)) {
    if ($null -ne $x) { $want.Add(@{ project = [string](Get-SynProp $x 'project' ''); id = [string](Get-SynProp $x 'id' '') }) }
  }
  if ($want.Count -eq 0) { $r.message = @{ key = 'file.err.nothingChosen' }; return $r }
  $max = $script:SynLimits.conversations
  if ($want.Count -gt $max) { $r.message = @{ key = 'file.err.tooMany'; vars = @{ max = $max } }; return $r }

  $dir = Join-Path (Get-SynSubDir 'tmp') ('save-' + (New-SynTempId))
  try {
    Initialize-SynDir $dir | Out-Null
    $index = Get-SynDesktopRecordIndex
    $from = Get-SynPackageFrom
    $packed = New-Object System.Collections.Generic.List[object]
    $failed = New-Object System.Collections.Generic.List[object]
    $seen = @{}       # project|conversation -> 1
    $known = @{}      # project|file -> SHA-256
    $total = [int64]0
    $changed = 0; $skipped = 0; $noDesktop = 0
    foreach ($s in $want) {
      $title = $s.id
      $path = Join-Path $dir ('p{0:d4}.zip' -f ($packed.Count + 1))
      try {
        $source = Get-SynSessionSource $s.project $s.id $index
        if (-not $source) { throw 'the conversation was not found' }
        if ($source.mainId -ne $s.id) {
          # An older part was chosen: the dates and the title come from the newest transcript.
          $main = Get-SynSessionSource $s.project $source.mainId $index
          if ($main) { $source = $main }
        }
        if ($source.title) { $title = $source.title }
        # Two rows of the list can be the same conversation: an older transcript of the same Desktop record.
        $key = $source.project + '|' + $source.mainId
        if ($seen.ContainsKey($key)) { $r.merged++; continue }
        if (-not (Test-SynFreeSpace $dir $source.bytes)) { $r.message = @{ key = 'file.err.noSpace' }; return $r }
        $made = Write-SynPackage $source $path $from
        $chk = Read-SynPackageFile $path
        if (-not $chk.valid) { throw ('the package cannot be read back: ' + $chk.detail) }
        foreach ($f in @($chk.manifest.files)) {
          $fk = $source.project + '|' + [string]$f.entry
          if ($known.ContainsKey($fk) -and $known[$fk] -ne [string]$f.sha256) { throw 'a file changed while Synedria copied it' }
          $known[$fk] = [string]$f.sha256
        }
        $seen[$key] = 1
        $total += $made.sizeBytes
        if ($made.changed) { $changed++ }
        if ($source.skipped -gt 0) { $skipped++ }
        if (-not $source.rec) { $noDesktop++ }
        $packed.Add(@{ path = $path; title = $source.title; projectName = (Split-Path -Leaf $source.cwd); sizeBytes = $made.sizeBytes })
      } catch {
        # One conversation that cannot be packed does not stop the others. The page names it.
        $failed.Add([ordered]@{ title = $title; error = $_.Exception.Message })
        try { [System.IO.File]::Delete($path) } catch { }
      }
      if ($total -gt $script:SynLimits.fileBytes) { $r.message = @{ key = 'file.err.tooLargeSave'; vars = @{ gb = [int]($script:SynLimits.fileBytes / 1GB) } }; return $r }
    }
    $r.failed = $failed.ToArray()
    if ($packed.Count -eq 0) {
      $why = ''
      if ($failed.Count) { $why = $failed[0].error }
      $r.message = @{ key = 'file.err.save'; vars = @{ error = $why } }
      return $r
    }

    # One conversation: its package is the file. More: a zip with the packages in it.
    $done = $packed[0].path
    if ($packed.Count -gt 1) {
      if (-not (Test-SynFreeSpace $dir $total)) { $r.message = @{ key = 'file.err.noSpace' }; return $r }
      $done = Join-Path $dir 'all.zip'
      Join-SynPackages $packed.ToArray() $done $from
    }
    $chk2 = Open-SynPackageFile $done -AllowSeveral
    try { if (-not $chk2.valid) { throw ('the file cannot be read back: ' + $chk2.detail) } } finally { Close-SynPackage $chk2 }

    $target = Get-SynDownloadsDir
    Initialize-SynDir $target | Out-Null
    $final = Move-SynFileNew $done $target (Get-SynSaveName $packed.ToArray())
    $script:SynSavedFile = $final
    $len = (New-Object System.IO.FileInfo($final)).Length

    $warn = New-Object System.Collections.Generic.List[object]
    if ($r.merged) { $warn.Add(@{ key = 'file.warn.merged'; vars = @{ n = $r.merged } }) }
    if ($changed) { $warn.Add(@{ key = 'file.warn.changed'; vars = @{ n = $changed } }) }
    if ($noDesktop) { $warn.Add(@{ key = 'file.warn.noDesktop'; vars = @{ n = $noDesktop } }) }
    if ($skipped) { $warn.Add(@{ key = 'transfer.warn.skipped' }) }
    $r.warnings = $warn.ToArray()
    $r.ok = $true
    $r.conversations = $packed.Count
    $r.path = $final
    $r.file = (Split-Path -Leaf $final)
    $r.dir = $target
    $r.sizeBytes = $len
    $r.message = @{ key = 'file.saved'; vars = @{ n = $packed.Count; file = $r.file; dir = $target } }
    Write-SynLog 'actions.log' ("file save: {0} conversations, {1} failed, {2} bytes, {3}" -f $packed.Count, $failed.Count, $len, $final)
    return $r
  } catch {
    Write-SynLog 'actions.log' ('file save FAILED: ' + $_.Exception.Message)
    $r.ok = $false
    $r.message = @{ key = 'file.err.save'; vars = @{ error = $_.Exception.Message } }
    return $r
  } finally { Remove-SynStaging $dir }
}

# Several packages in one zip, stored as they are, with a manifest (version 2 of the format).
function Join-SynPackages($packed, [string]$path, $from) {
  $list = New-Object System.Collections.Generic.List[object]
  $fsOut = New-Object System.IO.FileStream($path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
  $zip = New-Object System.IO.Compression.ZipArchive($fsOut, [System.IO.Compression.ZipArchiveMode]::Create, $false, [System.Text.Encoding]::UTF8)
  try {
    foreach ($x in $packed) {
      $en = 'packages/{0:d4}.zip' -f ($list.Count + 1)
      $a = Add-SynZipFile $zip $x.path $en -Store
      $list.Add([ordered]@{ entry = $en; size = $a.size; sha256 = $a.sha256; title = $x.title; project = $x.projectName })
      # The copy in the big file is complete: free the disk.
      [System.IO.File]::Delete($x.path)
    }
    $manifest = [ordered]@{
      format = $script:SynTransferFormat; formatVersion = $script:SynSeveralVersion
      createdAt = (Get-SynNowIso); source = $from; packages = $list.ToArray()
    }
    Add-SynZipBytes $zip ($script:Utf8NoBom.GetBytes((ConvertTo-SynJson $manifest) + "`n")) 'manifest.json'
  } finally { if ($zip) { $zip.Dispose() }; $fsOut.Close() }
}

# Moves a finished file to $dir as "<name>.zip", or "<name> (2).zip" ... Never replaces a file.
function Move-SynFileNew([string]$src, [string]$dir, [string]$name, [string]$ext = '.zip') {
  for ($i = 1; $i -le 999; $i++) {
    $leaf = $name + $ext
    if ($i -gt 1) { $leaf = '{0} ({1}){2}' -f $name, $i, $ext }
    $dst = [System.IO.Path]::Combine($dir, $leaf)
    if (Test-Path -LiteralPath $dst) { continue }
    [System.IO.File]::Move($src, $dst)
    return $dst
  }
  throw 'too many files with the same name'
}

# ---------- open ----------

# Closes the open file: its temporary folder goes away.
function Close-SynFile {
  $o = $script:SynOpenFile
  $script:SynOpenFile = $null
  if ($o) { Remove-SynStaging $o.dir }
}

# Temporary files that a stopped Synedria left behind. They hold conversations. Called when the server
# starts and when it stops.
function Clear-SynTempFiles {
  $script:SynOpenFile = $null
  $tmp = Join-Path (Get-SynHome) 'tmp'
  if (-not (Test-Path -LiteralPath $tmp -PathType Container)) { return }
  foreach ($d in @(Get-ChildItem -LiteralPath $tmp -Directory -Force -ErrorAction SilentlyContinue)) { Remove-SynStaging $d.FullName }
  foreach ($f in @(Get-ChildItem -LiteralPath $tmp -File -Force -Filter 'synedria-*.zip.tmp' -ErrorAction SilentlyContinue)) {
    try { [System.IO.File]::Delete($f.FullName) } catch { }
  }
}

# Takes a file from the page: a stream of exactly $length bytes. It goes to a temporary file in blocks,
# never into memory. Then every check, then the plan. Nothing of the Claude folders is touched.
function Receive-SynFile($stream, [int64]$length) {
  Close-SynFile
  $lim = $script:SynLimits
  if ($length -le 0) { return [ordered]@{ ok = $false; message = @{ key = 'file.err.empty' } } }
  if ($length -gt $lim.fileBytes) { return [ordered]@{ ok = $false; message = @{ key = 'file.err.tooLarge'; vars = @{ gb = [int]($lim.fileBytes / 1GB) } } } }
  $id = New-SynTempId
  $dir = Join-Path (Get-SynSubDir 'tmp') ('upload-' + $id)
  $buf = New-Object byte[] 1048576
  $left = $length
  $keep = $false
  try {
    # Twice: the file, and the packages inside it.
    if (-not (Test-SynFreeSpace $dir (2 * $length))) {
      # Read the rest, else the browser shows a network error and not this answer.
      while ($left -gt 0) { $n = $stream.Read($buf, 0, $buf.Length); if ($n -le 0) { break }; $left -= $n }
      return [ordered]@{ ok = $false; message = @{ key = 'file.err.noSpace' } }
    }
    Initialize-SynDir $dir | Out-Null
    $path = Join-Path $dir 'upload.zip'
    $fo = New-Object System.IO.FileStream($path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1048576)
    try {
      while ($left -gt 0) {
        $n = $stream.Read($buf, 0, [int][Math]::Min([int64]$buf.Length, $left))
        if ($n -le 0) { break }
        $fo.Write($buf, 0, $n)
        $left -= $n
      }
    } finally { $fo.Close() }
    if ($left -ne 0) { throw 'the file did not arrive complete' }

    $set = Open-SynFileSet $path $dir
    if ($set.message) { return [ordered]@{ ok = $false; message = $set.message } }
    $script:SynOpenFile = @{ id = $id; dir = $dir; packages = $set.packages }
    $keep = $true
    Write-SynLog 'actions.log' ("file open: {0} bytes, {1} conversations" -f $length, @($set.packages).Count)
    return (Get-SynFilePlan $id $null)
  } catch {
    $keep = $false
    $script:SynOpenFile = $null
    Write-SynLog 'actions.log' ('file open FAILED: ' + $_.Exception.Message)
    return [ordered]@{ ok = $false; message = @{ key = 'file.err.bad'; vars = @{ error = $_.Exception.Message } } }
  } finally { if (-not $keep) { Remove-SynStaging $dir } }
}

# Checks the file and takes the packages out of it. Returns @{ packages = paths; message = what is wrong }.
function Open-SynFileSet([string]$path, [string]$dir) {
  $out = @{ packages = @(); message = $null }
  $paths = New-Object System.Collections.Generic.List[string]
  $p = Open-SynPackageFile $path -AllowSeveral
  try {
    if (-not $p.valid) { $out.message = Get-SynFileProblem $p; return $out }
    if (-not $p.several) { $paths.Add($path) }
    else {
      if (-not (Test-SynFreeSpace $dir $p.unpacked)) { $out.message = @{ key = 'file.err.noSpace' }; return $out }
      foreach ($f in @($p.manifest.packages)) {
        $entry = $p.entries[[string]$f.entry]
        $dst = Join-Path $dir ('p{0:d4}.zip' -f ($paths.Count + 1))
        $got = Expand-SynEntry $entry $dst ([int64]$f.size)
        if ($got -ne [string]$f.sha256) { throw 'checksum' }
        $paths.Add($dst)
      }
    }
    $several = $p.several
  } catch {
    if ($_.Exception.Message -ne 'checksum') { throw }
    $out.message = @{ key = 'file.err.hash' }
    return $out
  } finally { Close-SynPackage $p }
  if ($several) {
    try { [System.IO.File]::Delete($path) } catch { }
    $total = [int64]0
    $records = [int64]0
    $seen = @{}
    foreach ($x in $paths) {
      $c = Read-SynPackageFile $x
      if (-not $c.valid) { $out.message = Get-SynFileProblem $c; return $out }
      $total += $c.unpacked
      if ($total -gt $script:SynLimits.unpackedBytes) { $out.message = @{ key = 'file.err.bad'; vars = @{ error = 'too large when unpacked' } }; return $out }
      foreach ($f in @($c.manifest.files)) { if ([string]$f.kind -eq 'desktop') { $records += [int64]$f.size } }
      if ($records -gt $script:SynLimits.recordsBytes) { $out.message = @{ key = 'file.err.bad'; vars = @{ error = 'the Claude Desktop records are too large' } }; return $out }
      $k = [string]$c.manifest.session.cwd + '|' + [string]$c.manifest.session.mainCliSessionId
      if ($seen.ContainsKey($k)) { $out.message = @{ key = 'file.err.bad'; vars = @{ error = 'a conversation is twice in the file' } }; return $out }
      $seen[$k] = 1
    }
  }
  $out.packages = $paths.ToArray()
  return $out
}

function Get-SynFileProblem($p) {
  if ($p.error -eq 'transfer.err.newerFormat') { return @{ key = 'file.err.newer' } }
  return @{ key = 'file.err.bad'; vars = @{ error = [string]$p.detail } }
}

# The plan speaks about a package from the transfer folder. For a file that the person opened, the text that
# tells what to do is another one (no cloud drive, no "send again").
function Get-SynFileMessage($message) {
  if (-not $message) { return $null }
  if ($message.key -eq 'transfer.err.hash') { return @{ key = 'file.err.hash' } }
  if ($message.key -eq 'transfer.err.badPackage') { return @{ key = 'file.err.bad'; vars = $message.vars } }
  return $message
}

# ---------- the plan ----------

# The answers of the page: "3" -> { targetCwd, force }.
function Get-SynFileChoices($Items) {
  $map = @{}
  foreach ($x in @($Items)) {
    if ($null -eq $x) { continue }
    $n = 0
    if (-not [int]::TryParse([string](Get-SynProp $x 'n' ''), [ref]$n) -or $n -lt 1) { continue }
    $map[[string]$n] = @{ n = $n; targetCwd = [string](Get-SynProp $x 'targetCwd' ''); force = ((Get-SynProp $x 'force' $false) -eq $true) }
  }
  return $map
}

function Test-SynFileOpen([string]$Id) {
  return [bool]($script:SynOpenFile -and $Id -and $Id -ceq $script:SynOpenFile.id -and (Test-Path -LiteralPath $script:SynOpenFile.dir -PathType Container))
}

# new, more, same, list, here, both, choose, blocked. See docs/SAVE-OPEN-FILE.md.
function Get-SynFileState($plan, $work) {
  if ($plan.pathMode -eq 'choose') { return 'choose' }
  if (-not $plan.ok) { return 'blocked' }
  # listOnly: the title, or a transcript without new messages that comes with a newer title.
  $conv = @($work | Where-Object { $_.kind -ne 'desktop' -and -not $_.listOnly })
  if (@($conv | Where-Object { $_.action -eq 'conflict' }).Count -gt 0) {
    if ($plan.both -gt 0) { return 'both' }
    return 'here'
  }
  if (@($conv | Where-Object { $_.action -ne 'same' }).Count -eq 0) {
    # The messages are the same. "list": only the record of Claude Desktop is missing here, or older.
    if ($plan.add + $plan.replace -gt 0) { return 'list' }
    return 'same'
  }
  if (@($conv | Where-Object { $_.kind -eq 'transcript' -and $_.action -ne 'add' }).Count -eq 0) { return 'new' }
  return 'more'
}

# One line per conversation of the open file. Nothing is written.
function Get-SynFilePlan([string]$Id, $Items) {
  if (-not (Test-SynFileOpen $Id)) { return [ordered]@{ ok = $false; gone = $true; message = @{ key = 'file.err.gone' } } }
  $choices = Get-SynFileChoices $Items
  $rows = New-Object System.Collections.Generic.List[object]
  foreach ($path in @($script:SynOpenFile.packages)) {
    $n = $rows.Count + 1
    $c = $choices[[string]$n]
    $where = ''
    if ($c) { $where = $c.targetCwd }
    $pkg = Open-SynPackageFile $path
    try {
      if (-not $pkg.valid) { throw $pkg.detail }
      $pw = Get-SynTransferPlan $pkg $where -AnyFolder
      $row = $pw.plan
      $row.message = Get-SynFileMessage $row.message
      $s = $pkg.manifest.session
      $row.n = $n
      $row.state = Get-SynFileState $pw.plan $pw.work
      $row.project = [string]$s.projectName
      $row.lastActivityAt = [string]$s.lastActivityAt
      $row.files = @($pkg.manifest.files).Count
      $row.totalBytes = [int64](Get-SynProp $pkg.manifest 'totalBytes' 0)
      $rows.Add($row)
    } finally { Close-SynPackage $pkg }
  }
  $code = Get-SynCodeFolders
  return [ordered]@{
    ok = $true; id = $Id; applied = $false; claudeRunning = (Test-SynMoveBlocked)
    root = $code.root; folders = @($code.folders); conversations = $rows.ToArray(); message = $null
  }
}

# ---------- import ----------

# Imports the conversations of $Items from the open file. Afterwards the file is closed, also when it was
# damaged. It stays open when the person can go on (Claude is open, a question, a folder to choose).
function Invoke-SynFileImport([string]$Id, $Items) {
  if (-not (Test-SynFileOpen $Id)) { return [ordered]@{ ok = $false; applied = $false; gone = $true; message = @{ key = 'file.err.gone' } } }
  $r = Invoke-SynFileImportRun $Items
  if ($r.applied -or $r.gone) { Close-SynFile }
  return $r
}

function Invoke-SynFileImportRun($Items) {
  $r = [ordered]@{ ok = $false; applied = $false; gone = $false; message = $null }
  $paths = @($script:SynOpenFile.packages)
  $choices = Get-SynFileChoices $Items
  $picked = @($choices.Values | Where-Object { $_.n -le $paths.Count } | Sort-Object -Property { $_.n })
  if ($picked.Count -eq 0) { $r.message = @{ key = 'file.err.nothingChosen' }; return $r }
  if (Test-SynMoveBlocked) { $r.claudeRunning = $true; $r.message = @{ key = 'file.err.claudeRunning' }; return $r }

  $jobs = New-Object System.Collections.Generic.List[object]
  $ask = New-Object System.Collections.Generic.List[string]
  $run = $null
  try {
    # The plan of every chosen conversation, computed now: something can have changed since the page showed it.
    $targets = @{}
    $need = [int64]0       # new files, backups, and one more time the largest file (the helper file next to it)
    $largest = [int64]0
    $count = 0
    foreach ($c in $picked) {
      $pkg = Open-SynPackageFile $paths[$c.n - 1]
      $job = @{ pkg = $pkg; plan = $null; todo = @() }
      $jobs.Add($job)
      if (-not $pkg.valid) { $r.gone = $true; $r.message = @{ key = 'file.err.bad'; vars = @{ error = $pkg.detail } }; return $r }
      $pw = Get-SynTransferPlan $pkg $c.targetCwd -AnyFolder
      $job.plan = $pw.plan
      if ($pw.plan.pathMode -eq 'choose' -or -not $pw.plan.ok) {
        $r.n = $c.n
        $r.message = Get-SynFileMessage $pw.plan.message
        if (-not $r.message) { $r.message = @{ key = 'transfer.err.chooseTarget' } }
        return $r
      }
      if ($pw.plan.conflict -gt 0 -and -not $c.force) { $ask.Add([string]$pw.plan.title); continue }
      $todo = New-Object System.Collections.Generic.List[object]
      foreach ($w in @($pw.work | Where-Object { $_.action -ne 'same' })) {
        # Two conversations can share an older transcript: it is written once. Another content for the same
        # place is not a file that Synedria made.
        $k = $w.target.ToLowerInvariant()
        if ($targets.ContainsKey($k)) {
          if ($targets[$k] -ne $w.expectedSha) { $r.gone = $true; $r.message = @{ key = 'file.err.bad'; vars = @{ error = 'two conversations write the same file' } }; return $r }
          continue
        }
        $targets[$k] = $w.expectedSha
        $need += $w.size
        if ($w.size -gt $largest) { $largest = $w.size }
        if ($w.action -ne 'add') { $need += (New-Object System.IO.FileInfo($w.target)).Length }
        $todo.Add($w)
      }
      $job.todo = $todo.ToArray()
      $count += $todo.Count
    }
    if ($ask.Count -gt 0) {
      $r.needsConfirm = $true
      $r.titles = $ask.ToArray()
      $r.message = @{ key = 'file.err.needsConfirm'; vars = @{ n = $ask.Count } }
      return $r
    }
    if ($count -eq 0) { $r.message = @{ key = 'transfer.err.nothing' }; return $r }
    $need += $largest
    if (-not (Test-SynFreeSpace (Get-SynHome) $need) -or -not (Test-SynFreeSpace (Get-ClaudeProjectsRoot) $need)) { $r.message = @{ key = 'file.err.noSpace' }; return $r }

    # Step 1 for ALL conversations. Until it is done, nothing in the Claude folders is touched.
    $run = New-SynImportRun
    try { foreach ($job in $jobs) { Expand-SynImportWork $job.pkg $job.todo $run } }
    catch {
      $r.gone = $true
      if ($_.Exception.Message -eq 'checksum') { $r.message = @{ key = 'file.err.hash' } }
      else { $r.message = @{ key = 'file.err.bad'; vars = @{ error = $_.Exception.Message } } }
      Write-SynLog 'actions.log' ('file import FAILED before any change: ' + $_.Exception.Message)
      return $r
    }

    # Step 2, one conversation after the other. One record and one Undo for all.
    $titles = New-Object System.Collections.Generic.List[string]
    $sids = New-Object System.Collections.Generic.List[string]
    $stopped = New-Object System.Collections.Generic.List[object]
    foreach ($job in $jobs) {
      if (@($job.todo).Count -eq 0) { continue }
      $titles.Add([string]$job.plan.title)
      foreach ($x in @($job.pkg.manifest.session.cliSessionIds)) { $sids.Add([string]$x) }
    }
    # Written before the first file: what the import is going to do.
    $fields = [ordered]@{
      package = ''; fromComputer = [string]$jobs[0].plan.fromComputer; title = $titles[0]
      conversations = $titles.Count; titles = $titles.ToArray(); cliSessionIds = $sids.ToArray()
      targetCwds = @(@($jobs | Where-Object { @($_.todo).Count -gt 0 } | ForEach-Object { [string]$_.plan.targetCwd }) | Where-Object { $_ } | Select-Object -Unique)
    }
    $titles = New-Object System.Collections.Generic.List[string]
    $sids = New-Object System.Collections.Generic.List[string]
    $inDesktop = 0; $archived = 0; $deleted = 0
    $step = ''
    foreach ($job in $jobs) {
      if (@($job.todo).Count -eq 0) { continue }
      if ($step -ne 'claude') { $step = Invoke-SynImportStep $run $fields $job.todo }
      # Claude was opened: this conversation and the rest stay out. Another file here than in the plan: only
      # this one stays out.
      if ($step -eq 'claude' -or $step -eq 'changed') { $stopped.Add([ordered]@{ title = [string]$job.plan.title; key = 'file.stop.' + $step }); continue }
      $r.applied = $true
      $titles.Add([string]$job.plan.title)
      foreach ($x in @($job.pkg.manifest.session.cliSessionIds)) { $sids.Add([string]$x) }
      if ($step -eq 'error') { break }
      if ($job.plan.desktop.mode -eq 'record') {
        # Deleted in Claude Desktop on this computer before: nobody knows whether the list shows it again.
        if ($job.plan.desktop.tombstone) { $deleted++ } elseif ($job.plan.archived) { $archived++ } else { $inDesktop++ }
      }
    }
    $r.stopped = $stopped.ToArray()
    if (-not $r.applied) {
      if ($step -eq 'claude') { $r.claudeRunning = $true; $r.message = @{ key = 'file.err.claudeRunning' } }
      else { $r.message = @{ key = 'transfer.err.changedNow' } }
      return $r
    }
    $fields.conversations = $titles.Count
    if ($titles.Count) { $fields.title = $titles[0] }
    $fields.titles = $titles.ToArray()
    $fields.cliSessionIds = $sids.ToArray()
    $r.manifest = Complete-SynImportRecord $run $fields
    $r.conversations = $titles.Count
    $r.copied = $run.done.Count
    $r.errors = $run.errors.ToArray()
    if ($run.errors.Count -gt 0) {
      $r.message = @{ key = 'file.importedErrors'; vars = @{ n = @($run.done | Where-Object { $_.action -ne 'error' }).Count } }
    } else {
      $r.ok = $true
      $r.inDesktop = $inDesktop
      $r.archived = $archived
      $r.deleted = $deleted
      $r.terminalOnly = $titles.Count - $inDesktop - $archived - $deleted
      $r.message = @{ key = 'file.imported'; vars = @{ n = $titles.Count } }
    }
    Write-SynLog 'actions.log' ("file import: {0} conversations, {1} files, errors {2}, record {3}" -f $titles.Count, $run.done.Count, $run.errors.Count, $r.manifest)
    return $r
  } finally {
    foreach ($job in $jobs) { Close-SynPackage $job.pkg }
    if ($run) { Remove-SynStaging $run.stage }
  }
}
