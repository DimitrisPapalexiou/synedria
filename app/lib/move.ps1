# move.ps1 - move the Claude Code history of a project from an old code path to a new one.
# Moves the history of a project, with a plan (dry run), a manifest and undo.
# Moves only. Never deletes. ASCII only. Target: Windows PowerShell 5.1.

function Test-SynMoveBlocked {
  # Tests set SYNEDRIA_SKIP_RUNNING_CHECK=1 because Claude Desktop runs them.
  if ($env:SYNEDRIA_SKIP_RUNNING_CHECK -eq '1') { return $false }
  return (Test-SynClaudeRunning)
}

function Get-SynMovePlan([string]$From, [string]$To) {
  $root = Get-ClaudeProjectsRoot
  $r = [ordered]@{ ok = $false; root = $root; from = ''; fromPath = ''; to = ''; toPath = ''; toCode = $To; toCodeExists = $false; items = @(); move = 0; skip = 0; desktopSessions = 0; claudeRunning = (Test-SynMoveBlocked); message = $null }
  if (-not $From -or -not $To) { $r.message = @{ key = 'move.err.missing' }; return $r }
  if (-not [System.IO.Path]::IsPathRooted($To)) { $r.message = @{ key = 'move.err.toNotRooted' }; return $r }
  $srcName = $From
  if (-not (Test-Path -LiteralPath (Join-Path $root $srcName))) { $srcName = Get-ClaudeFolderName $From }
  if ($srcName -match '[\\/]' -or $srcName -eq '..' -or $srcName -eq '.') { $r.message = @{ key = 'move.err.noSource' }; return $r }
  $src = Join-Path $root $srcName
  $dstName = Get-ClaudeFolderName $To
  $dst = Join-Path $root $dstName
  $r.from = $srcName; $r.fromPath = $src; $r.to = $dstName; $r.toPath = $dst
  $r.toCodeExists = Test-Path -LiteralPath $To
  if (-not (Test-Path -LiteralPath $src -PathType Container)) { $r.message = @{ key = 'move.err.noSource' }; return $r }
  if ($srcName -eq $dstName) { $r.message = @{ key = 'move.err.same' }; return $r }

  $desktop = @{}
  try { $desktop = Get-SynDesktopSessionMap } catch { }
  $items = New-Object System.Collections.Generic.List[object]
  foreach ($it in @(Get-ChildItem -LiteralPath $src -Force -ErrorAction SilentlyContinue)) {
    if ($it.Name -eq 'memory') { continue }
    $target = Join-Path $dst $it.Name
    $kind = 'other'
    if (-not $it.PSIsContainer -and $it.Extension -eq '.jsonl') { $kind = 'session' }
    elseif ($it.PSIsContainer) { $kind = 'folder' }
    $inDesktop = $false
    if ($kind -eq 'session' -and $desktop.ContainsKey($it.BaseName)) { $inDesktop = $true; $r.desktopSessions++ }
    $action = 'move'
    if (Test-Path -LiteralPath $target) { $action = 'skip'; $r.skip++ } else { $r.move++ }
    $items.Add([ordered]@{ name = $it.Name; kind = $kind; action = $action; src = $it.FullName; dst = $target; inDesktop = $inDesktop })
  }
  $mem = Join-Path $src 'memory'
  if (Test-Path -LiteralPath $mem) {
    $dstMem = Join-Path $dst 'memory'
    $target = $dstMem
    $action = 'move'
    if (Test-Path -LiteralPath $dstMem) {
      $target = Join-Path $dstMem ('from-' + $srcName)
      $action = 'merge'
      if (Test-Path -LiteralPath $target) { $action = 'skip' }
    }
    if ($action -eq 'skip') { $r.skip++ } else { $r.move++ }
    $items.Add([ordered]@{ name = 'memory'; kind = 'memory'; action = $action; src = $mem; dst = $target; inDesktop = $false })
  }
  $r.items = $items.ToArray()
  $r.ok = $true
  return $r
}

