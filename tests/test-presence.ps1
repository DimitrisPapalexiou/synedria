# test-presence.ps1 - simulated sessions for the presence hook. Touches nothing outside -Work.
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-presence.ps1 [-Work C:\temp\syn-test]
# Exit code 0 = all checks passed.

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-presence'))

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$hook = Join-Path $repo 'hooks\presence.ps1'
$script:fail = 0
$script:pass = 0

function Check([bool]$cond, [string]$what) {
  if ($cond) { $script:pass++; Write-Host "  PASS  $what" -ForegroundColor Green }
  else { $script:fail++; Write-Host "  FAIL  $what" -ForegroundColor Red }
}

# Runs the hook like Claude Code does: JSON on stdin (UTF-8), env per "computer".
function Invoke-Hook([string]$synHome, [string]$computer, [hashtable]$payload) {
  $json = ConvertTo-Json -InputObject $payload -Compress
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'powershell.exe'
  $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $hook + '"'
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  $psi.EnvironmentVariables['SYNEDRIA_HOME'] = $synHome
  $psi.EnvironmentVariables['COMPUTERNAME'] = $computer
  # The hook derives the person id from the git e-mail. Each simulated computer has its own file
  # (missing file = no e-mail = no id), so the real git config of this computer is never read.
  $psi.EnvironmentVariables['SYNEDRIA_GITCONFIG'] = (Join-Path $synHome 'gitconfig')
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $p = [System.Diagnostics.Process]::Start($psi)
  $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($json)
  $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
  $p.StandardInput.Close()
  $out = $p.StandardOutput.ReadToEnd()
  $err = $p.StandardError.ReadToEnd()
  $p.WaitForExit()
  $obj = $null
  if ($out.Trim()) { try { $obj = ConvertFrom-Json -InputObject $out } catch { $obj = 'INVALID' } }
  return [pscustomobject]@{ code = $p.ExitCode; out = $out; err = $err; json = $obj; ms = $sw.ElapsedMilliseconds }
}

function New-TestRepo([string]$path, [string]$remote) {
  New-Item -ItemType Directory -Force -Path $path | Out-Null
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  & git -C $path init -q 2>$null | Out-Null
  & git -C $path remote add origin $remote 2>$null | Out-Null
  $ErrorActionPreference = $old
}

function Write-GitConfig([string]$synHome, [string]$name, [string]$email) {
  New-Item -ItemType Directory -Force -Path $synHome | Out-Null
  [System.IO.File]::WriteAllText((Join-Path $synHome 'gitconfig'), ("[user]`n`tname = $name`n`temail = $email`n"), (New-Object System.Text.UTF8Encoding($false)))
}

function Write-Config([string]$synHome, [hashtable]$c) {
  New-Item -ItemType Directory -Force -Path $synHome | Out-Null
  [System.IO.File]::WriteAllText((Join-Path $synHome 'config.json'), (ConvertTo-Json $c), (New-Object System.Text.UTF8Encoding($false)))
  $loc = Join-Path $synHome 'locales'
  New-Item -ItemType Directory -Force -Path $loc | Out-Null
  Copy-Item (Join-Path $repo 'locales\*.json') $loc -Force
}

