# presence.ps1 - install/uninstall the presence hooks and read the presence folder.
# ASCII only. Target: Windows PowerShell 5.1.

$script:HookEvents = @('SessionStart', 'UserPromptSubmit', 'Stop', 'SessionEnd')
# Our hook is recognised by the file name of the installed copy.
$script:HookMarkerRx = '(?i)synedria-presence\.ps1'
$script:RepoHookFile = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'hooks\presence.ps1'

# Reuse the project id functions of the hook itself (one source of truth).
# The hook does not run its main block when dot-sourced.
$script:__eap = $ErrorActionPreference
. $script:RepoHookFile
$ErrorActionPreference = $script:__eap

function Get-SynHookScriptPath { return (Join-Path (Get-SynHome) 'hooks\synedria-presence.ps1') }

# Forward slashes: the same command works in Git Bash and in PowerShell (Claude Code uses Git Bash on Windows when present).
function Get-SynHookCommand {
  $p = (Get-SynHookScriptPath).Replace('\', '/')
  return ('powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $p + '"')
}

function Copy-SynHookFiles([string]$RepoDir, [switch]$LocalesOnly) {
  $home2 = Initialize-SynDir (Get-SynHome)
  $locDst = Initialize-SynDir (Join-Path $home2 'locales')
  foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $RepoDir 'locales') -Filter '*.json' -File)) {
    Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $locDst $f.Name) -Force
  }
  if ($LocalesOnly) { return }
  Initialize-SynDir (Join-Path $home2 'hooks') | Out-Null
  Copy-Item -LiteralPath (Join-Path $RepoDir 'hooks\presence.ps1') -Destination (Get-SynHookScriptPath) -Force
}

function Test-SynOurHook($h) {
  $cmd = [string](Get-SynProp $h 'command' '')
  return ($cmd -match $script:HookMarkerRx)
}

# Returns the list of groups of one event without our hooks (other hooks stay exactly as they were).
function Remove-SynOurHooks($groups) {
  $keep = New-Object System.Collections.Generic.List[object]
  foreach ($g in @($groups)) {
    if ($null -eq $g) { continue }
    $hooks = @(Get-SynProp $g 'hooks' @())
    $ours = @($hooks | Where-Object { Test-SynOurHook $_ })
    if ($ours.Count -eq 0) { $keep.Add($g); continue }
    $rest = @($hooks | Where-Object { -not (Test-SynOurHook $_) })
    if ($rest.Count -gt 0) {
      Set-SynProp $g 'hooks' $rest
      $keep.Add($g)
    }
  }
  return , $keep.ToArray()
}

# Why settings.json cannot be read, in one word (the kind of the error). Never the text of the error: the JSON reader
# of Windows PowerShell 5.1 puts the contents of the file in it, and settings.json can hold keys and tokens.
function Get-SynErrorName($err) { return $err.Exception.GetBaseException().GetType().Name }

function Read-SynClaudeSettings {
  $path = Get-ClaudeSettingsPath
  $r = [ordered]@{ path = $path; exists = (Test-Path -LiteralPath $path); obj = $null; error = '' }
  if (-not $r.exists) { $r.obj = [pscustomobject]@{}; return $r }
  try {
    $o = Read-SynJson $path
    if ($null -eq $o) { $o = [pscustomobject]@{} }
    if (-not ($o -is [System.Management.Automation.PSCustomObject])) { throw 'settings.json is not a JSON object' }
    $r.obj = $o
  } catch { $r.error = Get-SynErrorName $_ }
  return $r
}

# Writes settings.json and checks that it reads back as JSON. Restores the backup if not.
function Write-SynClaudeSettings([string]$path, $obj, [string]$backup) {
  $text = (ConvertTo-SynJson $obj) + "`n"
  Write-SynText $path $text
  try { $null = ConvertFrom-Json -InputObject (Read-SynText $path) }
  catch {
    if ($backup) { Copy-Item -LiteralPath $backup -Destination $path -Force }
    throw "settings.json did not validate after writing; the backup was restored. ($(Get-SynErrorName $_))"
  }
}

