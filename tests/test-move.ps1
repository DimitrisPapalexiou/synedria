# test-move.ps1 - plan, apply and undo of a history move on FAKE project folders in -Work.
# Never touches your real ~/.claude/projects. ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-move.ps1

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-move'))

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
$root = Join-Path $Work 'projects'
$env:SYNEDRIA_HOME = Join-Path $Work 'home'
$env:SYNEDRIA_PROJECTS_ROOT = $root
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'

function New-File([string]$p, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
  [System.IO.File]::WriteAllText($p, $text)
}
# Old place P:\_us\app\eclipse, new place C:\_works\eclipse
$src = Join-Path $root 'P---us-app-eclipse'
$dst = Join-Path $root 'C---works-eclipse'
New-File (Join-Path $src 'aaa.jsonl') '{"type":"user","cwd":"P:\\_us\\app\\eclipse"}'
New-File (Join-Path $src 'bbb.jsonl') '{"type":"user"}'
New-File (Join-Path $src 'same.jsonl') 'old copy'
New-File (Join-Path $src 'aaa\subagents\agent-1.jsonl') '{}'
New-File (Join-Path $src 'memory\MEMORY.md') '# old memory'
New-File (Join-Path $dst 'same.jsonl') 'new copy'
New-File (Join-Path $dst 'memory\MEMORY.md') '# new memory'

# ---------- plan ----------
$p = Invoke-SynMove -From 'P---us-app-eclipse' -To 'C:\_works\eclipse'
Check ([bool]$p.ok -and -not $p.applied) 'plan: ok, nothing applied'
Check ($p.to -eq 'C---works-eclipse') 'plan: target folder name from the code path'
Check ($p.move -eq 4 -and $p.skip -eq 1) "plan: 4 to move (aaa.jsonl, bbb.jsonl, aaa\, memory), 1 skip (same.jsonl) -> move=$($p.move) skip=$($p.skip)"
$memItem = @($p.items | Where-Object { $_.name -eq 'memory' })[0]
Check ($memItem.action -eq 'merge' -and $memItem.dst -like '*memory\from-P---us-app-eclipse') 'plan: memory goes to memory\from-<old folder>'
Check ((Test-Path (Join-Path $src 'aaa.jsonl')) -and -not (Test-Path (Join-Path $dst 'aaa.jsonl'))) 'plan: no file moved'

$p2 = Invoke-SynMove -From 'P:\_us\app\eclipse' -To 'C:\_works\eclipse'
Check ([bool]$p2.ok -and $p2.from -eq 'P---us-app-eclipse') 'plan: From can also be the old code path'
$p3 = Invoke-SynMove -From 'P---us-app-eclipse' -To 'P:\_us\app\eclipse'
Check ((-not $p3.ok) -and $p3.message.key -eq 'move.err.same') 'plan: same source and target refused'
$p4 = Invoke-SynMove -From 'P---us-app-eclipse' -To 'eclipse'
Check ((-not $p4.ok) -and $p4.message.key -eq 'move.err.toNotRooted') 'plan: relative target path refused'
$p5 = Invoke-SynMove -From '..\..\Windows' -To 'C:\x'
Check (-not $p5.ok) 'plan: path tricks in From refused'

# ---------- apply blocked while Claude runs ----------
if (Test-SynClaudeRunning) {
  $a = Invoke-SynMove -From 'P---us-app-eclipse' -To 'C:\_works\eclipse' -Apply
  Check ((-not $a.applied) -and $a.message.key -eq 'move.err.claudeRunning') 'apply: refused while Claude is running'
}

# ---------- apply ----------
$env:SYNEDRIA_SKIP_RUNNING_CHECK = '1'
$a = Invoke-SynMove -From 'P---us-app-eclipse' -To 'C:\_works\eclipse' -Apply
Check ([bool]$a.applied -and $a.moved -eq 4) "apply: 4 items moved ($($a.moved))"
Check ((Test-Path (Join-Path $dst 'aaa.jsonl')) -and (Test-Path (Join-Path $dst 'aaa\subagents\agent-1.jsonl'))) 'apply: session file and its folder are in the new place'
Check ((Get-Content -Raw (Join-Path $dst 'same.jsonl')) -eq 'new copy' -and (Test-Path (Join-Path $src 'same.jsonl'))) 'apply: existing file in the target not overwritten, old one stays'
Check ((Get-Content -Raw (Join-Path $dst 'memory\MEMORY.md')) -eq '# new memory' -and (Test-Path (Join-Path $dst 'memory\from-P---us-app-eclipse\MEMORY.md'))) 'apply: memory merged into a subfolder, target memory untouched'
Check (Test-Path -LiteralPath $src) 'apply: old folder kept (nothing deleted)'
Check (Test-Path (Join-Path $env:SYNEDRIA_HOME ('backups\' + $a.manifest))) 'apply: manifest written to backups'
$h = Get-SynMoveHistory
Check (@($h.moves).Count -eq 1 -and $h.moves[0].count -eq 4) 'history lists the move'

# ---------- undo ----------
$u = Undo-SynMove $a.manifest
Check ([bool]$u.ok -and $u.back -eq 4) "undo: 4 items moved back ($($u.back))"
Check ((Test-Path (Join-Path $src 'aaa.jsonl')) -and (Test-Path (Join-Path $src 'memory\MEMORY.md')) -and -not (Test-Path (Join-Path $dst 'aaa.jsonl'))) 'undo: files are in the old place again'
Check ((Get-Content -Raw (Join-Path $dst 'memory\MEMORY.md')) -eq '# new memory' -and -not (Test-Path (Join-Path $dst 'memory\from-P---us-app-eclipse'))) 'undo: target memory as before'
$u2 = Undo-SynMove $a.manifest
Check ((-not $u2.ok) -and $u2.message.key -eq 'move.err.alreadyUndone') 'undo twice refused'
$u3 = Undo-SynMove '..\..\x-move.json'
Check (-not $u3.ok) 'undo: bad manifest name refused'
$env:SYNEDRIA_SKIP_RUNNING_CHECK = ''

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
