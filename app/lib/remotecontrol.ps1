# remotecontrol.ps1 - the "remoteControlAtStartup" key of ~/.claude/settings.json.
# ASCII only. Target: Windows PowerShell 5.1.

# On: "remoteControlAtStartup": true. Off: the key is removed (Claude Code default = off),
# so it never overrides the switch inside Claude Desktop. All other keys stay. Backup first.
function Set-SynRemoteControl([bool]$enabled) {
  $s = Read-SynClaudeSettings
  if ($s.error) { return [ordered]@{ ok = $false; message = @{ key = 'presence.err.invalidSettings'; vars = @{ error = $s.error } } } }
  $backup = ''
  if ($s.exists) { $backup = Backup-SynFile $s.path ('settings-before-remote-control-' + $(if ($enabled) { 'on' } else { 'off' })) }
  $obj = $s.obj
  if ($enabled) { Set-SynProp $obj 'remoteControlAtStartup' $true }
  else { Remove-SynProp $obj 'remoteControlAtStartup' }
  Write-SynClaudeSettings $s.path $obj $backup
  Write-SynLog 'actions.log' ("remote control enabled=$enabled; settings=" + $s.path + "; backup=$backup")
  $key = 'status.rc.offOk'
  if ($enabled) { $key = 'status.rc.onOk' }
  return [ordered]@{ ok = $true; backup = $backup; message = @{ key = $key }; remoteControl = (Get-SynRemoteControlState) }
}

function Get-SynRemoteControlState {
  $path = Get-ClaudeSettingsPath
  $r = [ordered]@{ settingsPath = $path; exists = (Test-Path -LiteralPath $path); valid = $true; value = $null; error = '' }
  if (-not $r.exists) { return $r }
  try {
    $obj = Read-SynJson $path
    if ($obj) {
      $p = $obj.PSObject.Properties['remoteControlAtStartup']
      if ($p) { $r.value = [bool]$p.Value }
    }
  } catch {
    $r.valid = $false
    $r.error = Get-SynErrorName $_   # never the text of the error (see presence.ps1)
  }
  return $r
}
