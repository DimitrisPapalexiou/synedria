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
function Get-Command2([string]$shell, [string]$dir, [string]$claude) {
  # The folder goes as base64: Windows PowerShell 5.1 does not give a double quote or an empty argument to a program.
  $b64 = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($dir))
  $json = & $node.Source (Join-Path $PSScriptRoot 'load-app.js') $shell $b64 $(if ($claude) { $claude } else { '-' }) $id
  return [string](ConvertFrom-Json ('{"c":' + $json + '}')).c
}
function Invoke-Typed([string]$shell, [string]$command) {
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
  } catch { $script:said = $_.Exception.Message } finally { Pop-Location }
}
$shells = $(if ($windows) { 'ps', 'cmd' } else { , 'ps' })
$here = [System.IO.Path]::Combine($Work, 'resumed.txt')
foreach ($n in $names) {
  $dir = [System.IO.Path]::Combine($Work, 'p', $n)
  [void][System.IO.Directory]::CreateDirectory($dir)
  $out = [System.IO.Path]::Combine($dir, 'resumed.txt')
  $label = $n -replace '[^\x20-\x7e]', '?'
  foreach ($claude in '', [System.IO.Path]::Combine($other, $stub)) {
    $how = $(if ($claude) { 'claude by its path' } else { 'claude on PATH' })
    foreach ($shell in $shells) {
      if ([System.IO.File]::Exists($out)) { [System.IO.File]::Delete($out) }
      Invoke-Typed $shell (Get-Command2 $shell $dir $claude)
      $got = ''
      if ([System.IO.File]::Exists($out)) { $got = [System.IO.File]::ReadAllText($out).Trim() }
      Check ($got -eq ('--resume ' + $id)) ("{0}, {1}: '{2}'" -f $shell, $how, $label)
    }
  }
}

foreach ($shell in $shells) {
  # A folder that is not there: claude does not start in the folder where the terminal is.
  if ([System.IO.File]::Exists($here)) { [System.IO.File]::Delete($here) }
  Invoke-Typed $shell (Get-Command2 $shell ([System.IO.Path]::Combine($Work, 'p', 'not there')) '')
  Check (-not [System.IO.File]::Exists($here)) ($shell + ': the folder is gone, claude does not start in another one')
  # A conversation that was made to do harm: its folder text runs nothing.
  $bad = [System.IO.Path]::Combine($Work, 'bad.txt')
  foreach ($evil in @(('C:\x" & echo 1 > "' + $bad + '" & rem "'), ("C:\x`r`necho 1 > ""$bad"""), ("C:\x'`necho 1 > '" + $bad + "' #"), ("C:\x'; echo 1 > '" + $bad + "'; '"), ('C:\x%CMDCMDLINE:~0,1% & echo 1 > "' + $bad + '" & rem '), ('C:\x%COMSPEC:~0,1% & echo 1 > ' + $bad + ' & rem '))) {
    if ([System.IO.File]::Exists($here)) { [System.IO.File]::Delete($here) }
    Invoke-Typed $shell (Get-Command2 $shell $evil '')
    Check (-not [System.IO.File]::Exists($bad)) ($shell + ': a folder text with a command inside runs nothing (' + ($evil.Substring(0, 6) -replace '\s', ' ') + ')')
  }
}

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
