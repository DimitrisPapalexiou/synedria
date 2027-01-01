# sessions.ps1 - read-only list of Claude Code projects and sessions on this computer.
# Reads the sessions of this computer, fast:
# it reads only the start and the end of each .jsonl file and caches the result.
# ASCII only. Target: Windows PowerShell 5.1.

$script:RxCwd = New-Object System.Text.RegularExpressions.Regex('"cwd":"((?:[^"\\]|\\.)*)"')
$script:RxBranch = New-Object System.Text.RegularExpressions.Regex('"gitBranch":"((?:[^"\\]|\\.)*)"')
$script:RxEntry = New-Object System.Text.RegularExpressions.Regex('"entrypoint":"([^"]*)"')
$script:RxTs = New-Object System.Text.RegularExpressions.Regex('"timestamp":"([^"]+)"')

function ConvertFrom-SynJsonFragment([string]$s) {
  if (-not $s) { return '' }
  try { return [regex]::Unescape($s) } catch { return $s }
}

function Get-SynShort([string]$s, [int]$n) {
  if (-not $s) { return '' }
  $s = ($s -replace '\s+', ' ').Trim()
  if ($s.Length -gt $n) { return $s.Substring(0, $n) + '...' }
  return $s
}

function Get-SynFirstText($content) {
  if ($null -eq $content) { return '' }
  if ($content -is [string]) { return $content }
  foreach ($b in @($content)) {
    if ($b.type -eq 'text' -and $b.text) { return [string]$b.text }
  }
  return ''
}

# cliSessionId -> what Claude Desktop shows in its sidebar
function Get-SynDesktopSessionMap {
  $map = @{}
  foreach ($d in (Get-SynDesktopDataDirs)) {
    $root = Join-Path $d 'claude-code-sessions'
    if (-not (Test-Path -LiteralPath $root)) { continue }
    foreach ($f in @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'local_*.json' -File -ErrorAction SilentlyContinue)) {
      # The files are large (snapshots). A full JSON parse takes ~100 ms each in PowerShell 5.1,
      # so we read the few top-level scalar keys with regex. The first match is the top-level key.
      $txt = ''
      try { $txt = Read-SynText $f.FullName } catch { continue }
      $get = {
        param($key)
        $m = [regex]::Match($txt, '"' + $key + '":\s*("((?:[^"\\]|\\.)*)"|true|false|-?\d+)')
        if (-not $m.Success) { return $null }
        if ($m.Groups[2].Success) { return (ConvertFrom-SynJsonFragment $m.Groups[2].Value) }
        return $m.Groups[1].Value
      }
      $last = ''
      $ms = & $get 'lastActivityAt'
      if ($ms -match '^\d+$') { try { $last = ([DateTimeOffset]::FromUnixTimeMilliseconds([int64]$ms)).UtcDateTime.ToString('o') } catch { } }
      $rec = [ordered]@{
        title    = [string](& $get 'title')
        archived = ((& $get 'isArchived') -eq 'true')
        last     = $last
        cwd      = [string](& $get 'cwd')
      }
      foreach ($k in 'cliSessionId', 'lastAssistantCliSessionId') {
        $id = [string](& $get $k)
        if ($id -and -not $map.ContainsKey($id)) { $map[$id] = $rec }
      }
    }
  }
  return $map
}

