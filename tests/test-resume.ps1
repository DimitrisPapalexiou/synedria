# test-resume.ps1 - the button "Copy the terminal command": the command of app\web\app.js really runs, in PowerShell and in
# Command Prompt, in a folder whose name has spaces, quotes, $, `, &, %, ^, ! and brackets. "claude" is a small stand-in that
# writes its arguments into the folder where it was started. Needs Node.js (Synedria itself does not); without it: skipped.
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-resume.ps1 [-Work C:\temp\synedria-test-x]

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-resume'))

$ErrorActionPreference = 'Stop'
$node = Get-Command node -ErrorAction SilentlyContinue
if (-not $node) { Write-Host '  SKIP  Node.js is not installed: the terminal command was not tested' -ForegroundColor Yellow; exit 0 }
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
$windows = ($env:OS -eq 'Windows_NT')
$id = '11111111-1111-4111-8111-111111111111'
$bin = Join-Path $Work 'bin'
$other = Join-Path $Work "O'Neil tools"
foreach ($d in $bin, $other) { [void][System.IO.Directory]::CreateDirectory($d) }
$stub = $(if ($windows) { 'claude.cmd' } else { 'claude' })
foreach ($d in $bin, $other) {
  $f = [System.IO.Path]::Combine($d, $stub)
  if ($windows) { [System.IO.File]::WriteAllText($f, "@echo off`r`n>resumed.txt echo %*`r`n") }
  else { [System.IO.File]::WriteAllText($f, "#!/bin/sh`necho ""`$@"" > resumed.txt`n"); & chmod +x $f }
}
$env:PATH = $bin + [System.IO.Path]::PathSeparator + $env:PATH

$curly = [string][char]0x2019
$names = @('plain', 'two words', "it's here", 'a $HOME b', 'x `n y', 'R&D (new)', '100% of %NO_SUCH_NAME%', 'v[1] ^ !', ('o' + $curly + 'clock'), ([string][char]0x0394 + [char]0x03bf + ' x'))
foreach ($n in $names) {
  $dir = [System.IO.Path]::Combine($Work, 'p', $n)
  [void][System.IO.Directory]::CreateDirectory($dir)
  $out = [System.IO.Path]::Combine($dir, 'resumed.txt')
  $label = $n -replace '[^\x20-\x7e]', '?'
  foreach ($claude in '', [System.IO.Path]::Combine($other, $stub)) {
    $how = $(if ($claude) { 'claude by its path' } else { 'claude on PATH' })
    foreach ($shell in 'ps', 'cmd') {
      if ($shell -eq 'cmd' -and -not $windows) { continue }
      # An empty argument does not reach a program from Windows PowerShell 5.1: "-" stands for it.
      $json = & $node.Source (Join-Path $PSScriptRoot 'load-app.js') $shell $dir $(if ($claude) { $claude } else { '-' }) $id
      $command = [string](ConvertFrom-Json ('{"c":' + $json + '}')).c
      if ([System.IO.File]::Exists($out)) { [System.IO.File]::Delete($out) }
      Push-Location $Work
      try {
        if ($shell -eq 'ps') { Invoke-Expression $command }
        else {
          # As typed: /s takes away only the outer quotes.
          $psi = New-Object System.Diagnostics.ProcessStartInfo
          $psi.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
          $psi.Arguments = '/d /s /c "' + $command + '"'
          $psi.UseShellExecute = $false
          $psi.CreateNoWindow = $true
          $p = [System.Diagnostics.Process]::Start($psi)
          [void]$p.WaitForExit(20000)
        }
      } catch { Write-Host ('    ' + $_.Exception.Message) } finally { Pop-Location }
      $got = ''
      if ([System.IO.File]::Exists($out)) { $got = [System.IO.File]::ReadAllText($out).Trim() }
      Check ($got -eq ('--resume ' + $id)) ("{0}, {1}: '{2}'" -f $shell, $how, $label)
    }
  }
}

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