function Get-SynPresenceHookState {
  $s = Read-SynClaudeSettings
  $r = [ordered]@{ installed = $false; partial = $false; events = [ordered]@{}; settingsPath = $s.path; settingsValid = (-not $s.error); scriptPresent = (Test-Path -LiteralPath (Get-SynHookScriptPath)); scriptCurrent = $false; otherHooks = 0 }
  $n = 0
  foreach ($ev in $script:HookEvents) { $r.events[$ev] = $false }
  if (-not $s.error) {
    $hooks = Get-SynProp $s.obj 'hooks' $null
    if ($hooks) {
      foreach ($p in $hooks.PSObject.Properties) {
        foreach ($g in @($p.Value)) {
          foreach ($h in @(Get-SynProp $g 'hooks' @())) {
            if (Test-SynOurHook $h) {
              if ($r.events.Contains($p.Name)) { $r.events[$p.Name] = $true }
            } else { $r.otherHooks++ }
          }
        }
      }
    }
  }
  foreach ($ev in $script:HookEvents) { if ($r.events[$ev]) { $n++ } }
  $r.installed = ($n -eq $script:HookEvents.Count)
  $r.partial = ($n -gt 0 -and $n -lt $script:HookEvents.Count)
  if ($r.scriptPresent -and (Test-Path -LiteralPath $script:RepoHookFile)) {
    $a = (Get-FileHash -LiteralPath (Get-SynHookScriptPath) -Algorithm SHA256).Hash
    $b = (Get-FileHash -LiteralPath $script:RepoHookFile -Algorithm SHA256).Hash
    $r.scriptCurrent = ($a -eq $b)
  }
  return $r
}

function Install-SynPresenceHooks([string]$RepoDir) {
  # The hook reads config.json: with a file that cannot be read it would not know the folder or the name.
  if (Test-SynConfigBroken) { return [ordered]@{ ok = $false; message = (Get-SynConfigBrokenMessage) } }
  $s = Read-SynClaudeSettings
  if ($s.error) { return [ordered]@{ ok = $false; message = @{ key = 'presence.err.invalidSettings'; vars = @{ error = $s.error } } } }

  # 1. config: make the presence folder and the person name explicit, so the hook does not guess.
  $cfg = Get-SynConfig
  if (-not $cfg.personName) {
    $g = (Invoke-SynExe 'git' @('config', '--global', '--get', 'user.name')).text.Trim()
    if ($g) { $cfg.personName = $g } else { $cfg.personName = $env:USERNAME }
  }
  $pd = [string]$cfg.presenceDir
  # No folder chosen: the hook works with the folder of this computer only. It is not written in the
  # config as a choice (see Save-SynConfig), and the result carries a warning: the installation looks
  # complete, but no other computer will ever be seen.
  $localOnly = [bool]((Test-SynDefaultPresenceDir $pd) -and -not (Get-SynStoredPresenceDir))
  try { Initialize-SynDir $pd | Out-Null }
  catch { return [ordered]@{ ok = $false; message = @{ key = 'presence.err.presenceDir'; vars = @{ path = $pd } } } }
  Save-SynConfig $cfg

  # 2. hook script and locales into %LOCALAPPDATA%\Synedria
  Copy-SynHookFiles -RepoDir $RepoDir

  # 3. settings.json: backup, merge, write, validate
  $backup = ''
  if ($s.exists) { $backup = Backup-SynFile $s.path 'settings-before-presence-install' }
  $obj = $s.obj
  $hooks = Get-SynProp $obj 'hooks' $null
  if ($null -eq $hooks -or -not ($hooks -is [System.Management.Automation.PSCustomObject])) {
    $hooks = [pscustomobject]@{}
    Set-SynProp $obj 'hooks' $hooks
  }
  $cmd = Get-SynHookCommand
  foreach ($ev in $script:HookEvents) {
    $groups = Remove-SynOurHooks (Get-SynProp $hooks $ev @())
    # SessionStart waits (so the warning is shown before you start).
    # UserPromptSubmit and Stop run in the background: no delay on each prompt. Their output reaches Claude on the next turn.
    # SessionEnd: a 5 s timeout raises the 1.5 s budget so the record can be removed.
    $h = [ordered]@{ type = 'command'; command = $cmd; timeout = 10 }
    if ($ev -eq 'UserPromptSubmit' -or $ev -eq 'Stop') { $h.async = $true }
    if ($ev -eq 'SessionEnd') { $h.timeout = 5 }
    $groups = @($groups) + @([pscustomobject]@{ hooks = @([pscustomobject]$h) })
    Set-SynProp $hooks $ev $groups
  }
  Write-SynClaudeSettings $s.path $obj $backup
  Write-SynLog 'actions.log' ('presence install; settings=' + $s.path + '; backup=' + $backup)
  $res = [ordered]@{ ok = $true; backup = $backup; settingsPath = $s.path; command = $cmd; message = @{ key = 'presence.installedOk' }; state = (Get-SynPresenceHookState) }
  if ($localOnly) { $res.warning = @{ key = 'presence.warn.localFolder'; vars = @{ path = $pd } } }
  return $res
}