function Read-SynSessionFile([System.IO.FileInfo]$f) {
  $info = [ordered]@{
    cwd = ''; branch = ''; entry = ''; first = ''; start = ''; last = ''
    customTitle = ''; summary = ''; lastPrompt = ''
  }
  $fs = $null
  try {
    $fs = New-Object System.IO.FileStream($f.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)

    # ---- head ----
    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true, 65536)
    $n = 0
    while ($n -lt 400) {
      $line = $sr.ReadLine()
      if ($null -eq $line) { break }
      $n++
      if ($line.Length -eq 0) { continue }
      if (-not $info.start) { $m = $script:RxTs.Match($line); if ($m.Success) { $info.start = $m.Groups[1].Value } }
      if (-not $info.cwd) { $m = $script:RxCwd.Match($line); if ($m.Success) { $info.cwd = ConvertFrom-SynJsonFragment $m.Groups[1].Value } }
      if (-not $info.branch) { $m = $script:RxBranch.Match($line); if ($m.Success) { $info.branch = ConvertFrom-SynJsonFragment $m.Groups[1].Value } }
      if (-not $info.entry) { $m = $script:RxEntry.Match($line); if ($m.Success) { $info.entry = $m.Groups[1].Value } }
      if (-not $info.first -and $line.Contains('"type":"user"') -and -not $line.Contains('"tool_result"') -and $line.Length -lt 2000000) {
        try {
          $o = ConvertFrom-Json -InputObject $line
          if ($o.type -eq 'user' -and -not $o.isMeta -and $o.message) {
            $tx = Get-SynFirstText $o.message.content
            if ($tx -and -not $tx.TrimStart().StartsWith('<')) { $info.first = Get-SynShort $tx 300 }
          }
        } catch { }
      }
      if ($info.cwd -and $info.first -and $info.start -and $info.branch) { break }
    }

    # ---- tail ----
    $tailBytes = 262144
    $startPos = [Math]::Max([int64]0, $f.Length - $tailBytes)
    $fs.Seek($startPos, [System.IO.SeekOrigin]::Begin) | Out-Null
    $sr2 = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $false, 65536)
    $tail = $sr2.ReadToEnd()
    $lines = $tail -split "`n"
    $from = 0
    if ($startPos -gt 0) { $from = 1 }
    for ($i = $lines.Count - 1; $i -ge $from; $i--) {
      $line = $lines[$i]
      if ($line.Length -lt 3) { continue }
      if (-not $info.last) { $m = $script:RxTs.Match($line); if ($m.Success) { $info.last = $m.Groups[1].Value } }
      if (-not $info.customTitle -and $line.Contains('"type":"custom-title"')) {
        try { $o = ConvertFrom-Json -InputObject $line; if ($o.customTitle) { $info.customTitle = [string]$o.customTitle } } catch { }
      }
      if (-not $info.summary -and $line.Contains('"type":"summary"')) {
        try { $o = ConvertFrom-Json -InputObject $line; if ($o.summary) { $info.summary = [string]$o.summary } } catch { }
      }
      if (-not $info.lastPrompt -and $line.Contains('"type":"last-prompt"')) {
        try { $o = ConvertFrom-Json -InputObject $line; if ($o.lastPrompt) { $info.lastPrompt = Get-SynShort ([string]$o.lastPrompt) 300 } } catch { }
      }
      if ($info.last -and $info.customTitle -and $info.summary -and $info.lastPrompt) { break }
    }
  } catch {
  } finally {
    if ($fs) { $fs.Close() }
  }
  if (-not $info.last) { $info.last = $f.LastWriteTimeUtc.ToString('o') }
  if (-not $info.start) { $info.start = $info.last }
  return $info
}

