# test-web.ps1 - checks of the page script (app\web\app.js) that need no browser: the automatic
# "is Claude closed?" check of the transfer card. The checks are in tests\test-web.js and run with Node.js.
# No server is started and no port is used. Synedria itself does not need Node.js: when Node.js is not
# installed, this test is skipped (exit code 0) and says so.
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-web.ps1

$ErrorActionPreference = 'Stop'
$node = Get-Command node -ErrorAction SilentlyContinue
if (-not $node) {
  Write-Host '  SKIP  Node.js is not installed: the checks of app.js did not run' -ForegroundColor Yellow
  exit 0
}
$ErrorActionPreference = 'Continue'
$code = 0
# test-web.js: the transfer card of app.js. test-file-web.js: save to a file, open a file (file.js). test-server-web.js: the page "Server" (server.js).
# test-status-web.js: the deletion card, the tested versions, the terminal command, the Guide page.
foreach ($name in @('test-web.js', 'test-file-web.js', 'test-server-web.js', 'test-status-web.js')) {
  & $node.Source (Join-Path $PSScriptRoot $name)
  if ($LASTEXITCODE -ne 0) { $code = 1 }
}
exit $code
