# test-sleep.ps1 - "Never sleep" and "Restore" on the REAL power plan of this computer.
# It changes the sleep settings (on power) for a few seconds and then puts back the exact values.
# Synedria state goes to -Work, not to %LOCALAPPDATA%\Synedria.
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-sleep.ps1

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-sleep'))

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script:fail = 0
$script:pass = 0
function Check([bool]$cond, [string]$what) {
  if ($cond) { $script:pass++; Write-Host "  PASS  $what" -ForegroundColor Green }
  else { $script:fail++; Write-Host "  FAIL  $what" -ForegroundColor Red }
}
if (Test-Path -LiteralPath $Work) {
  if ((Split-Path -Leaf $Work) -notmatch 'synedria-test') { throw "Refusing to clean $Work" }
  Remove-Item -LiteralPath $Work -Recurse -Force
}
$env:SYNEDRIA_HOME = $Work
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'

$before = Get-SynSleepState
Write-Host ("Before: plan '{0}', sleep AC {1} s, hibernate AC {2} s" -f $before.scheme.name, $before.standby.ac, $before.hibernate.ac)
Check ($null -ne $before.standby) 'read the sleep value'

$r = Invoke-SynSleep 'restore'
Check ((-not $r.ok) -and $r.message.key -eq 'status.sleep.err.nothing') 'restore with nothing saved: refused'

try {
  $r = Invoke-SynSleep 'never'
  Check ([bool]$r.ok) 'never: ok'
  Check ([bool]($r.backup -and (Test-Path -LiteralPath $r.backup))) 'never: backup file with the old values'
  $mid = Get-SynSleepState
  Check ($mid.standby.ac -eq 0 -and $mid.neverOnAC -and $mid.canRestore) 'never: sleep on AC = 0, can restore'
  if ($before.lid) { Check ($mid.lid.ac -eq 0) 'never: lid action on AC = do nothing' }
  $r2 = Invoke-SynSleep 'never'
  $st = Get-SynState
  Check ([int64]$st.sleep.standbyAC -eq [int64]$before.standby.ac) 'never twice: the first saved values are kept'
} finally {
  $r = Invoke-SynSleep 'restore'
}
Check ([bool]$r.ok) 'restore: ok'
$after = Get-SynSleepState
Write-Host ("After:  plan '{0}', sleep AC {1} s, hibernate AC {2} s" -f $after.scheme.name, $after.standby.ac, $after.hibernate.ac)
Check ($after.standby.ac -eq $before.standby.ac -and $after.hibernate.ac -eq $before.hibernate.ac) 'restore: values equal to the values before the test'
if ($before.lid) { Check ($after.lid.ac -eq $before.lid.ac) "restore: lid action back to $($before.lid.ac)" }
else { Write-Host '  (no lid on this computer: lid not tested)' }
Check (-not $after.canRestore) 'restore: saved values cleared'

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