# ---------- setup ----------
if (Test-Path -LiteralPath $Work) {
  # Only our own test folder. Refuse anything that does not look like it.
  if ((Split-Path -Leaf $Work) -notmatch 'synedria-test') { throw "Refusing to clean $Work" }
  Remove-Item -LiteralPath $Work -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$presence = Join-Path $Work 'shared-presence'
$homeA = Join-Path $Work 'home-office'
$homeB = Join-Path $Work 'home-laptop'
$homeM = Join-Path $Work 'home-maria'
Write-Config $homeA @{ presenceDir = $presence; personName = 'Dorothea'; language = 'el'; debug = $true }
Write-Config $homeB @{ presenceDir = $presence; personName = 'Dorothea'; language = 'el'; debug = $true }
Write-Config $homeM @{ presenceDir = $presence; personName = 'Maria'; language = 'en'; debug = $true }

# The same GitHub repo, cloned with https on one PC and ssh on the other.
$greek = -join ([char[]](0x0394, 0x03bf, 0x03ba, 0x03b9, 0x03bc, 0x03ae))
$repoA = Join-Path $Work 'office\eclipse'
$repoB = Join-Path $Work ('laptop\' + $greek + ' eclipse')
$repoM = Join-Path $Work 'maria\eclipse'
New-TestRepo $repoA 'https://user:secret@GitHub.com/Example/Eclipse.git'
New-TestRepo $repoB 'git@github.com:example/eclipse.git'
New-TestRepo $repoM 'https://github.com/example/eclipse'
$noRepo = Join-Path $Work 'not-a-repo'
New-Item -ItemType Directory -Force -Path $noRepo | Out-Null

Write-Host "Work folder: $Work"
Write-Host ''

# ---------- 1. first session on the office PC: nobody else ----------
$r = Invoke-Hook $homeA 'PC-OFFICE' @{ hook_event_name = 'SessionStart'; session_id = 'sess-office-1'; cwd = $repoA; source = 'startup' }
Check ($r.code -eq 0) "1 office SessionStart exit 0 ($($r.ms) ms)"
Check (-not $r.out.Trim()) '1 no message when nobody else is there'
$projDirs = @(Get-ChildItem -LiteralPath $presence -Directory)
Check ($projDirs.Count -eq 1) '1 one project folder in the presence dir'
$recA = Join-Path $projDirs[0].FullName 'PC-OFFICE-sess-office-1.json'
Check (Test-Path -LiteralPath $recA) '1 record PC-OFFICE-sess-office-1.json written'
$rec = Get-Content -Raw -LiteralPath $recA | ConvertFrom-Json
Check ($rec.name -eq 'Dorothea' -and $rec.project -eq 'eclipse') '1 record has name and project'
Check (-not ((Get-Content -Raw -LiteralPath $recA) -match 'secret')) '1 record does not contain the credentials of the remote URL'

# ---------- 2. same person on the laptop (ssh remote, Greek folder name) ----------
$r = Invoke-Hook $homeB 'PC-LAPTOP' @{ hook_event_name = 'SessionStart'; session_id = 'sess-laptop-1'; cwd = $repoB; source = 'startup' }
Check ($r.code -eq 0) "2 laptop SessionStart exit 0 ($($r.ms) ms)"
Check ($r.json -and $r.json -ne 'INVALID') '2 output is valid JSON'
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Write-Host ('        systemMessage: ' + $msg)
Check ($msg -match 'PC-OFFICE') '2 message names the other computer'
Check ($msg.StartsWith('Synedria: ' + [char]0x0388)) '2 Greek "self" message (starts with "Synedria: E-tonos")'
Check ([string]$r.json.hookSpecificOutput.hookEventName -eq 'SessionStart') '2 hookSpecificOutput.hookEventName = SessionStart'
Check ([string]$r.json.hookSpecificOutput.additionalContext -match 'same user') '2 additionalContext for Claude'
Check (-not ($r.out -match '[^\x00-\x7F]')) '2 stdout is pure ASCII (\u escapes)'
# Time depends on machine load (PowerShell 5.1 alone needs 0.6-1.5 s to start), so this is a warning, not a failure.
if ($r.ms -lt 2000) { Write-Host "  INFO  2 SessionStart took $($r.ms) ms (target under 2000 ms)" -ForegroundColor Green }
else { Write-Host "  WARN  2 SessionStart took $($r.ms) ms (target under 2000 ms; check the machine load)" -ForegroundColor Yellow }
Check (@(Get-ChildItem -LiteralPath $presence -Directory).Count -eq 1) '2 https and ssh remotes give the same project id'

# ---------- 3. another person (Maria) ----------
$r = Invoke-Hook $homeM 'PC-MARIA' @{ hook_event_name = 'SessionStart'; session_id = 'sess-maria-1'; cwd = $repoM; source = 'startup' }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Write-Host ('        systemMessage: ' + ($msg -replace "`n", ' / '))
Check ($r.code -eq 0) "3 Maria SessionStart exit 0 ($($r.ms) ms)"
Check ($msg -match 'Dorothea is already working' -and $msg -match 'computer PC-OFFICE' -and $msg -match 'computer PC-LAPTOP') '3 English "other" message lists both of Dorothea sessions'

# ---------- 4. office PC: next prompt within 10 min -> silent (throttled) ----------
$r = Invoke-Hook $homeA 'PC-OFFICE' @{ hook_event_name = 'UserPromptSubmit'; session_id = 'sess-office-1'; cwd = $repoA; prompt = 'hi' }
Check ($r.code -eq 0 -and -not $r.out.Trim()) "4 UserPromptSubmit right after start: silent ($($r.ms) ms)"

# ---------- 5. office PC: re-check after 10 min warns once about new sessions ----------
$stA = Join-Path $homeA 'hookstate\sess-office-1.json'
$st = Get-Content -Raw -LiteralPath $stA | ConvertFrom-Json
$old = [DateTime]::UtcNow.AddMinutes(-11).ToString('o')
$st.lastCheck = $old; $st.lastWrite = $old
[System.IO.File]::WriteAllText($stA, ($st | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
$r = Invoke-Hook $homeA 'PC-OFFICE' @{ hook_event_name = 'UserPromptSubmit'; session_id = 'sess-office-1'; cwd = $repoA; prompt = 'next' }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Check ($msg -match 'PC-LAPTOP' -and $msg -match 'Maria') "5 UserPromptSubmit after 10 min warns about laptop and Maria ($($r.ms) ms)"
Check ([string]$r.json.hookSpecificOutput.hookEventName -eq 'UserPromptSubmit') '5 hookEventName = UserPromptSubmit'
$st = Get-Content -Raw -LiteralPath $stA | ConvertFrom-Json
$st.lastCheck = $old
[System.IO.File]::WriteAllText($stA, ($st | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
$r = Invoke-Hook $homeA 'PC-OFFICE' @{ hook_event_name = 'UserPromptSubmit'; session_id = 'sess-office-1'; cwd = $repoA; prompt = 'again' }
Check (-not $r.out.Trim()) '5 the same sessions are not warned twice'

# ---------- 6. Stop updates lastSeen (after 2 min) ----------
$before = (Get-Content -Raw -LiteralPath $recA | ConvertFrom-Json).lastSeen
$st = Get-Content -Raw -LiteralPath $stA | ConvertFrom-Json
$st.lastWrite = [DateTime]::UtcNow.AddMinutes(-3).ToString('o')
[System.IO.File]::WriteAllText($stA, ($st | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
Start-Sleep -Milliseconds 50
$r = Invoke-Hook $homeA 'PC-OFFICE' @{ hook_event_name = 'Stop'; session_id = 'sess-office-1'; cwd = $repoA }
$after = (Get-Content -Raw -LiteralPath $recA | ConvertFrom-Json).lastSeen
Check ($r.code -eq 0 -and -not $r.out.Trim() -and $after -ne $before) "6 Stop refreshes lastSeen silently ($($r.ms) ms)"

# ---------- 7. SessionEnd removes the record of the laptop ----------
$r = Invoke-Hook $homeB 'PC-LAPTOP' @{ hook_event_name = 'SessionEnd'; session_id = 'sess-laptop-1'; cwd = $repoB; reason = 'prompt_input_exit' }
$recB = Join-Path $projDirs[0].FullName 'PC-LAPTOP-sess-laptop-1.json'
Check ($r.code -eq 0 -and -not (Test-Path -LiteralPath $recB)) "7 SessionEnd removes its own record ($($r.ms) ms)"
Check (Test-Path -LiteralPath $recA) '7 the record of the office PC stays'

# ---------- 8. stale records: 30 h old -> pruned; 1 h old -> info only ----------
$stale = Join-Path $projDirs[0].FullName 'PC-OLD-sess-old.json'
[System.IO.File]::WriteAllText($stale, ('{"v":1,"name":"Nikos","host":"PC-OLD","sessionId":"sess-old","project":"eclipse","lastSeen":"' + [DateTime]::UtcNow.AddHours(-30).ToString('o') + '"}'))
(Get-Item -LiteralPath $stale).LastWriteTimeUtc = [DateTime]::UtcNow.AddHours(-30)
$recent = Join-Path $projDirs[0].FullName 'PC-RECENT-sess-recent.json'
[System.IO.File]::WriteAllText($recent, ('{"v":1,"name":"Helga","host":"PC-RECENT","sessionId":"sess-recent","project":"eclipse","lastSeen":"' + [DateTime]::UtcNow.AddMinutes(-60).ToString('o') + '"}'))
$r = Invoke-Hook $homeM 'PC-MARIA' @{ hook_event_name = 'SessionStart'; session_id = 'sess-maria-2'; cwd = $repoM; source = 'resume' }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Check (-not (Test-Path -LiteralPath $stale)) '8 record older than 24 h is pruned'
Check (-not ($msg -match 'Helga')) '8 record 1 h old is not a warning'
Check ([string]$r.json.hookSpecificOutput.additionalContext -match 'Helga') '8 record 1 h old is in additionalContext as information'

# ---------- 9. not a git repo, bad input, missing drive ----------
$r = Invoke-Hook $homeA 'PC-OFFICE' @{ hook_event_name = 'SessionStart'; session_id = 'sess-norepo'; cwd = $noRepo }
Check ($r.code -eq 0 -and -not $r.out.Trim()) "9 folder without git: silent, exit 0 ($($r.ms) ms)"
$psi = New-Object System.Diagnostics.ProcessStartInfo('powershell.exe', ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $hook + '"'))
$psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true
$psi.EnvironmentVariables['SYNEDRIA_HOME'] = $homeA
$p = [System.Diagnostics.Process]::Start($psi); $p.StandardInput.Write('this is not json'); $p.StandardInput.Close()
$o = $p.StandardOutput.ReadToEnd(); $p.WaitForExit()
Check ($p.ExitCode -eq 0 -and -not $o.Trim()) '9 invalid stdin: silent, exit 0'
$homeX = Join-Path $Work 'home-nodrive'
Write-Config $homeX @{ presenceDir = 'Q:\_synedria-presence'; personName = 'Dorothea'; debug = $true }
if (-not (Test-Path 'Q:\')) {
  $r = Invoke-Hook $homeX 'PC-OFFICE' @{ hook_event_name = 'SessionStart'; session_id = 'sess-q'; cwd = $repoA }
  Check ($r.code -eq 0 -and -not $r.out.Trim()) "9 presence drive missing: silent, exit 0 ($($r.ms) ms)"
}

# ---------- 10. project.json overrides the remote ----------
$pjRepo = Join-Path $Work 'office\withid'
New-TestRepo $pjRepo 'https://github.com/example/other'
New-Item -ItemType Directory -Force -Path (Join-Path $pjRepo '.claude') | Out-Null
[System.IO.File]::WriteAllText((Join-Path $pjRepo '.claude\project.json'), '{ "projectId": "0f8c2a9e-1111-4c2b-9d7e-abcdefabcdef" }')
$r = Invoke-Hook $homeA 'PC-OFFICE' @{ hook_event_name = 'SessionStart'; session_id = 'sess-pj'; cwd = $pjRepo }
Check (Test-Path -LiteralPath (Join-Path $presence 'p-0f8c2a9e-1111-4c2b-9d7e-abcdefabcdef\PC-OFFICE-sess-pj.json')) '10 .claude/project.json projectId is used'

# ---------- 11. a Desktop worktree (.claude\worktrees\x, .git is a file) is the same project ----------
$wtName = 'brave-test-1234'
$wt = Join-Path $repoA ('.claude\worktrees\' + $wtName)
$wtGit = Join-Path $repoA ('.git\worktrees\' + $wtName)
New-Item -ItemType Directory -Force -Path $wt, $wtGit | Out-Null
[System.IO.File]::WriteAllText((Join-Path $wt '.git'), ('gitdir: ' + $wtGit.Replace('\', '/') + "`n"))
[System.IO.File]::WriteAllText((Join-Path $wtGit 'HEAD'), "ref: refs/heads/claude/$wtName`n")
[System.IO.File]::WriteAllText((Join-Path $wtGit 'commondir'), "../..`n")
$r = Invoke-Hook $homeB 'PC-LAPTOP' @{ hook_event_name = 'SessionStart'; session_id = 'sess-wt'; cwd = $wt }
$recWt = Join-Path $projDirs[0].FullName 'PC-LAPTOP-sess-wt.json'
Check (Test-Path -LiteralPath $recWt) "11 worktree session goes to the same project folder ($($r.ms) ms)"
if (Test-Path -LiteralPath $recWt) {
  $o = Get-Content -Raw -LiteralPath $recWt | ConvertFrom-Json
  Check ($o.project -eq 'eclipse' -and $o.branch -eq "claude/$wtName") '11 worktree record: project name of the main repo, worktree branch'
}

# ---------- 12. one person, two names: the person id decides ----------
$repoC = Join-Path $Work 'pc-c\rook'
$repoD = Join-Path $Work 'pc-d\rook'
$repoE = Join-Path $Work 'pc-e\rook'
foreach ($x in $repoC, $repoD, $repoE) { New-TestRepo $x 'https://github.com/example/rook' }
$homeC = Join-Path $Work 'home-c'
$homeD = Join-Path $Work 'home-d'
$homeE = Join-Path $Work 'home-e'
Write-Config $homeC @{ presenceDir = $presence; personName = 'Dorothea'; language = 'en'; debug = $true }
Write-Config $homeD @{ presenceDir = $presence; personName = 'Dorothea Parkington'; language = 'en'; debug = $true; codeRoot = (Join-Path $Work 'pc-d') }
Write-Config $homeE @{ presenceDir = $presence; personName = 'Dorothea K.'; language = 'en'; debug = $true }
Write-GitConfig $homeC 'Dorothea' 'Demo.Person@Demo-Firm.internal'
Write-GitConfig $homeD 'Dorothea Parkington' 'demo.person@demo-firm.internal'
Write-GitConfig $homeE 'Dorothea K.' 'other.person@demo-firm.internal'
$r = Invoke-Hook $homeC 'PC-C' @{ hook_event_name = 'SessionStart'; session_id = 'sess-c'; cwd = $repoC }
Check ($r.code -eq 0 -and -not $r.out.Trim()) '12 first computer: silent'
$rookDir = @(Get-ChildItem -LiteralPath $presence -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'PC-C-sess-c.json') })[0].FullName
$rawC = Get-Content -Raw -LiteralPath (Join-Path $rookDir 'PC-C-sess-c.json')
$recC = $rawC | ConvertFrom-Json
Check ([string]$recC.personId -match '^e-[0-9a-f]{16}$') "12 record carries a person id ($($recC.personId))"
Check (-not ($rawC -match '(?i)demo-firm') -and -not ($rawC -match '(?i)demo\.person')) '12 the record does not contain the e-mail address'
$r = Invoke-Hook $homeD 'PC-D' @{ hook_event_name = 'SessionStart'; session_id = 'sess-d'; cwd = $repoD }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Write-Host ('        systemMessage: ' + $msg)
Check ($msg -match 'You also have an open session' -and $msg -match 'PC-C') '12 other name, same e-mail (upper/lower case differs): the "self" message'
Check (-not ($msg -match 'is already working')) '12 not the message for another person'
Check ([string]$r.json.hookSpecificOutput.additionalContext -match 'same user') '12 the note for Claude says "same user"'
$recD = Get-Content -Raw -LiteralPath (Join-Path $rookDir 'PC-D-sess-d.json') | ConvertFrom-Json
Check ($recD.personId -eq $recC.personId -and $recD.name -eq 'Dorothea Parkington') '12 both computers write the same person id, each its own name'
$r = Invoke-Hook $homeE 'PC-E' @{ hook_event_name = 'SessionStart'; session_id = 'sess-e'; cwd = $repoE }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Check ($msg -match 'Dorothea is already working' -and $msg -match 'Dorothea Parkington is already working' -and -not ($msg -match 'You also have')) '12 another e-mail and another name: two "other person" messages'

# Records of an older version (no personId): the name decides, as before.
$oldSame = Join-Path $rookDir 'PC-OLD1-sess-o1.json'
[System.IO.File]::WriteAllText($oldSame, ('{"v":1,"name":"dorothea  parkington","host":"PC-OLD1","sessionId":"sess-o1","project":"rook","lastSeen":"' + [DateTime]::UtcNow.ToString('o') + '"}'))
$oldOther = Join-Path $rookDir 'PC-OLD2-sess-o2.json'
[System.IO.File]::WriteAllText($oldOther, ('{"v":1,"name":"Dorothea","host":"PC-OLD2","sessionId":"sess-o2","project":"rook","lastSeen":"' + [DateTime]::UtcNow.ToString('o') + '"}'))
$r = Invoke-Hook $homeD 'PC-D' @{ hook_event_name = 'SessionStart'; session_id = 'sess-d2'; cwd = $repoD }
$lines = @()
if ($r.json -and $r.json -ne 'INVALID') { $lines = @(([string]$r.json.systemMessage) -split "`n") }
Check (@($lines | Where-Object { $_ -match 'You also have' -and $_ -match 'PC-OLD1' }).Count -eq 1) '12 old record, same name (other case and spaces): still "self"'
Check (@($lines | Where-Object { $_ -match 'Dorothea is already working' -and $_ -match 'PC-OLD2' }).Count -eq 1) '12 old record, other name, no id: "other person" (known limit until that computer is updated)'
Check (-not (@($lines | Where-Object { $_ -match 'PC-D' }).Count)) '12 own sessions on the same computer are not reported'

# A person id set by hand in the config wins over the e-mail.
$repoF = Join-Path $Work 'pc-f\wool'
$repoG = Join-Path $Work 'pc-g\wool'
foreach ($x in $repoF, $repoG) { New-TestRepo $x 'https://github.com/example/wool' }
$homeF = Join-Path $Work 'home-f'
$homeG = Join-Path $Work 'home-g'
Write-Config $homeF @{ presenceDir = $presence; personName = 'Mitsos'; personId = 'Team-Person-01'; language = 'en' }
Write-Config $homeG @{ presenceDir = $presence; personName = 'H. K.'; personId = 'team-person-01'; language = 'en' }
Write-GitConfig $homeG 'H. K.' 'third.person@demo-firm.internal'
[void](Invoke-Hook $homeF 'PC-F' @{ hook_event_name = 'SessionStart'; session_id = 'sess-f'; cwd = $repoF })
$r = Invoke-Hook $homeG 'PC-G' @{ hook_event_name = 'SessionStart'; session_id = 'sess-g'; cwd = $repoG }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Check ($msg -match 'You also have an open session' -and $msg -match 'PC-F') '12 person id from the config (upper/lower case differs) joins two names'

# The e-mail of the repository (git config --local) wins over the global one, as in git itself.
$repoH = Join-Path $Work 'pc-h\rook'
New-TestRepo $repoH 'https://github.com/example/rook'
$old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
& git -C $repoH config user.email 'DEMO.person@demo-firm.internal' 2>$null | Out-Null
$ErrorActionPreference = $old
$homeH = Join-Path $Work 'home-h'
Write-Config $homeH @{ presenceDir = $presence; personName = 'D.'; language = 'en' }
Write-GitConfig $homeH 'D.' 'global.other@demo-firm.internal'
[void](Invoke-Hook $homeH 'PC-H' @{ hook_event_name = 'SessionStart'; session_id = 'sess-h'; cwd = $repoH })
$recH = Get-Content -Raw -LiteralPath (Join-Path $rookDir 'PC-H-sess-h.json') | ConvertFrom-Json
Check ($recH.personId -eq $recC.personId) '12 the e-mail of the repository wins over the global e-mail'

# ---------- 13. the rule itself, and the same rule in the app ----------
$env:SYNEDRIA_HOME = $homeD
$env:SYNEDRIA_GITCONFIG = (Join-Path $homeD 'gitconfig')
$env:SYNEDRIA_CLAUDE_SETTINGS = (Join-Path $Work 'claude\settings.json')
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'
$rookId = Split-Path -Leaf $rookDir
$idA = Get-PersonIdFor '' 'Demo.Person@Demo-Firm.internal' $rookId
Check ($idA -eq (Get-PersonIdFor '' '  demo.person@demo-firm.internal ' $rookId) -and $idA -eq $recC.personId) '13 the id does not depend on upper/lower case or spaces of the e-mail'
Check ($idA -ne (Get-PersonIdFor '' 'other.person@demo-firm.internal' $rookId)) '13 another e-mail gives another id'
Check ((Get-PersonIdFor '' '' $rookId) -eq '' -and (Get-PersonIdFor '' 'not an e-mail' $rookId) -eq '') '13 no e-mail: no id'
Check ((Get-PersonIdFor 'My-Own.Id_7' 'demo.person@demo-firm.internal' $rookId) -eq 'my-own.id_7') '13 an id set by hand wins'
Check ((Get-PersonIdFor 'bad id!' 'demo.person@demo-firm.internal' $rookId) -eq $idA) '13 an id with characters that are not allowed is ignored'
# The id is a pseudonym for one project: the same e-mail gives another id in another project, so a
# reader of the shared folder cannot follow one person from project to project with a ready list.
$idOther = Get-PersonIdFor '' 'demo.person@demo-firm.internal' 'r-ffffffffffffffffffffffffffffffff'
Check ($idOther -match '^e-[0-9a-f]{16}$' -and $idOther -ne $idA) '13 the same e-mail gives another id in another project'
Check (Test-SamePerson 'e-1' 'Dorothea' 'e-1' 'Dorothea Parkington') '13 same id, other name: same person'
Check (Test-SamePerson 'e-1' 'Dorothea' 'e-2' ' dorothea ') '13 other id, same name: same person (nothing that matched before stops matching)'
Check (-not (Test-SamePerson 'e-1' 'Dorothea' 'e-2' 'Maria')) '13 other id, other name: another person'
Check (-not (Test-SamePerson 'e-1' 'Dorothea' '' 'Dorothea Parkington')) '13 one side without id, other name: another person'
Check (-not (Test-SamePerson '' '' '' '')) '13 no id and no name: not the same person'
$pres = Get-SynPresence
$rook = @($pres.projects | Where-Object { $_.projectId -eq (Split-Path -Leaf $rookDir) })[0]
$byHost = @{}
foreach ($x in $rook.records) { $byHost[$x.host] = $x }
Check ($byHost['PC-C'].me -eq $true -and $byHost['PC-C'].name -eq 'Dorothea') '13 app: the record of the other computer with the other name is marked as mine'
Check ($byHost['PC-H'].me -eq $true) '13 app: also the record with a third name and the same id'
Check ($byHost['PC-E'].me -eq $false) '13 app: the record of the other person is not mine'
Check ($byHost['PC-OLD1'].me -eq $true -and $byHost['PC-OLD2'].me -eq $false) '13 app: old records without id follow the name'
# The page tells which id is in use and which other names count as "you" because of it.
Check ($pres.person.idSource -eq 'git' -and -not $pres.person.idInvalid) '13 app: the person id in use comes from the git e-mail'
$same = @($pres.person.sameAs)
Check ($same -contains 'Dorothea' -and $same -contains 'D.' -and -not ($same -contains 'Dorothea K.')) "13 app: the other names that count as me are listed ($($same -join ', '))"
Check (-not ($same -match 'parkington')) '13 app: a record with my own name is not listed as another name'

# ---------- 14. an address that many people share by accident gives no person id ----------
foreach ($a in 'you@example.com', 'YOU@EXAMPLE.COM', 'me@mail.example.org', 'john@example.net', 'office@firm.example', 'user@localhost', 'dorothea@WORKPLACE', 'me@pc.local', 'x@nothing.invalid', 'a@b.test') {
  Check ((Get-PersonIdFor '' $a $rookId) -eq '') "14 no person id from the address $a"
}
Check ((Get-PersonIdFor '' 'maria@examplefirm.internal' $rookId) -ne '' -and (Get-PersonIdFor '' 'x@users.noreply.github.com' $rookId) -ne '') '14 a normal address still gives an id'
# Two people who never changed the address of the git tutorial: before, the hook told the second one
# "You also have an open session ... Close the session there".
$repoP1 = Join-Path $Work 'pc-p1\stairs'
$repoP2 = Join-Path $Work 'pc-p2\stairs'
foreach ($x in $repoP1, $repoP2) { New-TestRepo $x 'https://github.com/example/stairs' }
$homeP1 = Join-Path $Work 'home-p1'
$homeP2 = Join-Path $Work 'home-p2'
Write-Config $homeP1 @{ presenceDir = $presence; personName = 'Helga'; language = 'en' }
Write-Config $homeP2 @{ presenceDir = $presence; personName = 'Nikos'; language = 'en' }
Write-GitConfig $homeP1 'Helga' 'you@example.com'
Write-GitConfig $homeP2 'Nikos' 'you@example.com'
[void](Invoke-Hook $homeP1 'PC-HELGA' @{ hook_event_name = 'SessionStart'; session_id = 'sess-p1'; cwd = $repoP1 })
$r = Invoke-Hook $homeP2 'PC-NIKOS' @{ hook_event_name = 'SessionStart'; session_id = 'sess-p2'; cwd = $repoP2 }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Write-Host ('        systemMessage: ' + $msg)
Check ($msg -match 'Helga is already working' -and $msg -match 'PC-HELGA' -and -not ($msg -match 'You also have')) '14 two names, one placeholder e-mail: the message for another person'
Check (-not ([string]$r.json.hookSpecificOutput.additionalContext -match 'same user')) '14 the note for Claude does not say "same user"'
$stairsDir = @(Get-ChildItem -LiteralPath $presence -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'PC-NIKOS-sess-p2.json') })[0].FullName
Check (-not ((Get-Content -Raw -LiteralPath (Join-Path $stairsDir 'PC-NIKOS-sess-p2.json') | ConvertFrom-Json).PSObject.Properties['personId'])) '14 the record carries no person id'
# Two people who commit with one real office address: each sets an own person id (Presence page, Advanced).
$repoQ1 = Join-Path $Work 'pc-q1\beam'
$repoQ2 = Join-Path $Work 'pc-q2\beam'
foreach ($x in $repoQ1, $repoQ2) { New-TestRepo $x 'https://github.com/example/beam' }
$homeQ1 = Join-Path $Work 'home-q1'
$homeQ2 = Join-Path $Work 'home-q2'
$homeQ3 = Join-Path $Work 'home-q3'
Write-Config $homeQ1 @{ presenceDir = $presence; personName = 'Maria'; personId = 'maria-office'; language = 'en' }
Write-Config $homeQ2 @{ presenceDir = $presence; personName = 'Bruno'; personId = 'bruno-office'; language = 'en' }
Write-Config $homeQ3 @{ presenceDir = $presence; personName = 'Bruno'; language = 'en'; codeRoot = (Join-Path $Work 'pc-q2') }
foreach ($h in $homeQ1, $homeQ2, $homeQ3) { Write-GitConfig $h 'Office' 'office@demo-firm.internal' }
[void](Invoke-Hook $homeQ1 'PC-MARIA2' @{ hook_event_name = 'SessionStart'; session_id = 'sess-q1'; cwd = $repoQ1 })
$r = Invoke-Hook $homeQ2 'PC-GIORGOS' @{ hook_event_name = 'SessionStart'; session_id = 'sess-q2'; cwd = $repoQ2 }
$msg = ''
if ($r.json -and $r.json -ne 'INVALID') { $msg = [string]$r.json.systemMessage }
Check ($msg -match 'Maria is already working' -and -not ($msg -match 'You also have')) '14 one office address, an own person id for each: the message for another person'
# Without an own id the shared address makes them one person (known limit): the app must show it.
$env:SYNEDRIA_HOME = $homeQ3
$env:SYNEDRIA_GITCONFIG = (Join-Path $homeQ3 'gitconfig')
[System.IO.File]::WriteAllText((Join-Path $homeQ1 'config.json'), (ConvertTo-Json @{ presenceDir = $presence; personName = 'Maria'; language = 'en' }))
[void](Invoke-Hook $homeQ1 'PC-MARIA2' @{ hook_event_name = 'SessionStart'; session_id = 'sess-q1'; cwd = $repoQ1 })
$pres = Get-SynPresence
Check (@($pres.person.sameAs) -contains 'Maria') '14 app: shared address without own ids: the page lists "Maria" as a name that counts as me'
[System.IO.File]::WriteAllText((Join-Path $homeQ3 'config.json'), (ConvertTo-Json @{ presenceDir = $presence; personName = 'Bruno'; personId = 'no'; language = 'en'; codeRoot = (Join-Path $Work 'pc-q2') }))
$pres = Get-SynPresence
Check ($pres.person.idInvalid -eq $true -and $pres.person.idSource -eq 'git') '14 app: a person id in config.json that is not valid is reported, the git e-mail is used'
[System.IO.File]::WriteAllText((Join-Path $homeQ3 'config.json'), (ConvertTo-Json @{ presenceDir = $presence; personName = 'Bruno'; personId = 'bruno-office'; language = 'en'; codeRoot = (Join-Path $Work 'pc-q2') }))
$pres = Get-SynPresence
Check ($pres.person.idSource -eq 'config' -and -not $pres.person.idInvalid -and -not (@($pres.person.sameAs) -contains 'Maria')) '14 app: with an own person id Maria is another person again'
Remove-Item -LiteralPath (Join-Path $homeQ3 'gitconfig') -Force
[System.IO.File]::WriteAllText((Join-Path $homeQ3 'config.json'), (ConvertTo-Json @{ presenceDir = $presence; personName = 'Bruno'; language = 'en'; codeRoot = (Join-Path $Work 'empty-code') }))
Check ((Get-SynPresence).person.idSource -eq 'none') '14 app: no e-mail in git and no id in the config: no person id in use'

# ---------- 15. the id does not depend on the Windows regional format ----------
# In Turkish and Azeri, "I".ToLower() is a dotless i and "I" does not match [A-Za-z] when case is ignored.
$tr = & {
  $before = [System.Threading.Thread]::CurrentThread.CurrentCulture
  try {
    [System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::GetCultureInfo('tr-TR')
    return @{
      culture = [System.Threading.Thread]::CurrentThread.CurrentCulture.Name
      upper   = (Get-PersonIdFor '' 'DOROTHEA.I@DEMO-FIRM.internal' 'p')
      lower   = (Get-PersonIdFor '' 'dorothea.i@demo-firm.internal' 'p')
      explicit = (Get-PersonIdFor 'TEAM-ID-01' '' 'p')
      key     = (ConvertTo-PersonKey 'DOROTHEA  I.')
      remote  = (Get-NormalizedRemote 'https://GitHub.com/INFO/Wiki.GIT')
    }
  } finally { [System.Threading.Thread]::CurrentThread.CurrentCulture = $before }
}
Check ($tr.culture -eq 'tr-TR') '15 the check ran with the Turkish regional format'
Check ($tr.upper -and $tr.upper -eq $tr.lower -and $tr.lower -eq (Get-PersonIdFor '' 'dorothea.i@demo-firm.internal' 'p')) '15 Turkish format: the same id for upper and lower case, the same as on another computer'
Check ($tr.explicit -eq 'team-id-01') "15 Turkish format: an id set by hand with a capital I is accepted and lower-cased ($($tr.explicit))"
Check ($tr.key -eq 'dorothea i.') '15 Turkish format: the name key is the same as on another computer'
Check ($tr.remote -eq 'https://github.com/info/wiki') '15 Turkish format: the address of the project is the same as on another computer'

# ---------- 16. a session that was open when the hook was updated gets its person id ----------
# The hook state of the previous version has no personId key. Before, such a session kept writing
# records without id until its next SessionStart.
$env:SYNEDRIA_HOME = $homeD
$env:SYNEDRIA_GITCONFIG = (Join-Path $homeD 'gitconfig')
$r = Invoke-Hook $homeD 'PC-D' @{ hook_event_name = 'SessionStart'; session_id = 'sess-up'; cwd = $repoD }
$stUp = Join-Path $homeD 'hookstate\sess-up.json'
$st = Get-Content -Raw -LiteralPath $stUp | ConvertFrom-Json
$st.PSObject.Properties.Remove('personId')
$old = [DateTime]::UtcNow.AddMinutes(-20).ToString('o')
$st.lastCheck = $old; $st.lastWrite = $old
$st.warned = @()
[System.IO.File]::WriteAllText($stUp, ($st | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
$recUp = Join-Path $rookDir 'PC-D-sess-up.json'
[System.IO.File]::WriteAllText($recUp, '{"v":1,"name":"Dorothea Parkington","host":"PC-D","sessionId":"sess-up","project":"rook","lastSeen":"' + $old + '"}')
$r = Invoke-Hook $homeD 'PC-D' @{ hook_event_name = 'UserPromptSubmit'; session_id = 'sess-up'; cwd = $repoD; prompt = 'x' }
$rec = Get-Content -Raw -LiteralPath $recUp | ConvertFrom-Json
$st = Get-Content -Raw -LiteralPath $stUp | ConvertFrom-Json
Check ($r.code -eq 0 -and -not $r.err.Trim()) '16 old state file, next prompt: exit 0, no error'
Check ($rec.personId -eq $recC.personId) '16 the record of the open session now carries the person id'
Check ($st.personId -eq $recC.personId) '16 the state of the open session now holds the person id'
$lines = @()
if ($r.json -and $r.json -ne 'INVALID') { $lines = @(([string]$r.json.systemMessage) -split "`n") }
Check (@($lines | Where-Object { $_ -match 'You also have' -and $_ -match 'PC-C' }).Count -eq 1 -and -not (@($lines | Where-Object { $_ -match 'Dorothea is already working' -and $_ -match 'computer PC-C ' }).Count)) '16 the open session gets the "self" text for the other computer of the same person'
# A folder without git: the state gets the key too, so the fast exit on every later prompt stays.
[void](Invoke-Hook $homeD 'PC-D' @{ hook_event_name = 'SessionStart'; session_id = 'sess-nr'; cwd = $noRepo })
$stNr = Join-Path $homeD 'hookstate\sess-nr.json'
$rawNr = Get-Content -Raw -LiteralPath $stNr
Check ($rawNr -match '"personId":""' -and $rawNr -match '"noRepo":true') '16 folder without git: the state holds an empty person id'
$stamp = (Get-Item -LiteralPath $stNr).LastWriteTimeUtc
Start-Sleep -Milliseconds 60
$r = Invoke-Hook $homeD 'PC-D' @{ hook_event_name = 'UserPromptSubmit'; session_id = 'sess-nr'; cwd = $noRepo; prompt = 'x' }
Check ($r.code -eq 0 -and -not $r.out.Trim() -and (Get-Item -LiteralPath $stNr).LastWriteTimeUtc -eq $stamp) '16 folder without git: the next prompt still leaves at once (state not written again)'

# ---------- 17. the e-mail is read the way git reads its config files ----------
$gc = Join-Path $Work 'gitcfg'
New-Item -ItemType Directory -Force -Path $gc | Out-Null
function Write-Cfg([string]$name, [string]$text) {
  $f = Join-Path $gc $name
  [System.IO.File]::WriteAllText($f, $text, (New-Object System.Text.UTF8Encoding($false)))
  return $f
}
$f1 = Write-Cfg 'comment.gitconfig' "[user] # me`n`tname = Anna B ; home`n`temail = a@demo-firm.internal # work`n"
Check ((Get-GitConfigLast $f1 '^\[user\]$' 'email' '' 0) -eq 'a@demo-firm.internal') '17 a comment after the value and after [user] is not part of the e-mail'
Check ((Get-GitConfigLast $f1 '^\[user\]$' 'name' '' 0) -eq 'Anna B') '17 the same for the name'
Check ((Get-GitConfigValue $f1 '^\[user\]$' 'email') -eq 'a@demo-firm.internal') '17 the simple reader strips the comment too'
$f2 = Write-Cfg 'quoted.gitconfig' "[User]`n`tEmail = `"b@demo-firm.internal`"   `n[remote `"origin`"]`n`turl = `"https://github.com/example/a#b`" ; note`n"
Check ((Get-GitConfigLast $f2 '^\[user\]$' 'email' '' 0) -eq 'b@demo-firm.internal') '17 quotes and upper case in the section and key names'
Check ((Get-GitConfigValue $f2 '^\[remote\s+"origin"\]$' 'url') -eq 'https://github.com/example/a#b') '17 a # inside quotes stays in the value'
$f3 = Write-Cfg 'last.gitconfig' "[user]`n`temail = first@demo-firm.internal`n[core]`n`teditor = x`n[user]`n`temail = last@demo-firm.internal`n"
Check ((Get-GitConfigLast $f3 '^\[user\]$' 'email' '' 0) -eq 'last@demo-firm.internal') '17 the last value wins, as in git'
[void](Write-Cfg 'inc.gitconfig' "[user]`n`temail = inc@demo-firm.internal`n")
$f4 = Write-Cfg 'main.gitconfig' "[user]`n`tname = Main`n[include]`n`tpath = inc.gitconfig`n"
Check ((Get-GitConfigLast $f4 '^\[user\]$' 'email' '' 0) -eq 'inc@demo-firm.internal') '17 an e-mail that is only in an [include] file is found'
$workGit = (Join-Path $Work 'gitcfg\work\proj\.git')
$homeGit = (Join-Path $Work 'gitcfg\home\proj\.git')
[void](Write-Cfg 'work.gitconfig' "[user]`n`temail = work@demo-firm.internal`n")
$f5 = Write-Cfg 'if.gitconfig' ("[user]`n`temail = private@demo-firm.internal`n[includeIf `"gitdir/i:" + ((Join-Path $Work 'gitcfg\work').Replace('\', '/')) + "/`"]`n`tpath = ./work.gitconfig`n")
Check ((Get-GitConfigLast $f5 '^\[user\]$' 'email' $workGit 0) -eq 'work@demo-firm.internal') '17 includeIf gitdir: the work e-mail inside the work folder'
Check ((Get-GitConfigLast $f5 '^\[user\]$' 'email' $homeGit 0) -eq 'private@demo-firm.internal') '17 includeIf gitdir: the private e-mail outside the work folder'
$f6 = Write-Cfg 'loop.gitconfig' "[include]`n`tpath = loop.gitconfig`n[user]`n`temail = loop@demo-firm.internal`n"
Check ((Get-GitConfigLast $f6 '^\[user\]$' 'email' '' 0) -eq 'loop@demo-firm.internal') '17 a file that includes itself does not hang'
Check ($null -eq (Get-GitConfigLast (Join-Path $gc 'missing.gitconfig') '^\[user\]$' 'email' '' 0)) '17 a file that is not there gives nothing'
# The same answers as git itself (when git is installed).
$old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
$gitSays = [string](& git config --file $f1 --get user.email 2>$null)
$gitInc = [string](& git config --file $f4 --includes --get user.email 2>$null)
$ErrorActionPreference = $old
if ($gitSays) {
  Check ($gitSays.Trim() -eq 'a@demo-firm.internal' -and $gitInc.Trim() -eq 'inc@demo-firm.internal') '17 git itself reads the same values from these files'
}
# The global files: GIT_CONFIG_GLOBAL, else <profile>\.config\git\config and then <profile>\.gitconfig.
$savedGc = $env:SYNEDRIA_GITCONFIG; $savedProfile = $env:USERPROFILE; $savedGlobal = $env:GIT_CONFIG_GLOBAL; $savedXdg = $env:XDG_CONFIG_HOME
try {
  $env:SYNEDRIA_GITCONFIG = ''
  $env:XDG_CONFIG_HOME = ''
  $env:GIT_CONFIG_GLOBAL = $f3
  Check ((Get-GitUserValue 'email' '' '') -eq 'last@demo-firm.internal') '17 GIT_CONFIG_GLOBAL names the global file'
  $env:GIT_CONFIG_GLOBAL = ''
  $prof = Join-Path $Work 'gitcfg\profile'
  New-Item -ItemType Directory -Force -Path (Join-Path $prof '.config\git') | Out-Null
  $env:USERPROFILE = $prof
  [System.IO.File]::WriteAllText((Join-Path $prof '.config\git\config'), "[user]`n`temail = xdg@demo-firm.internal`n`tname = Xdg Name`n")
  Check ((Get-GitUserValue 'email' '' '') -eq 'xdg@demo-firm.internal') '17 the e-mail in <profile>\.config\git\config is found'
  [System.IO.File]::WriteAllText((Join-Path $prof '.gitconfig'), "[user]`n`temail = home@demo-firm.internal`n")
  Check ((Get-GitUserValue 'email' '' '') -eq 'home@demo-firm.internal' -and (Get-GitUserValue 'name' '' '') -eq 'Xdg Name') '17 <profile>\.gitconfig wins over it, value by value'
  Check ((Get-GitUserValue 'email' (Join-Path $repoH '.git') '') -eq 'DEMO.person@demo-firm.internal') '17 the config of the repository wins over the global files'
} finally {
  $env:SYNEDRIA_GITCONFIG = $savedGc; $env:USERPROFILE = $savedProfile; $env:GIT_CONFIG_GLOBAL = $savedGlobal; $env:XDG_CONFIG_HOME = $savedXdg
}

Write-Host ''
Write-Host "hook.log (office):"
Get-Content -LiteralPath (Join-Path $homeA 'logs\hook.log') | Select-Object -Last 6 | ForEach-Object { Write-Host "  $_" }
Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