function Invoke-SynMove([string]$From, [string]$To, [switch]$Apply) {
  $plan = Get-SynMovePlan $From $To
  if (-not $plan.ok -or -not $Apply) { $plan.applied = $false; return $plan }
  if (Test-SynMoveBlocked) { $plan.ok = $false; $plan.applied = $false; $plan.message = @{ key = 'move.err.claudeRunning' }; return $plan }
  if ($plan.move -eq 0) { $plan.ok = $false; $plan.applied = $false; $plan.message = @{ key = 'move.err.nothing' }; return $plan }

  Initialize-SynDir $plan.toPath | Out-Null
  $done = New-Object System.Collections.Generic.List[object]
  $errors = New-Object System.Collections.Generic.List[string]
  foreach ($it in $plan.items) {
    if ($it.action -eq 'skip') { continue }
    try {
      if ($it.action -eq 'merge') { Initialize-SynDir (Split-Path -Parent $it.dst) | Out-Null }
      Move-Item -LiteralPath $it.src -Destination $it.dst -ErrorAction Stop
      $done.Add([ordered]@{ src = $it.src; dst = $it.dst; name = $it.name })
    } catch {
      $errors.Add($it.name + ': ' + $_.Exception.Message)
    }
  }
  $manifest = [ordered]@{
    at = (Get-SynNowIso); computer = $env:COMPUTERNAME; root = $plan.root
    from = $plan.from; to = $plan.to; toCode = $plan.toCode
    items = $done.ToArray(); errors = $errors.ToArray(); undoneAt = ''
  }
  $name = '{0}-move.json' -f (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
  $mpath = Join-Path (Get-SynSubDir 'backups') $name
  Write-SynJson $mpath $manifest
  Write-SynLog 'actions.log' ("move {0} -> {1}: moved {2}, errors {3}, manifest {4}" -f $plan.from, $plan.to, $done.Count, $errors.Count, $name)
  $plan.applied = $true
  $plan.moved = $done.Count
  $plan.errors = $errors.ToArray()
  $plan.manifest = $name
  $plan.message = @{ key = 'move.applied'; vars = @{ n = $done.Count } }
  if ($errors.Count -gt 0) { $plan.ok = $false; $plan.message = @{ key = 'move.appliedErrors'; vars = @{ n = $done.Count; e = $errors.Count } } }
  return $plan
}

function Get-SynMoveHistory {
  $dir = Join-Path (Get-SynHome) 'backups'
  $list = New-Object System.Collections.Generic.List[object]
  if (Test-Path -LiteralPath $dir) {
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*-move.json' -File | Sort-Object Name -Descending)) {
      try {
        $m = Read-SynJson $f.FullName
        $list.Add([ordered]@{ manifest = $f.Name; at = [string]$m.at; from = [string]$m.from; to = [string]$m.to; count = @($m.items).Count; undoneAt = [string]$m.undoneAt })
      } catch { }
    }
  }
  return [ordered]@{ ok = $true; moves = $list.ToArray() }
}

function Undo-SynMove([string]$manifest) {
  if ($manifest -notmatch '^\d{8}-\d{6}-\d{3}-move\.json$') { return [ordered]@{ ok = $false; message = @{ key = 'move.err.noManifest' } } }
  $path = Join-Path (Join-Path (Get-SynHome) 'backups') $manifest
  if (-not (Test-Path -LiteralPath $path)) { return [ordered]@{ ok = $false; message = @{ key = 'move.err.noManifest' } } }
  if (Test-SynMoveBlocked) { return [ordered]@{ ok = $false; message = @{ key = 'move.err.claudeRunning' } } }
  $m = Read-SynJson $path
  if ([string]$m.undoneAt) { return [ordered]@{ ok = $false; message = @{ key = 'move.err.alreadyUndone' } } }
  $back = 0
  $errors = New-Object System.Collections.Generic.List[string]
  foreach ($it in @($m.items)) {
    if (-not $it) { continue }
    $src = [string]$it.src; $dst = [string]$it.dst
    if (-not (Test-Path -LiteralPath $dst)) { $errors.Add([string]$it.name + ': not found in the new place'); continue }
    if (Test-Path -LiteralPath $src) { $errors.Add([string]$it.name + ': the old place is not empty'); continue }
    try {
      Initialize-SynDir (Split-Path -Parent $src) | Out-Null
      Move-Item -LiteralPath $dst -Destination $src -ErrorAction Stop
      $back++
    } catch { $errors.Add([string]$it.name + ': ' + $_.Exception.Message) }
  }
  Set-SynProp $m 'undoneAt' (Get-SynNowIso)
  Set-SynProp $m 'undoErrors' $errors.ToArray()
  Write-SynJson $path $m
  Write-SynLog 'actions.log' ("undo move {0}: moved back {1}, errors {2}" -f $manifest, $back, $errors.Count)
  $ok = ($errors.Count -eq 0)
  return [ordered]@{ ok = $ok; back = $back; errors = $errors.ToArray(); message = @{ key = $(if ($ok) { 'move.undone' } else { 'move.undoneErrors' }); vars = @{ n = $back; e = $errors.Count } } }
}
