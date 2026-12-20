# sleep.ps1 - sleep settings of the active power plan (powercfg).
# ASCII only. Target: Windows PowerShell 5.1.
# powercfg output is localized, so we only read the hex values:
# the last two "0x........" values of a query are the AC and DC values.

function Get-SynPowerValue([string]$sub, [string]$setting) {
  try {
    $r = Invoke-SynExe 'powercfg.exe' @('/query', 'SCHEME_CURRENT', $sub, $setting)
    if ($r.code -ne 0 -or -not $r.text) { return $null }
    $ms = [regex]::Matches($r.text, '0x([0-9a-fA-F]{8})')
    if ($ms.Count -lt 2) { return $null }
    return [ordered]@{
      ac = [Convert]::ToInt64($ms[$ms.Count - 2].Groups[1].Value, 16)
      dc = [Convert]::ToInt64($ms[$ms.Count - 1].Groups[1].Value, 16)
    }
  } catch { return $null }
}

function Get-SynActiveScheme {
  try {
    $out = (Invoke-SynExe 'powercfg.exe' @('/getactivescheme')).text
    if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s*\((.*)\)') {
      return [ordered]@{ guid = $Matches[1]; name = $Matches[2].Trim() }
    }
  } catch { }
  return [ordered]@{ guid = ''; name = '' }
}

# mode 'never': save the current AC values (once), then set sleep and hibernate on AC to never.
# mode 'restore': put back the saved values.
# Backup: state.json (sleep) plus a copy in backups\. "powercfg /export" needs admin rights, so we do not use it.
function Invoke-SynSleep([string]$mode) {
  if ($mode -ne 'never' -and $mode -ne 'restore') { return [ordered]@{ ok = $false; error = 'mode must be never or restore' } }
  $state = Get-SynState
  $saved = Get-SynProp $state 'sleep' $null
  $backup = ''

  if ($mode -eq 'never') {
    $scheme = Get-SynActiveScheme
    $standby = Get-SynPowerValue 'SUB_SLEEP' 'STANDBYIDLE'
    $hibernate = Get-SynPowerValue 'SUB_SLEEP' 'HIBERNATEIDLE'
    if (-not $scheme.guid -or -not $standby) { return [ordered]@{ ok = $false; message = @{ key = 'status.sleep.err.read' } } }
    # The lid setting is hidden on PCs without a lid: then $lid is $null and we leave it alone.
    $lid = Get-SynPowerValue 'SUB_BUTTONS' 'LIDACTION'
    if (-not $saved -or -not (Get-SynProp $saved 'savedAt' '')) {
      $hib = $null
      if ($hibernate) { $hib = $hibernate.ac }
      $lidAc = $null
      if ($lid) { $lidAc = $lid.ac }
      $saved = [ordered]@{ savedAt = (Get-SynNowIso); schemeGuid = $scheme.guid; schemeName = $scheme.name; standbyAC = $standby.ac; hibernateAC = $hib; lidAC = $lidAc }
      Set-SynProp $state 'sleep' ([pscustomobject]$saved)
      Save-SynState $state
      $backup = Join-Path (Get-SynSubDir 'backups') ('{0}-power-before-never.json' -f (Get-Date).ToString('yyyyMMdd-HHmmss-fff'))
      Write-SynJson $backup $saved
    }
    $a = Invoke-SynExe 'powercfg.exe' @('/change', 'standby-timeout-ac', '0')
    $b = Invoke-SynExe 'powercfg.exe' @('/change', 'hibernate-timeout-ac', '0')
    $lidCode = ''
    if ($lid -and $lid.ac -ne 0) {
      $c = Invoke-SynExe 'powercfg.exe' @('/setacvalueindex', 'SCHEME_CURRENT', 'SUB_BUTTONS', 'LIDACTION', '0')
      $null = Invoke-SynExe 'powercfg.exe' @('/setactive', 'SCHEME_CURRENT')
      $lidCode = " lid exit=$($c.code)"
    }
    Write-SynLog 'actions.log' ("sleep never; standby exit=$($a.code) hibernate exit=$($b.code)$lidCode; backup=$backup")
    if ($a.code -ne 0) { return [ordered]@{ ok = $false; message = @{ key = 'status.sleep.err.write'; vars = @{ error = $a.text } } } }
    return [ordered]@{ ok = $true; backup = $backup; message = @{ key = 'status.sleep.neverOk' }; sleep = (Get-SynSleepState) }
  }

  # restore
  if (-not $saved -or -not (Get-SynProp $saved 'savedAt' '')) { return [ordered]@{ ok = $false; message = @{ key = 'status.sleep.err.nothing' } } }
  $guid = [string](Get-SynProp $saved 'schemeGuid' '')
  if ($guid -notmatch '^[0-9a-fA-F-]{36}$') { $guid = 'SCHEME_CURRENT' }
  $codes = @()
  $sb = Get-SynProp $saved 'standbyAC' $null
  if ($null -ne $sb) { $codes += (Invoke-SynExe 'powercfg.exe' @('/setacvalueindex', $guid, 'SUB_SLEEP', 'STANDBYIDLE', ([string][int64]$sb))).code }
  $hb = Get-SynProp $saved 'hibernateAC' $null
  if ($null -ne $hb) { $codes += (Invoke-SynExe 'powercfg.exe' @('/setacvalueindex', $guid, 'SUB_SLEEP', 'HIBERNATEIDLE', ([string][int64]$hb))).code }
  $lb = Get-SynProp $saved 'lidAC' $null
  if ($null -ne $lb) { $codes += (Invoke-SynExe 'powercfg.exe' @('/setacvalueindex', $guid, 'SUB_BUTTONS', 'LIDACTION', ([string][int64]$lb))).code }
  # Apply now if that plan is the active one.
  $active = Get-SynActiveScheme
  if ($guid -eq 'SCHEME_CURRENT' -or $active.guid -eq $guid) { $codes += (Invoke-SynExe 'powercfg.exe' @('/setactive', 'SCHEME_CURRENT')).code }
  $bad = @($codes | Where-Object { $_ -ne 0 })
  Write-SynLog 'actions.log' ("sleep restore; standby=$sb hibernate=$hb scheme=$guid exits=" + ($codes -join ','))
  if ($bad.Count -gt 0) { return [ordered]@{ ok = $false; message = @{ key = 'status.sleep.err.write'; vars = @{ error = ($codes -join ',') } } } }
  Remove-SynProp $state 'sleep'
  Save-SynState $state
  return [ordered]@{ ok = $true; message = @{ key = 'status.sleep.restoreOk' }; sleep = (Get-SynSleepState) }
}

function Get-SynSleepState {
  $standby = Get-SynPowerValue 'SUB_SLEEP' 'STANDBYIDLE'
  $hibernate = Get-SynPowerValue 'SUB_SLEEP' 'HIBERNATEIDLE'
  $lid = Get-SynPowerValue 'SUB_BUTTONS' 'LIDACTION'
  $hasBattery = $false
  try { $hasBattery = [bool](Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop) } catch { }
  $state = Get-SynState
  $saved = Get-SynProp $state 'sleep' $null
  $never = $false
  if ($standby -and $standby.ac -eq 0) {
    $never = $true
    if ($hibernate -and $hibernate.ac -ne 0) { $never = $false }
  }
  return [ordered]@{
    scheme       = (Get-SynActiveScheme)
    standby      = $standby
    hibernate    = $hibernate
    lid          = $lid
    hasBattery   = $hasBattery
    neverOnAC    = $never
    canRestore   = [bool]($saved -and (Get-SynProp $saved 'savedAt' ''))
    saved        = $saved
  }
}
