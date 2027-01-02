# test-settings.ps1 - install/uninstall of the presence hooks and the Remote Control toggle,
# on a synthetic settings.json in -Work. Never touches your real ~/.claude/settings.json.
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-settings.ps1 [-Work C:\temp\syn-test]

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-settings'))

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
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$settings = Join-Path $Work 'claude\settings.json'
New-Item -ItemType Directory -Force -Path (Split-Path $settings) | Out-Null
$env:SYNEDRIA_HOME = Join-Path $Work 'home'
$env:SYNEDRIA_CLAUDE_SETTINGS = $settings
# Keep the presence folder inside -Work (the default would be a folder in the real user profile).
New-Item -ItemType Directory -Force -Path $env:SYNEDRIA_HOME | Out-Null
[System.IO.File]::WriteAllText((Join-Path $env:SYNEDRIA_HOME 'config.json'), ('{"presenceDir":"' + (Join-Path $Work 'presence').Replace('\', '\\') + '"}'))

foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'

$greek = -join ([char[]](0x0394, 0x03bf, 0x03ba, 0x03b9, 0x03bc, 0x03ae))
$original = @'
{
  "$schema": "https://json.schemastore.org/claude-code-settings.json",
  "env": { "MY_VAR": "1", "PATH_HINT": "C:\\Tools\\bin" },
  "model": "opus",
  "permissions": { "allow": ["Bash(git status:*)"], "deny": [], "ask": ["Bash(rm:*)", "Write"] },
  "hooks": {
    "SessionStart": [ { "matcher": "startup", "hooks": [ { "type": "command", "command": "echo other-tool" } ] } ],
    "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "bash ~/check.sh", "timeout": 30 } ] } ]
  },
  "statusLine": { "type": "command", "command": "node status.js", "padding": 0 },
  "note": "GREEK",
  "ratio": 1.5,
  "big": 12345678901,
  "skipWorkflowUsageWarning": true,
  "nothing": null
}
'@.Replace('GREEK', $greek)
[System.IO.File]::WriteAllText($settings, $original, (New-Object System.Text.UTF8Encoding($false)))
$canonOriginal = ConvertTo-SynJson (ConvertFrom-Json $original) -Compress

function Get-Ours($obj, $ev) {
  return @(@($obj.hooks.$ev) | ForEach-Object { @($_.hooks) } | Where-Object { $_.command -match 'synedria-presence\.ps1' })
}

# ---------- install ----------
$r = Install-SynPresenceHooks -RepoDir $repo
Check ([bool]$r.ok) 'install returns ok'
Check ([bool]($r.backup -and (Test-Path -LiteralPath $r.backup))) 'install made a backup in home\backups'
$bytes = [System.IO.File]::ReadAllBytes($settings)
Check (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB)) 'settings.json written without BOM'
$after = ConvertFrom-Json ([System.IO.File]::ReadAllText($settings, [System.Text.Encoding]::UTF8))
foreach ($ev in 'SessionStart', 'UserPromptSubmit', 'Stop', 'SessionEnd') {
  Check (@(Get-Ours $after $ev).Count -eq 1) "install: exactly one Synedria hook in $ev"
}
Check (@($after.hooks.SessionStart)[0].hooks[0].command -eq 'echo other-tool') 'install: the other SessionStart hook stays, first'
Check (@($after.hooks.PreToolUse)[0].hooks[0].command -eq 'bash ~/check.sh') 'install: PreToolUse hook untouched'
Check ((Get-Ours $after 'UserPromptSubmit')[0].async -eq $true -and (Get-Ours $after 'Stop')[0].async -eq $true) 'install: UserPromptSubmit and Stop are async'
Check (-not ((Get-Ours $after 'SessionStart')[0].PSObject.Properties['async'])) 'install: SessionStart is not async'
Check ($after.note -eq $greek -and $after.ratio -eq 1.5 -and $after.big -eq 12345678901 -and $after.skipWorkflowUsageWarning -eq $true) 'install: other values kept (Greek text, 1.5, big number, bool)'
Check (@($after.permissions.allow).Count -eq 1 -and @($after.permissions.deny).Count -eq 0) 'install: one-item and empty arrays kept as arrays'
Check ($after.PSObject.Properties['$schema'] -and $after.PSObject.Properties['nothing']) 'install: $schema and null keys kept'
$cmd = (Get-Ours $after 'SessionStart')[0].command
Check ($cmd -match '^powershell\.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "[^"\\]+/hooks/synedria-presence\.ps1"$') "install: command uses forward slashes: $cmd"
Check (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'hooks\synedria-presence.ps1')) 'install: hook script copied to home\hooks'
Check (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'locales\el.json')) 'install: locales copied to home\locales'
$cfg = Get-SynConfig
Check ([bool]$cfg.personName -and [bool]$cfg.presenceDir) "install: config has personName ($($cfg.personName)) and presenceDir"
$st = Get-SynPresenceHookState
Check ($st.installed -and $st.scriptCurrent -and $st.otherHooks -eq 2) 'hook state: installed, script current, 2 other hooks seen'