function Uninstall-SynPresenceHooks {
  $s = Read-SynClaudeSettings
  if ($s.error) { return [ordered]@{ ok = $false; message = @{ key = 'presence.err.invalidSettings'; vars = @{ error = $s.error } } } }
  if (-not $s.exists) { return [ordered]@{ ok = $true; backup = ''; message = @{ key = 'presence.uninstalledOk' }; state = (Get-SynPresenceHookState) } }
  $backup = Backup-SynFile $s.path 'settings-before-presence-uninstall'
  $obj = $s.obj
  $hooks = Get-SynProp $obj 'hooks' $null
  if ($hooks -and $hooks -is [System.Management.Automation.PSCustomObject]) {
    foreach ($ev in @($hooks.PSObject.Properties | ForEach-Object { $_.Name })) {
      $groups = Remove-SynOurHooks (Get-SynProp $hooks $ev @())
      if (@($groups).Count -eq 0) { Remove-SynProp $hooks $ev } else { Set-SynProp $hooks $ev $groups }
    }
    if (@($hooks.PSObject.Properties).Count -eq 0) { Remove-SynProp $obj 'hooks' }
  }
  Write-SynClaudeSettings $s.path $obj $backup
  Write-SynLog 'actions.log' ('presence uninstall; settings=' + $s.path + '; backup=' + $backup)
  return [ordered]@{ ok = $true; backup = $backup; settingsPath = $s.path; message = @{ key = 'presence.uninstalledOk' }; state = (Get-SynPresenceHookState) }
}

# Git repositories directly under the code folder, and how presence identifies each one.
function Get-SynLocalRepos([string]$codeRoot) {
  $list = New-Object System.Collections.Generic.List[object]
  if (-not $codeRoot -or -not (Test-Path -LiteralPath $codeRoot)) { return , $list.ToArray() }
  foreach ($d in @(Get-ChildItem -LiteralPath $codeRoot -Directory -ErrorAction SilentlyContinue)) {
    if (-not (Test-Path -LiteralPath (Join-Path $d.FullName '.git'))) { continue }
    # Same functions as the hook (dot-sourced from hooks\presence.ps1).
    $dirs = Get-GitDirs $d.FullName
    $id = ''; $source = 'none'; $u = ''
    if ($dirs) {
      $id = Get-ProjectIdFor $d.FullName $dirs.commonDir
      if ($id.StartsWith('p-')) { $source = 'project.json' }
      elseif ($id) {
        $source = 'remote'
        $u = Get-NormalizedRemote (Get-GitConfigValue (Join-Path $dirs.commonDir 'config') '^\[remote\s+"origin"\]$' 'url')
      }
    }
    $list.Add([ordered]@{ name = $d.Name; path = $d.FullName; projectId = $id; source = $source; remote = $u })
  }
  return , $list.ToArray()
}

