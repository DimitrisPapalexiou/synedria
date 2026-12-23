# status.ps1 - read-only facts about this computer for the Status tab.
# ASCII only. Target: Windows PowerShell 5.1.

function Get-SynOsName {
  try {
    $k = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
    $name = [string]$k.ProductName
    $build = 0
    [void][int]::TryParse([string]$k.CurrentBuild, [ref]$build)
    # The registry still says "Windows 10" on Windows 11.
    if ($build -ge 22000) { $name = $name -replace 'Windows 10', 'Windows 11' }
    $disp = [string]$k.DisplayVersion
    if ($disp) { $name = "$name $disp" }
    return "$name (build $build)"
  } catch { return [string][Environment]::OSVersion.VersionString }
}

# Folders where Claude Desktop keeps its data (they differ by install type).
# SYNEDRIA_DESKTOP_DIR overrides them (tests use a fake folder; a missing folder means "no Claude Desktop").
function Get-SynDesktopDataDirs {
  if ($env:SYNEDRIA_DESKTOP_DIR) {
    if (Test-Path -LiteralPath $env:SYNEDRIA_DESKTOP_DIR -PathType Container) { return , @([string]$env:SYNEDRIA_DESKTOP_DIR) }
    return @()
  }
  $cands = New-Object System.Collections.Generic.List[string]
  foreach ($pattern in @(
      (Join-Path $env:LOCALAPPDATA 'Claude-Data\claude_*'),
      (Join-Path $env:LOCALAPPDATA 'Packages\Claude_*\LocalCache\Roaming\Claude'))) {
    foreach ($d in @(Get-Item -Path $pattern -ErrorAction SilentlyContinue)) { if ($d.PSIsContainer) { $cands.Add($d.FullName) } }
  }
  $cands.Add((Join-Path $env:APPDATA 'Claude'))
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($c in $cands) {
    if ((Test-Path -LiteralPath (Join-Path $c 'claude-code-sessions')) -or (Test-Path -LiteralPath (Join-Path $c 'claude_desktop_config.json'))) {
      if (-not $out.Contains($c)) { $out.Add($c) }
    }
  }
  # An empty list must come out as nothing (", @()" would come out as one empty item).
  if ($out.Count -eq 0) { return @() }
  return , $out.ToArray()
}

# Claude Code executable: on PATH, native installer, or the copy inside Claude Desktop.
function Find-SynClaudeCode {
  $r = [ordered]@{ found = $false; onPath = $false; path = ''; version = ''; source = '' }
  $cmd = Get-Command claude -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) {
    $r.found = $true; $r.onPath = $true; $r.path = [string]$cmd.Source; $r.source = 'path'
    $v = Invoke-SynExe $cmd.Source @('--version')
    if ($v.text -match '(\d+\.\d+\.\d+)') { $r.version = $Matches[1] }
    return $r
  }
  $native = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
  if (Test-Path -LiteralPath $native) {
    $r.found = $true; $r.path = $native; $r.source = 'native'
    $v = Invoke-SynExe $native @('--version')
    if ($v.text -match '(\d+\.\d+\.\d+)') { $r.version = $Matches[1] }
    return $r
  }
  # Bundled with Claude Desktop: ...\claude-code\<version>\[<hash>\]claude.exe
  $exes = New-Object System.Collections.Generic.List[object]
  foreach ($d in (Get-SynDesktopDataDirs)) {
    foreach ($pattern in @((Join-Path $d 'claude-code\*\claude.exe'), (Join-Path $d 'claude-code\*\*\claude.exe'))) {
      foreach ($f in @(Get-Item -Path $pattern -ErrorAction SilentlyContinue)) { $exes.Add($f) }
    }
  }
  if ($exes.Count -gt 0) {
    $best = $exes | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $r.found = $true; $r.path = $best.FullName; $r.source = 'desktop'
    if ($best.FullName -match 'claude-code\\(\d+\.\d+\.\d+)') { $r.version = $Matches[1] }
  }
  return $r
}

function Get-SynDesktopInfo {
  $r = [ordered]@{ installed = $false; version = ''; kind = ''; running = $false; dataDir = ''; sessionRecords = 0 }
  try {
    $pkg = Get-AppxPackage -Name 'Claude' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) { $r.installed = $true; $r.version = [string]$pkg.Version; $r.kind = 'msix' }
  } catch { }
  if (-not $r.installed) {
    $sq = Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'
    if (Test-Path -LiteralPath $sq) {
      $r.installed = $true; $r.kind = 'squirrel'
      try { $r.version = [string](Get-Item -LiteralPath $sq).VersionInfo.ProductVersion } catch { }
    }
  }
  foreach ($p in @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue)) {
    $path = ''
    try { $path = [string]$p.Path } catch { }
    if ($path -match 'WindowsApps\\Claude_|AnthropicClaude') { $r.running = $true; break }
  }
  $dirs = Get-SynDesktopDataDirs
  if ($dirs.Count -gt 0) {
    $r.dataDir = $dirs[0]
    $s = Join-Path $dirs[0] 'claude-code-sessions'
    if (Test-Path -LiteralPath $s) {
      $r.sessionRecords = @(Get-ChildItem -LiteralPath $s -Recurse -Filter 'local_*.json' -File -ErrorAction SilentlyContinue).Count
    }
  }
  return $r
}