# ---------- install twice = same result ----------
$r = Install-SynPresenceHooks -RepoDir $repo
$after2 = ConvertFrom-Json ([System.IO.File]::ReadAllText($settings, [System.Text.Encoding]::UTF8))
Check (@(Get-Ours $after2 'SessionStart').Count -eq 1 -and @($after2.hooks.SessionStart).Count -eq 2) 'second install: still one Synedria hook, no duplicates'

# ---------- uninstall ----------
$r = Uninstall-SynPresenceHooks
Check ([bool]$r.ok -and (Test-Path -LiteralPath $r.backup)) 'uninstall returns ok with a backup'
$canonAfter = ConvertTo-SynJson (ConvertFrom-Json ([System.IO.File]::ReadAllText($settings, [System.Text.Encoding]::UTF8))) -Compress
Check ($canonAfter -eq $canonOriginal) 'uninstall: settings.json has the same content as before install'
if ($canonAfter -ne $canonOriginal) { Write-Host $canonOriginal; Write-Host $canonAfter }
Check (-not (Get-SynPresenceHookState).installed) 'hook state: not installed'

# ---------- Remote Control toggle ----------
$r = Set-SynRemoteControl $true
$o = ConvertFrom-Json ([System.IO.File]::ReadAllText($settings, [System.Text.Encoding]::UTF8))
Check ([bool]$r.ok -and $o.remoteControlAtStartup -eq $true) 'remote control on: key = true'
Check ([bool]($r.backup -and (Test-Path -LiteralPath $r.backup))) 'remote control on: backup made'
Check ((Get-SynRemoteControlState).value -eq $true) 'remote control state reads true'
Remove-SynProp $o 'remoteControlAtStartup'
Check ((ConvertTo-SynJson $o -Compress) -eq $canonOriginal) 'remote control on: all other keys unchanged'
$r = Set-SynRemoteControl $false
$canonOff = ConvertTo-SynJson (ConvertFrom-Json ([System.IO.File]::ReadAllText($settings, [System.Text.Encoding]::UTF8))) -Compress
Check ([bool]$r.ok -and $canonOff -eq $canonOriginal) 'remote control off: key removed, file content as original'
Check ($null -eq (Get-SynRemoteControlState).value) 'remote control state reads not set'