function Get-SynPresence {
  $cfg = Get-SynConfig
  $pd = [string]$cfg.presenceDir
  $now = [DateTime]::UtcNow
  $ignoreMin = [double]$cfg.ignoreHours * 60
  $freshMin = [double]$cfg.freshMinutes
  $recentMin = [double]$cfg.recentHours * 60
  $me = ([string]$cfg.personName).Trim()
  if (-not $me) {
    $me = (Invoke-SynExe 'git' @('config', '--global', '--get', 'user.name')).text.Trim()
    if (-not $me) { $me = $env:USERNAME }
  }
  # Same rule as the hook (functions dot-sourced from hooks\presence.ps1): the same personId, or the same name.
  # The id comes from the e-mail git uses in each project and from the project id, so it is worked out
  # per project. A project that is not on this computer gets the id of the global git e-mail.
  $explicitId = [string]$cfg.personId
  $repos = Get-SynLocalRepos ([string]$cfg.codeRoot)
  $repoById = @{}
  $gitDirsByProject = @{}
  foreach ($r in $repos) {
    if (-not $r.projectId) { continue }
    $repoById[$r.projectId] = $r.name
    $gd = Get-GitDirs ([string]$r.path)
    if ($gd) { $gitDirsByProject[$r.projectId] = $gd }
  }
  # Which id is in use (for the Presence page): 'config' = typed by the person, 'git' = from the git e-mail,
  # 'none' = git gives no usable e-mail (then only the names are compared).
  $idSource = 'none'
  if (Test-PersonIdText $explicitId) { $idSource = 'config' }
  elseif (Get-PersonId '' '' 'x' '') { $idSource = 'git' }
  $myKey = ConvertTo-PersonKey $me
  $sameAs = New-Object System.Collections.Generic.List[string]

  $projects = New-Object System.Collections.Generic.List[object]
  $dirExists = Test-Path -LiteralPath $pd
  if ($dirExists) {
    foreach ($d in @(Get-ChildItem -LiteralPath $pd -Directory -ErrorAction SilentlyContinue)) {
      $recs = New-Object System.Collections.Generic.List[object]
      $pname = ''
      $gd = $gitDirsByProject[$d.Name]
      if ($gd) { $mine = Get-PersonId $explicitId ([string]$gd.commonDir) $d.Name ([string]$gd.gitDir) }
      else { $mine = Get-PersonId $explicitId '' $d.Name '' }
      if ($mine -and $idSource -eq 'none') { $idSource = 'git' }
      foreach ($f in @(Get-ChildItem -LiteralPath $d.FullName -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        $o = $null
        try { $o = Read-SynJson $f.FullName } catch { continue }
        if (-not $o) { continue }
        $seenStr = [string](Get-SynProp $o 'lastSeen' '')
        $seen = $null
        try { $seen = ([DateTimeOffset]::Parse($seenStr, $script:Inv)).UtcDateTime } catch { continue }
        $age = [Math]::Max(0, ($now - $seen).TotalMinutes)
        if ($age -gt $ignoreMin) { continue }
        $statusName = 'old'
        if ($age -le $freshMin) { $statusName = 'fresh' } elseif ($age -le $recentMin) { $statusName = 'recent' }
        $rHost = [string](Get-SynProp $o 'host' '')
        $rName = [string](Get-SynProp $o 'name' '')
        if (-not $pname) { $pname = [string](Get-SynProp $o 'project' '') }
        $rId = [string](Get-SynProp $o 'personId' '')
        $isMe = Test-SamePerson $mine $me $rId $rName
        # Counted as me only because of the id, under another name: the page says so (two people who
        # share one e-mail address must be able to see it and separate themselves).
        if ($isMe -and $rName.Trim() -and (ConvertTo-PersonKey $rName) -ne $myKey -and -not $sameAs.Contains($rName.Trim())) { $sameAs.Add($rName.Trim()) }
        $recs.Add([ordered]@{
            name      = $rName
            host      = $rHost
            sessionId = [string](Get-SynProp $o 'sessionId' '')
            branch    = [string](Get-SynProp $o 'branch' '')
            startedAt = [string](Get-SynProp $o 'startedAt' '')
            lastSeen  = $seenStr
            ageMin    = [int][Math]::Floor($age)
            status    = $statusName
            thisPc    = ($rHost -eq $env:COMPUTERNAME)
            me        = $isMe
          })
      }
      if ($recs.Count -eq 0) { continue }
      $local = $repoById[$d.Name]
      if ($local) { $pname = $local }
      $projects.Add([ordered]@{ projectId = $d.Name; project = $pname; records = @($recs | Sort-Object { $_.ageMin }) })
    }
  }
  return [ordered]@{
    ok          = $true
    config      = $cfg
    me          = [ordered]@{ name = $me; host = $env:COMPUTERNAME }
    person      = [ordered]@{ idSource = $idSource; idInvalid = [bool]($explicitId.Trim() -and -not (Test-PersonIdText $explicitId)); sameAs = @($sameAs.ToArray()) }
    presenceDir = [ordered]@{ path = $pd; exists = $dirExists }
    hooks       = (Get-SynPresenceHookState)
    hookCommand = (Get-SynHookCommand)
    projects    = @($projects | Sort-Object { $_.project })
    repos       = $repos
  }
}