function Get-SynGitInfo {
  $r = [ordered]@{ installed = $false; version = ''; userName = '' }
  $g = Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $g) { return $r }
  $r.installed = $true
  $v = Invoke-SynExe 'git' @('--version')
  if ($v.text -match '(\d+\.\d+\.\d+)') { $r.version = $Matches[1] }
  $r.userName = (Invoke-SynExe 'git' @('config', '--global', '--get', 'user.name')).text.Trim()
  return $r
}

function Get-SynSyncthingInfo {
  $r = [ordered]@{ installed = $false; running = $false; path = '' }
  $cmd = Get-Command syncthing -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { $r.installed = $true; $r.path = [string]$cmd.Source }
  else {
    $pf86 = ${env:ProgramFiles(x86)}
    $pats = @(
      (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\Syncthing.Syncthing_*\*\syncthing.exe'),
      (Join-Path $env:LOCALAPPDATA 'Programs\Syncthing\syncthing.exe'),
      (Join-Path $env:ProgramFiles 'Syncthing\syncthing.exe'),
      (Join-Path $env:ProgramFiles 'SyncTrayzor\syncthing.exe')
    )
    if ($pf86) { $pats += (Join-Path $pf86 'Syncthing\syncthing.exe') }
    foreach ($p in $pats) {
      $f = Get-Item -Path $p -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($f) { $r.installed = $true; $r.path = $f.FullName; break }
    }
  }
  if (Get-Process -Name 'syncthing' -ErrorAction SilentlyContinue) { $r.running = $true; $r.installed = $true }
  return $r
}

function Get-SynShortcutPath { return (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Synedria.lnk') }

# A shortcut on the Desktop that runs Synedria.cmd (creates or replaces only Synedria.lnk).
function New-SynShortcut([string]$RepoDir) {
  $lnk = Get-SynShortcutPath
  $target = Join-Path $RepoDir 'Synedria.cmd'
  if (-not (Test-Path -LiteralPath $target)) { return [ordered]@{ ok = $false; error = "not found: $target" } }
  $sh = New-Object -ComObject WScript.Shell
  $s = $sh.CreateShortcut($lnk)
  $s.TargetPath = $target
  $s.WorkingDirectory = $RepoDir
  $s.WindowStyle = 7
  $s.Description = 'Synedria - sessions in sync'
  # The Synedria logo (made by tools\make-icon.ps1). Fallback: a generic Windows icon.
  $ico = Join-Path $RepoDir 'app\web\synedria.ico'
  if (Test-Path -LiteralPath $ico) { $s.IconLocation = $ico + ',0' }
  else { $s.IconLocation = (Join-Path $env:SystemRoot 'System32\shell32.dll') + ',13' }
  $s.Save()
  Write-SynLog 'actions.log' "shortcut created: $lnk"
  return [ordered]@{ ok = $true; path = $lnk; message = @{ key = 'status.shortcutOk'; vars = @{ path = $lnk } } }
}

# With which Claude this version of Synedria was tested (app\compatibility.json). '' = not recorded.
function Get-SynCompatibility([string]$file) {
  if (-not $file) { $file = Join-Path (Split-Path -Parent $PSScriptRoot) 'compatibility.json' }
  $r = [ordered]@{ synedria = ($script:SynVersion -replace '-.*\z', ''); claudeCode = ''; claudeDesktop = '' }
  try {
    foreach ($x in @((Read-SynJson $file).versions)) {
      if ([string]$x.synedria -ne $r.synedria) { continue }
      $r.claudeCode = [string]$x.claudeCode
      $r.claudeDesktop = [string]$x.claudeDesktop
    }
  } catch { }
  return $r
}

function Get-SynStatus {
  $cfg = Get-SynConfig
  $pcloudRunning = [bool](Get-Process -Name 'pCloud' -ErrorAction SilentlyContinue)
  $status = [ordered]@{
    ok          = $true
    version     = $script:SynVersion
    computer    = $env:COMPUTERNAME
    user        = $env:USERNAME
    os          = (Get-SynOsName)
    powershell  = $PSVersionTable.PSVersion.ToString()
    synHome     = (Get-SynHome)
    claudeDir   = (Get-ClaudeDir)
    claudeCode  = (Find-SynClaudeCode)
    desktop     = (Get-SynDesktopInfo)
    compatibility = (Get-SynCompatibility)
    git         = (Get-SynGitInfo)
    syncthing   = (Get-SynSyncthingInfo)
    pcloud      = [ordered]@{ driveP = (Test-Path -LiteralPath 'P:\'); running = $pcloudRunning }
    codeRoot    = [ordered]@{ path = [string]$cfg.codeRoot; exists = (Test-Path -LiteralPath ([string]$cfg.codeRoot)) }
    shortcut    = (Test-Path -LiteralPath (Get-SynShortcutPath))
    sleep       = (Get-SynSleepState)
    remoteControl = (Get-SynRemoteControlState)
  }
  if (Get-Command Get-SynPresenceHookState -ErrorAction SilentlyContinue) {
    $status.presenceHooks = Get-SynPresenceHookState
  }
  return $status
}