# ---------- invalid JSON: refuse, do not touch ----------
[System.IO.File]::WriteAllText($settings, '{ "model": "opus", ', (New-Object System.Text.UTF8Encoding($false)))
$h1 = (Get-FileHash -LiteralPath $settings).Hash
$r = Install-SynPresenceHooks -RepoDir $repo
Check ((-not $r.ok) -and $r.message.key -eq 'presence.err.invalidSettings') 'invalid settings.json: install refuses'
Check ((Get-FileHash -LiteralPath $settings).Hash -eq $h1) 'invalid settings.json: file unchanged'
$r = Set-SynRemoteControl $true
Check ((-not $r.ok) -and (Get-FileHash -LiteralPath $settings).Hash -eq $h1) 'invalid settings.json: remote control refuses, file unchanged'
# The JSON reader of PowerShell 5.1 puts the whole file in its error text: nothing of the file may reach the page or a log.
$token = 'sk-ant-FAKE-TOKEN-0123456789'
$good = [System.IO.File]::ReadAllText($settings)
foreach ($bad in ('{"env":{"ANTHROPIC_API_KEY":"' + $token + '"},'), ('{"env":{"ANTHROPIC_API_KEY" "' + $token + '"}}'), ('"' + $token + '"'), ($token + ' {}')) {
  [System.IO.File]::WriteAllText($settings, $bad)
  $rc = Get-SynRemoteControlState
  $all = @((Install-SynPresenceHooks -RepoDir $repo), (Uninstall-SynPresenceHooks), (Set-SynRemoteControl $true), $rc, (Get-SynPresenceHookState), (Read-SynClaudeSettings))
  Check (-not (ConvertTo-SynJson $all).Contains('FAKE') -and $all[0].message.vars.error -cmatch '^[A-Za-z]+\z' -and $all[2].message.vars.error -cmatch '^[A-Za-z]+\z') 'broken settings.json with a token: no answer has a part of the file'
  Check ($rc.valid -or $rc.error -cmatch '^[A-Za-z]+\z') 'broken settings.json with a token: the Status page gets only the kind of the error'
}
# The same when the file does not read back after writing. The server writes the text of this error in server.log.
[System.IO.File]::WriteAllText($settings, '{}')
$writer = ${function:ConvertTo-SynJson}
$said = ''
function ConvertTo-SynJson { return ('{"k":"' + $token) }
try { Write-SynClaudeSettings $settings ([pscustomobject]@{}) '' } catch { $said = $_.Exception.Message } finally { ${function:ConvertTo-SynJson} = $writer }
Check ($said -match 'did not validate' -and -not $said.Contains('FAKE')) 'settings.json that does not read back: the error has no part of the file'
$logged = ''
foreach ($f in @(Get-ChildItem -LiteralPath (Get-SynSubDir 'logs') -File)) { $logged += [System.IO.File]::ReadAllText($f.FullName) }
Check (-not $logged.Contains('FAKE')) 'no log has a part of settings.json'
[System.IO.File]::WriteAllText($settings, $good)

# ---------- no settings.json: create, then uninstall leaves {} ----------
Remove-Item -LiteralPath $settings
$r = Install-SynPresenceHooks -RepoDir $repo
Check ([bool]$r.ok -and (Test-Path -LiteralPath $settings)) 'missing settings.json: install creates it'
$r = Uninstall-SynPresenceHooks
$o = ConvertFrom-Json ([System.IO.File]::ReadAllText($settings, [System.Text.Encoding]::UTF8))
Check (@($o.PSObject.Properties).Count -eq 0) 'then uninstall leaves an empty object'

