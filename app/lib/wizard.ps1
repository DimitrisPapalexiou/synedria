# wizard.ps1 - data for the first-run setup wizard of the web UI.
# Read-only, except Test-SynPresenceFolder, which creates the chosen folder (if missing),
# writes and removes one small test file, and saves the path in the Synedria config.
# ASCII only. Target: Windows PowerShell 5.1.

# Child folder of a Google Drive letter that holds "My Drive". The names are localized
# (Greek: "To Drive mou"), so we skip the known "shared" / "other computers" folders and
# prefer a name that means "my". Greek letters are written as \u escapes (this file must stay ASCII).
function Get-SynGoogleDriveRoot([string]$letter) {
  $root = $letter + ':\'
  if (-not (Test-Path -LiteralPath $root)) { return '' }
  $my = Join-Path $root 'My Drive'
  if (Test-Path -LiteralPath $my) { return $my }
  $skip = '(?i)^[\.\$]|shared|other|partag|compartid|otros|autres|\u039a\u03bf\u03b9\u03bd|\u0386\u03bb\u03bb'
  $prefer = '(?i)my drive|mon drive|mi unidad|\u03bc\u03bf\u03c5$'
  $dirs = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch $skip })
  $best = @($dirs | Where-Object { $_.Name -match $prefer } | Select-Object -First 1)
  if ($best.Count -gt 0) { return $best[0].FullName }
  if ($dirs.Count -gt 0) { return $dirs[0].FullName }
  return ''
}

# Dropbox writes its folder path in info.json.
function Get-SynDropboxRoot {
  foreach ($base in @($env:APPDATA, $env:LOCALAPPDATA)) {
    if (-not $base) { continue }
    $info = Join-Path $base 'Dropbox\info.json'
    if (-not (Test-Path -LiteralPath $info)) { continue }
    try {
      $o = Read-SynJson $info
      foreach ($k in 'personal', 'business') {
        $p = [string](Get-SynProp (Get-SynProp $o $k $null) 'path' '')
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
      }
    } catch { }
  }
  $d = Join-Path $env:USERPROFILE 'Dropbox'
  if (Test-Path -LiteralPath $d) { return $d }
  return ''
}

$script:SynPresenceLeaf = '_synedria-presence'

# What a presence folder holds. Records are removed when a session ends, so a folder in use can hold
# no record at this moment: the project subfolders (they stay) count too. Read-only, bounded.
#   records = number of record files; projects = number of project subfolders;
#   newest  = the newest time among the record files and the project subfolders.
function Get-SynPresenceFolderInfo([string]$path) {
  $n = 0
  $newest = [DateTime]::MinValue
  $subs = @()
  try { $subs = @([System.IO.Directory]::GetDirectories($path)) } catch { $subs = @() }
  $subs = @($subs | Select-Object -First 200)
  foreach ($d in $subs) {
    try { $w = [System.IO.Directory]::GetLastWriteTimeUtc($d); if ($w -gt $newest) { $newest = $w } } catch { }
    $files = @()
    try { $files = @([System.IO.Directory]::GetFiles($d, '*.json')) } catch { $files = @() }
    foreach ($f in @($files | Select-Object -First 200)) {
      $n++
      try { $w = [System.IO.File]::GetLastWriteTimeUtc($f); if ($w -gt $newest) { $newest = $w } } catch { }
    }
  }
  return [ordered]@{ path = $path; records = $n; projects = $subs.Count; newest = $newest }
}

# Existing "_synedria-presence" folders under a cloud root, so that a second computer joins the folder
# the first one already uses instead of creating a new one next to it.
# Read-only. Bounded: the folder may be at most $maxDepth levels below the root, at most $maxDirs
# folders are listed and at most $maxMs milliseconds are spent (measured on a real pCloud drive with
# 42 top folders: a folder 4 levels down was reached after about 1900 listed folders, 1.4 s).
# When the limits end the search, the setup works as before (the person can still type the folder).
function Find-SynPresenceFolders([string]$root, [int]$maxDepth = 4, [int]$maxDirs = 4000, [int]$maxMs = 3000) {
  $found = New-Object System.Collections.Generic.List[object]
  if (-not $root -or -not [System.IO.Directory]::Exists($root)) { return , $found.ToArray() }
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $queue = New-Object System.Collections.Generic.Queue[object]
  $queue.Enqueue([pscustomobject]@{ dir = $root; depth = 0 })
  $listed = 0
  while ($queue.Count -gt 0) {
    if ($listed -ge $maxDirs -or $sw.ElapsedMilliseconds -ge $maxMs) { break }
    $item = $queue.Dequeue()
    $subs = @()
    try { $subs = @([System.IO.Directory]::GetDirectories($item.dir)) } catch { $subs = @() }
    $listed++
    foreach ($s in $subs) {
      $n = [System.IO.Path]::GetFileName($s)
      if ($n -ieq $script:SynPresenceLeaf) { $found.Add((Get-SynPresenceFolderInfo $s)); continue }
      if (($item.depth + 1) -ge $maxDepth) { continue }
      if ($n -match '^[\.\$]' -or $n -match '(?i)^(node_modules|System Volume Information)$') { continue }
      $queue.Enqueue([pscustomobject]@{ dir = $s; depth = ($item.depth + 1) })
    }
  }
  return , $found.ToArray()
}

