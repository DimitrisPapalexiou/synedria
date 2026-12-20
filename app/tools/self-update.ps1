# self-update.ps1 - runs from Synedria.cmd before the app starts.
# If the Synedria folder is a git clone on branch main with no local changes to tracked files,
# it takes the new version from GitHub (fast-forward only). It never blocks the start:
# a problem prints one line and the app starts with the version it has.
# Turn it off with the environment variable SYNEDRIA_NO_UPDATE=1.
$ErrorActionPreference = 'Continue'
try {
  if ($env:SYNEDRIA_NO_UPDATE -eq '1') { return }
  $synRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
  if (-not (Test-Path -LiteralPath (Join-Path $synRoot '.git'))) { return }
  $gitCmd = Get-Command git.exe -ErrorAction SilentlyContinue
  if (-not $gitCmd) { return }
  # No password window and no question in the console: fail instead.
  $env:GIT_TERMINAL_PROMPT = '0'
  $env:GCM_INTERACTIVE = 'never'
  $branch = (& git.exe -C $synRoot rev-parse --abbrev-ref HEAD 2>$null | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $branch -ne 'main') { return }
  $changed = (& git.exe -C $synRoot status --porcelain --untracked-files=no 2>$null | Out-String).Trim()
  if ($LASTEXITCODE -ne 0) { return }
  if ($changed) { Write-Host 'Synedria: local changes in this folder, no update.'; return }
  $before = (& git.exe -C $synRoot rev-parse --short HEAD 2>$null | Out-String).Trim()
  # A stalled network must not hold the start: give up when less than 1 KB/s arrives for 10 s.
  & git.exe -C $synRoot -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=10 pull --ff-only -q 2>$null | Out-Null
  $pullCode = $LASTEXITCODE
  $after = (& git.exe -C $synRoot rev-parse --short HEAD 2>$null | Out-String).Trim()
  if ($pullCode -ne 0) { Write-Host ('Synedria: no update now (no network or GitHub did not answer). Version ' + $after + '.'); return }
  if ($before -ne $after) { Write-Host ('Synedria: updated ' + $before + ' -> ' + $after + '.') }
  else { Write-Host ('Synedria: up to date (' + $after + ').') }
} catch {
  Write-Host 'Synedria: the update check failed; starting the version this folder has.'
}