# ---------- config.json that cannot be read: never written over (G) ----------
$cfgFile = Get-SynConfigPath
$cfgGood = [System.IO.File]::ReadAllText($cfgFile)
# The usual mistake of a manual edit: one backslash in a path.
$brokenText = '{ "personName": "Ada", "presenceDir": "P:\shared", "codeRoot": "D:\Projects", "serverHost": "macserver" }'
[System.IO.File]::WriteAllText($cfgFile, $brokenText)
$hBefore = (Get-FileHash -LiteralPath $cfgFile -Algorithm SHA256).Hash
Check (Test-SynConfigBroken) 'broken config.json: seen as broken'
$r = Set-SynConfigFromBody ([pscustomobject]@{ language = 'el' })
Check ((Get-FileHash -LiteralPath $cfgFile -Algorithm SHA256).Hash -eq $hBefore) 'broken config.json: saving the language does not write over it (same SHA-256)'
Check ([bool]$r.broken -and $r.backup -and (Test-Path -LiteralPath $r.backup) -and [System.IO.File]::ReadAllText($r.backup) -eq $brokenText) 'broken config.json: the answer says so, and a copy is in the backups folder'
Save-SynConfig (Get-SynConfig)
Check ((Get-FileHash -LiteralPath $cfgFile -Algorithm SHA256).Hash -eq $hBefore) 'broken config.json: Save-SynConfig writes nothing'
Check (@(Get-ChildItem -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'backups') -Filter 'config-broken-*.json').Count -eq 1) 'broken config.json: one copy per content, not one per save'
# The other actions that save must not answer "ok" (they would save nothing).
$r = Set-SynServerSettings ([pscustomobject]@{ host = 'macserver' })
Check ((-not $r.ok) -and $r.message.key -eq 'config.err.broken' -and $r.message.vars.backup) 'broken config.json: the server settings are refused with the reason'
$newDir = Join-Path $Work 'shared-new'
$r = Test-SynPresenceFolder $newDir $true
Check ((-not $r.ok) -and $r.message.key -eq 'config.err.broken' -and -not (Test-Path -LiteralPath $newDir)) 'broken config.json: the folder step of the setup is refused, no folder made'
$hSet = ''
if (Test-Path -LiteralPath $settings) { $hSet = (Get-FileHash -LiteralPath $settings).Hash }
$r = Install-SynPresenceHooks -RepoDir $repo
$hSet2 = ''
if (Test-Path -LiteralPath $settings) { $hSet2 = (Get-FileHash -LiteralPath $settings).Hash }
Check ((-not $r.ok) -and $r.message.key -eq 'config.err.broken' -and $hSet -eq $hSet2) 'broken config.json: the presence check is not installed, settings.json as it was'
Check ((Get-FileHash -LiteralPath $cfgFile -Algorithm SHA256).Hash -eq $hBefore) 'broken config.json: still the same file after the three'
# No copy could be made (a file is in the place of the backups folder): the message does not claim one.
$bkDir = Join-Path $env:SYNEDRIA_HOME 'backups'
$bkAside = Join-Path $env:SYNEDRIA_HOME 'backups-aside'
Move-Item -LiteralPath $bkDir -Destination $bkAside
[System.IO.File]::WriteAllText($bkDir, 'not a folder')
$bm = Get-SynConfigBrokenMessage
Check ($bm.key -eq 'config.err.brokenNoCopy' -and -not $bm.vars.backup) 'broken config.json and no copy possible: the message says so'
Remove-Item -LiteralPath $bkDir -Force
Move-Item -LiteralPath $bkAside -Destination $bkDir
[System.IO.File]::WriteAllText($cfgFile, $cfgGood)
Check (-not (Test-SynConfigBroken)) 'a good config.json is not broken'
$r = Set-SynConfigFromBody ([pscustomobject]@{ language = 'el' })
Check ((-not $r.broken) -and (Get-SynConfig).language -eq 'el') 'a good config.json is saved as before'