# The known cloud roots of this computer: @{ id; root; hint }. root is '' when the program is not there.
function Get-SynCloudRoots {
  $roots = New-Object System.Collections.Generic.List[object]
  $roots.Add(@{ id = 'pcloud'; root = 'P:\'; hint = 'P:\' })
  $od = [string]$env:OneDrive
  $roots.Add(@{ id = 'onedrive'; root = $od; hint = (Join-Path $env:USERPROFILE 'OneDrive') })
  $odc = [string]$env:OneDriveCommercial
  if ($odc -and $odc -ne $od) { $roots.Add(@{ id = 'onedriveWork'; root = $odc; hint = $odc }) }
  $roots.Add(@{ id = 'dropbox'; root = (Get-SynDropboxRoot); hint = (Join-Path $env:USERPROFILE 'Dropbox') })
  $roots.Add(@{ id = 'gdrive'; root = (Get-SynGoogleDriveRoot 'G'); hint = 'G:\' })
  return , $roots.ToArray()
}

# Cloud folders that every computer of the user can see. Read-only, nothing is written.
# For each root the proposed folder is, in this order:
#   1. an existing "_synedria-presence" folder that is in use (it holds records or project subfolders;
#      the newest one wins),
#   2. an existing empty "_synedria-presence" folder (directly under the root first),
#   3. "<root>\_synedria-presence" (does not exist yet; the setup says "will be created").
# All roots together get at most $TotalMs milliseconds. -Roots is for the tests.
function Get-SynFolderCandidates {
  param([object[]]$Roots = $null, [int]$TotalMs = 6000)
  if ($null -eq $Roots) { $Roots = Get-SynCloudRoots }
  $list = New-Object System.Collections.Generic.List[object]
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  foreach ($r in $Roots) {
    $root = [string]$r.root
    $exists = [bool]($root -and (Test-Path -LiteralPath $root))
    $path = ''
    $pathExists = $false
    $inUse = $false
    if ($exists) {
      $path = Join-Path $root $script:SynPresenceLeaf
      $pathExists = Test-Path -LiteralPath $path
      $left = [int][Math]::Max(200, [Math]::Min(3000, $TotalMs - $sw.ElapsedMilliseconds))
      $found = Find-SynPresenceFolders $root 4 4000 $left
      $used = @($found | Where-Object { $_.records -gt 0 -or $_.projects -gt 0 } | Sort-Object { $_.newest } -Descending)
      if ($used.Count -gt 0) { $path = [string]$used[0].path; $pathExists = $true; $inUse = $true }
      elseif (-not $pathExists -and $found.Count -gt 0) { $path = [string]$found[0].path; $pathExists = $true }
    }
    $shown = $root
    if (-not $shown) { $shown = [string]$r.hint }
    $list.Add([ordered]@{ id = [string]$r.id; root = $shown; exists = $exists; path = $path; pathExists = $pathExists; inUse = $inUse })
  }
  return , $list.ToArray()
}

# The candidate the setup marks first: a folder that is already in use, then a folder that exists,
# then the first cloud drive that is there. '' when no cloud drive was found.
function Get-SynSuggestedCandidate($cands) {
  foreach ($c in $cands) { if ($c.exists -and $c.inUse) { return $c } }
  foreach ($c in $cands) { if ($c.exists -and $c.pathExists) { return $c } }
  foreach ($c in $cands) { if ($c.exists) { return $c } }
  return $null
}

function Get-SynWizardInfo {
  $cfg = Get-SynConfig
  # Only a folder written in config.json counts as chosen. Save-SynConfig never writes the automatic
  # default, so a save of another value (the language, the name) does not make the folder "chosen".
  $folderSet = [bool](Get-SynStoredPresenceDir)

  $gitName = (Invoke-SynExe 'git' @('config', '--global', '--get', 'user.name')).text.Trim()
  $name = ([string]$cfg.personName).Trim()
  $nameSource = 'config'
  if (-not $name -and $gitName) { $name = $gitName; $nameSource = 'git' }
  if (-not $name) { $name = [string]$env:USERNAME; $nameSource = 'windows' }

  $cands = Get-SynFolderCandidates
  $suggested = ''
  $suggestedId = ''
  $best = Get-SynSuggestedCandidate $cands
  if ($best) { $suggested = [string]$best.path; $suggestedId = [string]$best.id }
  if ($folderSet) { $suggested = [string]$cfg.presenceDir; $suggestedId = '' }

  $pd = [string]$cfg.presenceDir
  return [ordered]@{
    ok             = $true
    computer       = $env:COMPUTERNAME
    config         = $cfg
    name           = $name
    nameSource     = $nameSource
    gitName        = $gitName
    folders        = $cands
    folderSet      = $folderSet
    suggestedFolder = $suggested
    suggestedFolderId = $suggestedId
    presenceDir    = [ordered]@{ path = $pd; exists = [bool]($pd -and (Test-Path -LiteralPath $pd)) }
    hooks          = (Get-SynPresenceHookState)
    sleep          = (Get-SynSleepState)
    remoteControl  = (Get-SynRemoteControlState)
    shortcut       = (Test-Path -LiteralPath (Get-SynShortcutPath))
    synHome        = (Get-SynHome)
    backups        = (Join-Path (Get-SynHome) 'backups')
  }
}

# Normalised absolute path, or '' when the text is not a usable folder path.
function ConvertTo-SynFolderPath([string]$text) {
  $p = ([string]$text).Trim().Trim('"').Trim()
  if (-not $p) { return '' }
  $p = $p.Replace('/', '\')
  if ($p.Length -gt 240) { return '' }
  if ($p -notmatch '^[A-Za-z]:\\' -and $p -notmatch '^\\\\[^\\]+\\[^\\]+') { return '' }
  if ($p.IndexOfAny([char[]]'*?"<>|') -ge 0) { return '' }
  if ($p.Substring(2).Contains(':')) { return '' }
  if ($p -match '\\\.\.?(\\|$)') { return '' }
  $p = $p.TrimEnd('\')
  if ($p -match '^[A-Za-z]:$') { $p = $p + '\' }
  return $p
}

# Creates the folder if missing, writes and removes one test file, and saves it as presenceDir.
function Test-SynPresenceFolder([string]$path, [bool]$save) {
  if ($save -and (Test-SynConfigBroken)) { return [ordered]@{ ok = $false; path = $path; message = (Get-SynConfigBrokenMessage) } }
  $p = ConvertTo-SynFolderPath $path
  if (-not $p) { return [ordered]@{ ok = $false; path = $path; message = @{ key = 'wizard.folder.err.invalid' } } }
  $root = [System.IO.Path]::GetPathRoot($p)
  if (-not $root -or -not (Test-Path -LiteralPath $root)) {
    return [ordered]@{ ok = $false; path = $p; message = @{ key = 'wizard.folder.err.noDrive'; vars = @{ root = [string]$root } } }
  }
  $existed = Test-Path -LiteralPath $p -PathType Container
  try { Initialize-SynDir $p | Out-Null }
  catch { return [ordered]@{ ok = $false; path = $p; message = @{ key = 'wizard.folder.err.create'; vars = @{ path = $p; error = $_.Exception.Message } } } }

  $test = Join-Path $p ('.synedria-write-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.tmp')
  $readBack = ''
  try {
    [System.IO.File]::WriteAllText($test, 'synedria', $script:Utf8NoBom)
    $readBack = [System.IO.File]::ReadAllText($test)
  } catch {
    return [ordered]@{ ok = $false; path = $p; created = (-not $existed); message = @{ key = 'wizard.folder.err.write'; vars = @{ path = $p; error = $_.Exception.Message } } }
  } finally {
    # Our own test file of a moment ago (never a user file).
    try { if ([System.IO.File]::Exists($test)) { [System.IO.File]::Delete($test) } } catch { }
  }
  if ($readBack -ne 'synedria') {
    return [ordered]@{ ok = $false; path = $p; created = (-not $existed); message = @{ key = 'wizard.folder.err.write'; vars = @{ path = $p; error = 'read back failed' } } }
  }
  if ($save) {
    $cfg = Get-SynConfig
    $cfg.presenceDir = $p
    # The person chose this folder in the setup: it is written also when it is the default folder.
    Save-SynConfig $cfg -FolderChosen
  }
  Write-SynLog 'actions.log' ("wizard folder test ok; path=$p; created=" + (-not $existed) + "; saved=$save")
  $key = 'wizard.folder.ok'
  if (-not $existed) { $key = 'wizard.folder.okCreated' }
  $res = [ordered]@{ ok = $true; path = $p; created = (-not $existed); saved = $save; message = @{ key = $key; vars = @{ path = $p } } }
  # The folder of this computer only: it works, but no other computer sees it. The setup shows this.
  if (Test-SynDefaultPresenceDir $p) { $res.warning = @{ key = 'presence.warn.localFolder'; vars = @{ path = $p } } }
  return $res
}