# Folders of this computer, by the name of their history folder: what was chosen when conversations of another
# computer came here (the import records), and the folders under the code folder.
function Get-SynKnownFolders([string]$CodeRoot) {
  $map = @{}
  if ($CodeRoot -and (Test-Path -LiteralPath $CodeRoot)) {
    foreach ($d in @(Get-ChildItem -LiteralPath $CodeRoot -Directory -ErrorAction SilentlyContinue)) { $map[(Get-ClaudeFolderName $d.FullName)] = $d.FullName }
  }
  $bdir = Join-Path (Get-SynHome) 'backups'
  if (Test-Path -LiteralPath $bdir) {
    foreach ($f in @(Get-ChildItem -LiteralPath $bdir -Filter '*-transfer-import.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
      try {
        $m = Read-SynJson $f.FullName
        foreach ($c in @([string](Get-SynProp $m 'targetCwd' '')) + @(Get-SynProp $m 'targetCwds' @())) { if ($c) { $map[(Get-ClaudeFolderName ([string]$c))] = [string]$c } }
      } catch { }
    }
  }
  return $map
}

$script:SynFolderScan = @{}

# The folder of a conversation on THIS computer. A conversation that came from another computer, or that changed
# its folder in the middle, names the old folder in its first lines. The history folder it is in decides.
function Resolve-SynSessionCwd([string]$First, [string]$Project, $Desktop, [string]$Path, $Known) {
  if ($First -and (Get-ClaudeFolderName $First) -eq $Project) { return $First }
  if ($Desktop -and $Desktop.cwd -and (Get-ClaudeFolderName $Desktop.cwd) -eq $Project) { return [string]$Desktop.cwd }
  if ($Known.ContainsKey($Project)) { return [string]$Known[$Project] }
  # The whole file is read for this, so the answer is kept while the program runs.
  $key = $Path + '|' + (Get-Item -LiteralPath $Path).Length + '|' + $Project
  if (-not $script:SynFolderScan.ContainsKey($key)) { $script:SynFolderScan[$key] = Find-SynFolderInTranscript $Path $Project }
  if ($script:SynFolderScan[$key]) { return [string]$script:SynFolderScan[$key] }
  return $First
}

function Get-SynSessions([switch]$Refresh) {
  $root = Get-ClaudeProjectsRoot
  $cfg = Get-SynConfig
  $codeRoot = [string]$cfg.codeRoot
  if (-not (Test-Path -LiteralPath $root)) {
    return [ordered]@{ ok = $true; root = $root; rootExists = $false; projects = @() }
  }

  # cache: path -> { len, ticks, info }
  $cachePath = Join-Path (Get-SynSubDir 'cache') 'sessions-v1.json'
  $cache = @{}
  if (-not $Refresh) {
    try {
      $c = Read-SynJson $cachePath
      if ($c) { foreach ($p in $c.PSObject.Properties) { $cache[$p.Name] = $p.Value } }
    } catch { $cache = @{} }
  }
  $newCache = [ordered]@{}
  $changed = [bool]$Refresh
  $desktop = Get-SynDesktopSessionMap
  $known = Get-SynKnownFolders $codeRoot
  $cc = Find-SynClaudeCode
  # The path of Claude Code when the command "claude" does not open in a terminal ('' = it does). The page writes the command.
  $claudePath = ''
  if ($cc.found -and -not $cc.onPath) { $claudePath = [string]$cc.path }

  $projects = New-Object System.Collections.Generic.List[object]
  foreach ($dir in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
    $files = @(Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*.jsonl' -ErrorAction SilentlyContinue)
    # Syncthing: name.sync-conflict-...; pCloud and others: "conflicted"
    $conflicts = 0
    try {
      foreach ($cf in [System.IO.Directory]::EnumerateFiles($dir.FullName, '*conflict*', [System.IO.SearchOption]::AllDirectories)) { $conflicts++ }
    } catch { }
    $hasMemory = Test-Path -LiteralPath (Join-Path $dir.FullName 'memory')
    $items = New-Object System.Collections.Generic.List[object]
    $agentFiles = 0
    $bytes = [int64]0
    foreach ($f in $files) {
      $bytes += $f.Length
      if ($f.BaseName.StartsWith('agent-')) { $agentFiles++; continue }
      $key = $f.FullName
      $info = $null
      $hit = $cache[$key]
      if ($hit -and [int64]$hit.len -eq $f.Length -and [int64]$hit.ticks -eq $f.LastWriteTimeUtc.Ticks) { $info = $hit.info }
      if (-not $info) { $info = Read-SynSessionFile $f; $changed = $true }
      $newCache[$key] = [ordered]@{ len = $f.Length; ticks = $f.LastWriteTimeUtc.Ticks; info = $info }

      $dk = $desktop[$f.BaseName]
      $title = ''; $titleSource = ''
      if ($dk -and $dk.title) { $title = $dk.title; $titleSource = 'desktop' }
      elseif ($info.customTitle) { $title = $info.customTitle; $titleSource = 'custom' }
      elseif ($info.summary) { $title = $info.summary; $titleSource = 'summary' }
      elseif ($info.first) { $title = $info.first; $titleSource = 'first' }
      $items.Add([pscustomobject][ordered]@{
          id          = $f.BaseName
          title       = (Get-SynShort $title 160)
          titleSource = $titleSource
          first       = [string]$info.first
          lastPrompt  = [string]$info.lastPrompt
          cwd         = (Resolve-SynSessionCwd ([string]$info.cwd) $dir.Name $dk $f.FullName $known)
          branch      = [string]$info.branch
          entry       = [string]$info.entry
          sizeKB      = [math]::Round($f.Length / 1KB, 1)
          start       = [string]$info.start
          last        = [string]$info.last
          inDesktop   = [bool]$dk
          archived    = [bool]($dk -and $dk.archived)
        })
    }
    $sorted = @($items | Sort-Object -Property last -Descending)
    $projCwd = ''
    foreach ($s in $sorted) { if ($s.cwd) { $projCwd = $s.cwd; break } }
    $cwdExists = $false
    $underRoot = $false
    if ($projCwd) {
      $cwdExists = Test-Path -LiteralPath $projCwd
      if ($codeRoot) { $underRoot = $projCwd.ToLower().StartsWith($codeRoot.ToLower().TrimEnd('\') + '\') -or ($projCwd.ToLower() -eq $codeRoot.ToLower()) }
    }
    $name = $dir.Name
    if ($projCwd) { $name = Split-Path -Leaf $projCwd }
    $last = ''
    if ($sorted.Count -gt 0) { $last = $sorted[0].last }
    $projects.Add([pscustomobject][ordered]@{
        folder     = $dir.Name
        name       = $name
        cwd        = $projCwd
        cwdExists  = $cwdExists
        underRoot  = $underRoot
        sessions   = $sorted.Count
        inDesktop  = @($sorted | Where-Object { $_.inDesktop }).Count
        agentFiles = $agentFiles
        sizeMB     = [math]::Round($bytes / 1MB, 2)
        conflicts  = $conflicts
        memory     = $hasMemory
        last       = $last
        worktree   = ($projCwd -match '\\\.claude\\worktrees\\')
        dupOf      = @()
        items      = $sorted
      })
  }

  # Same project name in more than one history folder (for example P:\... and C:\...)
  foreach ($p in $projects) {
    $others = @($projects | Where-Object { $_.folder -ne $p.folder -and $_.name -and $_.name.ToLower() -eq $p.name.ToLower() } | ForEach-Object { $_.folder })
    $p.dupOf = $others
  }

  if ($changed -or $newCache.Count -ne $cache.Count) {
    try { Write-SynText $cachePath (ConvertTo-SynJson $newCache -Compress) } catch { }
  }

  return [ordered]@{
    ok        = $true
    computer  = $env:COMPUTERNAME
    root      = $root
    rootExists = $true
    codeRoot  = $codeRoot
    claudePath = $claudePath
    generated = (Get-SynNowIso)
    projects  = @($projects | Sort-Object -Property last -Descending)
  }
}