# ---------- the folder of the projects, from the field on the Status page ----------
$projDir = Join-Path $Work 'My Projects'
New-Item -ItemType Directory -Force -Path $projDir | Out-Null
$r = Set-SynConfigFromBody ([pscustomobject]@{ codeRoot = ($projDir + '\') })
Check (@($r.rejected).Count -eq 0 -and (Get-SynConfig).codeRoot -eq $projDir) 'codeRoot: an existing folder is saved (without the last backslash)'
foreach ($bad in @((Join-Path $Work 'no-such-folder'), 'relative\folder', '')) {
  $r = Set-SynConfigFromBody ([pscustomobject]@{ codeRoot = $bad })
  Check (@($r.rejected) -contains 'codeRoot' -and (Get-SynConfig).codeRoot -eq $projDir) ("codeRoot: '" + $bad + "' is refused, the folder stays")
}

# ---------- move to the server: messages written after the package was made; the list for GitHub ----------
$proj = Join-Path $Work 'projects'
$hist = Join-Path $proj 'C--dev-rook'
New-Item -ItemType Directory -Force -Path $hist | Out-Null
$ids = @('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', '33333333-3333-4333-8333-333333333333')
$mfiles = @()
foreach ($i in $ids) {
  [System.IO.File]::WriteAllText((Join-Path $hist ($i + '.jsonl')), "{}`n")
  $mfiles += [pscustomobject]@{ path = ('projects/C--dev-rook/' + $i + '.jsonl'); bytes = 3; kind = 'transcript' }
}
$man = [pscustomobject]@{ source = [pscustomobject]@{ projectsRoot = $proj }; files = $mfiles }
Check (@(Get-SynGrownSessions $man).Count -eq 0) 'conversations with the size of the package: none has grown'
[System.IO.File]::AppendAllText((Join-Path $hist ($ids[1] + '.jsonl')), "{}`n")
[System.IO.File]::Delete((Join-Path $hist ($ids[2] + '.jsonl')))
$g = @(Get-SynGrownSessions $man)
Check ($g.Count -eq 1 -and $g[0] -eq $ids[1]) 'a message written after the package was made: only that conversation (a file that is gone is not named)'
Check (@(Get-SynGrownSessions $null).Count -eq 0) 'no manifest: an empty answer, no error'
[System.IO.File]::AppendAllText((Join-Path $hist ($ids[0] + '.jsonl')), '{"type":"last-prompt","lastPrompt":"x","sessionId":"s"}' + "`n" + '{"type":"cost-state","totalCostUSD":1,"sessionId":"s"}' + "`n")
$g = @(Get-SynGrownSessions $man)
Check ($g.Count -eq 1 -and $g[0] -eq $ids[1]) 'Claude was only closed after the package was made: that conversation did not change'
$lock = New-Object System.IO.FileStream((Join-Path $hist ($ids[0] + '.jsonl')), [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
try { $g = @(Get-SynGrownSessions $man) } finally { $lock.Dispose() }
Check ($g -contains $ids[0]) 'a file that is there but cannot be read counts as changed, never as safe'
# A path over 260 characters, with one more line than the package.
$longDir = 'C--dev-' + ('x' * 200)
$longHist = Get-SynXLongPath (Join-Path $proj $longDir)
[void][System.IO.Directory]::CreateDirectory($longHist)
[System.IO.File]::WriteAllText(($longHist + '\' + $ids[0] + '.jsonl'), "{}`n{}`n")
$man2 = [pscustomobject]@{ source = [pscustomobject]@{ projectsRoot = $proj }; files = @([pscustomobject]@{ path = ('projects/' + $longDir + '/' + $ids[0] + '.jsonl'); bytes = 3; kind = 'transcript' }) }
Check (@(Get-SynGrownSessions $man2).Count -eq 1) 'a path over 260 characters: the change is seen'
$man2.files[0].bytes = 6
Check (@(Get-SynGrownSessions $man2).Count -eq 0) 'a path over 260 characters with the size of the package: not changed'
[System.IO.Directory]::Delete($longHist, $true)

# The list for the page is short, the total is right.
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("=== rook`n")
for ($i = 0; $i -lt 30000; $i++) { [void]$sb.Append("LIST`trook`twip/main`tf$i`n") }
[void]$sb.Append("LIST`trook`tmain`ta.txt`nCOUNT`trook`t2`nRESULT blocked t/x`n")
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$short = (Get-SynShortPushText $sb.ToString()).Split("`n")
$sw.Stop()
Check (@($short | Where-Object { $_.StartsWith("LIST`t") }).Count -eq 201 -and $short -contains "MORE`tLIST`trook`twip/main`t29800" -and $short -contains "COUNT`trook`t2" -and $short -contains 'RESULT blocked t/x') 'a list of 30000 files: 200 names per branch and the number of the others'
Check ($sw.ElapsedMilliseconds -lt 5000) "a list of 30000 files is shortened in a moment ($($sw.ElapsedMilliseconds) ms)"

$scan = New-SynJobId
$sj = [ordered]@{ id = $scan; phase = 'scan'; state = 'done'; sourceRoot = 'C:\dev' }
Write-SynJob $sj
Check ((Get-SynApprovedPushList $scan 'C:\dev') -eq '') 'upload list: a scan without a list gives nothing'
$planFile = Join-Path (Get-SynJobDir $scan) 'push-plan.out'
[System.IO.File]::WriteAllText($planFile, "=== rook`nLIST`trook`tmain`ta.txt`n")
Check ((Get-SynApprovedPushList $scan 'c:\dev') -eq $planFile) 'upload list: the list of that scan'
Check ((Get-SynApprovedPushList $scan 'D:\other') -eq '' -and (Get-SynApprovedPushList '' 'C:\dev') -eq '' -and (Get-SynApprovedPushList '..\x' 'C:\dev') -eq '') 'upload list: another folder, no id or a bad id give nothing'
$sj['pushPlanError'] = 'server.push.noBash'
Write-SynJob $sj
Check ((Get-SynApprovedPushList $scan 'C:\dev') -eq '') 'upload list: a scan whose list failed gives nothing'

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
