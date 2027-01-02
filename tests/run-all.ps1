# run-all.ps1 - runs every Synedria test. ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1            (safe tests only)
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1 -WithSleep (also changes and restores the real sleep settings)
# The tests use folders in %TEMP%. They never touch ~/.claude/settings.json or ~/.claude/projects.

param([switch]$WithSleep)

$repo = Split-Path -Parent $PSScriptRoot
$tests = @('test-locales.ps1', 'test-presence.ps1', 'test-folders.ps1', 'test-settings.ps1', 'test-retention.ps1', 'test-move.ps1', 'test-quiet.ps1', 'test-transfer.ps1', 'test-file.ps1', 'test-file-http.ps1', 'test-readable.ps1', 'test-web.ps1', 'test-checks.ps1', 'test-resume.ps1', 'test-migration.ps1', 'test-extrafiles.ps1')
if ($WithSleep) { $tests += 'test-sleep.ps1' }
$failed = @()

Write-Host 'ASCII check of every .ps1 file (not in: prototype, video-work, node_modules, .claude):'
$bad = @()
foreach ($f in Get-ChildItem -LiteralPath $repo -Recurse -Filter '*.ps1' -File | Where-Object { $_.FullName -notmatch '\\(prototype|video-work|node_modules|\.claude)\\' }) {
  $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
  foreach ($b in $bytes) { if ($b -gt 127) { $bad += $f.FullName; break } }
}
if ($bad.Count -eq 0) { Write-Host '  PASS  all .ps1 files are ASCII' -ForegroundColor Green }
else { Write-Host ('  FAIL  non-ASCII in: ' + ($bad -join ', ')) -ForegroundColor Red; $failed += 'ascii' }

foreach ($t in $tests) {
  Write-Host ''
  Write-Host "=== $t ===" -ForegroundColor Cyan
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot $t)
  if ($LASTEXITCODE -ne 0) { $failed += $t }
}
Write-Host ''
$py = Get-Command python -ErrorAction SilentlyContinue
foreach ($pt in @('test_import_from_windows.py', 'test_export_for_windows.py', 'test_mac_to_pc.py', 'test_ps1_names.py')) {
  Write-Host ('=== ' + $pt + ' ===') -ForegroundColor Cyan
  if (-not $py) { Write-Host '  SKIP  python is not on PATH (these tests need Python 3.8 or newer)' -ForegroundColor Yellow; continue }
  & $py.Source -I -B -X utf8 -m unittest discover -s $PSScriptRoot -p $pt
  if ($LASTEXITCODE -ne 0) { $failed += $pt }
  Write-Host ''
}
Write-Host ''
if ($failed.Count -eq 0) { Write-Host 'ALL TESTS PASSED' -ForegroundColor Green; exit 0 }
Write-Host ('FAILED: ' + ($failed -join ', ')) -ForegroundColor Red
exit 1
