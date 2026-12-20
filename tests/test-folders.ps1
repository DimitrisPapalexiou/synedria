# test-folders.ps1 - the default presence folder and the search for a shared folder that is already in use.
# Touches nothing outside -Work. No cloud drive is read: the "cloud roots" are folders in -Work.
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-folders.ps1 [-Work C:\temp\syn-test]

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-folders'))

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$hook = Join-Path $repo 'hooks\presence.ps1'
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
$env:SYNEDRIA_HOME = Join-Path $Work 'home'
$env:SYNEDRIA_CLAUDE_SETTINGS = Join-Path $Work 'claude\settings.json'
New-Item -ItemType Directory -Force -Path $env:SYNEDRIA_HOME | Out-Null

foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'

function New-Dir([string]$p) { New-Item -ItemType Directory -Force -Path $p | Out-Null; return $p }
function New-Record([string]$presenceDir, [string]$name, [DateTime]$whenUtc) {
  $d = New-Dir (Join-Path $presenceDir 'r-0123456789abcdef0123456789abcdef')
  $f = Join-Path $d ($name + '.json')
  [System.IO.File]::WriteAllText($f, '{"v":1,"name":"Test","host":"PC-X","sessionId":"s","lastSeen":"' + $whenUtc.ToString('o') + '"}')
  (Get-Item -LiteralPath $f).LastWriteTimeUtc = $whenUtc
  (Get-Item -LiteralPath $d).LastWriteTimeUtc = $whenUtc
}

# ---------- 1. the default is a folder of this computer, never a guess about a cloud drive ----------
$def = Get-SynDefaultPresenceDir
Check ($def -eq (Join-Path $env:USERPROFILE 'Synedria\presence')) "1 default presence folder is inside the user profile: $def"
Check (([System.IO.Path]::GetDirectoryName($def)) -ne ([System.IO.Path]::GetPathRoot($def))) '1 default is not a folder at the root of a drive'
Check ((Get-SynConfig).presenceDir -eq $def) '1 config without presenceDir gets the default'
$explicit = 'P:\_synedria-presence'
[System.IO.File]::WriteAllText((Join-Path $env:SYNEDRIA_HOME 'config.json'), ('{"presenceDir":"' + $explicit.Replace('\', '\\') + '"}'))
Check ((Get-SynConfig).presenceDir -eq $explicit) '1 a config that already holds a folder keeps it (old configs unchanged)'
Remove-Item -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'config.json') -Force
foreach ($src in 'app\lib\common.ps1', 'hooks\presence.ps1') {
  $t = [System.IO.File]::ReadAllText((Join-Path $repo $src))
  Check (-not ($t -match "=\s*'[A-Za-z]:\\\\_synedria-presence'") -and -not ($t -match "return\s+'[A-Za-z]:\\\\_synedria-presence'")) "1 $src does not set a folder at the root of a drive"
}

# ---------- 2. the hook without a chosen folder writes inside the user profile (here: a temp profile) ----------
$fakeProfile = New-Dir (Join-Path $Work 'profile')
$hookHome = New-Dir (Join-Path $Work 'hook-home')
[System.IO.File]::WriteAllText((Join-Path $hookHome 'config.json'), '{"personName":"Test","debug":true}')
$repoDir = New-Dir (Join-Path $Work 'code\demo')
$old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
& git -C $repoDir init -q 2>$null | Out-Null
& git -C $repoDir remote add origin 'https://github.com/example/demo' 2>$null | Out-Null
$ErrorActionPreference = $old
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = 'powershell.exe'
$psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $hook + '"'
$psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true
$psi.EnvironmentVariables['SYNEDRIA_HOME'] = $hookHome
$psi.EnvironmentVariables['USERPROFILE'] = $fakeProfile
$psi.EnvironmentVariables['COMPUTERNAME'] = 'PC-TEST'
$p = [System.Diagnostics.Process]::Start($psi)
$p.StandardInput.Write((ConvertTo-Json -Compress @{ hook_event_name = 'SessionStart'; session_id = 'sess-def'; cwd = $repoDir }))
$p.StandardInput.Close()
[void]$p.StandardOutput.ReadToEnd(); $p.WaitForExit()
$recs = @(Get-ChildItem -LiteralPath (Join-Path $fakeProfile 'Synedria\presence') -Recurse -Filter 'PC-TEST-sess-def.json' -ErrorAction SilentlyContinue)
Check ($p.ExitCode -eq 0 -and $recs.Count -eq 1) '2 hook without a chosen folder: record inside <profile>\Synedria\presence'

# ---------- 3. search for an existing shared folder (bounded, read-only) ----------
$cloud = New-Dir (Join-Path $Work 'cloud')
New-Dir (Join-Path $cloud 'photos\2026\trip') | Out-Null
$deep = New-Dir (Join-Path $cloud '_us\app\synedria\_synedria-presence')
$tooDeep = New-Dir (Join-Path $cloud 'a\b\c\d\_synedria-presence')
$hidden = New-Dir (Join-Path $cloud '.cache\_synedria-presence')
$found = Find-SynPresenceFolders $cloud
$paths = @($found | ForEach-Object { [string]$_.path })
Check ($paths -contains $deep) '3 a folder 4 levels below the root is found'
Check (-not ($paths -contains $tooDeep)) '3 a folder 5 levels below the root is not searched'
Check (-not ($paths -contains $hidden)) '3 folders that start with a dot are skipped'
$none = Find-SynPresenceFolders (Join-Path $Work 'no-such-root')
Check ($none.Count -eq 0) '3 a root that is not there gives nothing'
$few = Find-SynPresenceFolders $cloud 4 1 1500
Check (@($few).Count -eq 0) '3 the limit on listed folders ends the search (1 folder listed: nothing found, no error)'
Check (-not (Get-ChildItem -LiteralPath $deep -Force)) '3 the search wrote nothing into the folder it found'

# ---------- 4. candidates: a folder that is already in use wins ----------
$empty = New-Dir (Join-Path $Work 'cloud-empty')
$roots = @(
  @{ id = 'gone'; root = (Join-Path $Work 'cloud-gone'); hint = 'X:\' },
  @{ id = 'empty'; root = $empty; hint = $empty },
  @{ id = 'used'; root = $cloud; hint = $cloud }
)
$c = Get-SynFolderCandidates -Roots $roots
Check ($c.Count -eq 3) '4 one candidate per root'
Check (-not $c[0].exists -and -not $c[0].path) '4 root that is not there: not offered'
Check ($c[1].exists -and $c[1].path -eq (Join-Path $empty '_synedria-presence') -and -not $c[1].pathExists -and -not $c[1].inUse) '4 empty cloud: <root>\_synedria-presence, marked "will be created"'
Check ($c[2].path -eq $deep -and $c[2].pathExists -and -not $c[2].inUse) '4 nothing in use: the existing folder is proposed, not a new one at the root'
Check (-not (Test-Path -LiteralPath (Join-Path $empty '_synedria-presence'))) '4 listing the candidates created no folder'

$direct = New-Dir (Join-Path $cloud '_synedria-presence')
$c = Get-SynFolderCandidates -Roots $roots
Check ($c[2].path -eq $direct) '4 two empty folders: the one directly under the root'
$proj = New-Dir (Join-Path $deep 'r-0123456789abcdef0123456789abcdef')
(Get-Item -LiteralPath $proj).LastWriteTimeUtc = [DateTime]::UtcNow.AddDays(-1)
$c = Get-SynFolderCandidates -Roots $roots
Check ($c[2].path -eq $deep -and $c[2].inUse) '4 a folder with a project subfolder and no record right now is in use (records go away when a session ends)'
New-Record $deep 'PC-OFFICE-s1' ([DateTime]::UtcNow.AddMinutes(-5))
$c = Get-SynFolderCandidates -Roots $roots
Check ($c[2].path -eq $deep -and $c[2].inUse) '4 the folder that holds records wins over an empty one at the root'
New-Record $direct 'PC-OLD-s0' ([DateTime]::UtcNow.AddDays(-9))
$c = Get-SynFolderCandidates -Roots $roots
Check ($c[2].path -eq $deep) '4 two folders in use: the newest one wins'
$best = Get-SynSuggestedCandidate $c
Check ($best -and $best.id -eq 'used') '4 the setup marks the folder in use before the first cloud drive that exists'
$best = Get-SynSuggestedCandidate @($c[0], $c[1])
Check ($best -and $best.id -eq 'empty') '4 nothing in use: the first cloud drive that exists'
Check ($null -eq (Get-SynSuggestedCandidate @($c[0]))) '4 no cloud drive: nothing is suggested'

# ---------- 5. the real first run: the page saves the language BEFORE the setup asks for its data ----------
# app.js sends POST /api/config {language} at the first load, then GET /api/wizard. That save must not
# write the automatic default folder as if the person chose it: the setup must still propose the
# shared folder that is in use. The cloud roots are the folders of this test (no real drive is read),
# and the user profile is a folder in -Work (the default folder is inside the profile).
$realProfile = $env:USERPROFILE
$env:USERPROFILE = New-Dir (Join-Path $Work 'profile5')
$testRoots = $roots
function Get-SynCloudRoots { return , @($script:testRoots) }
# The Desktop of the test profile does not exist; the setup data only asks if the shortcut is there.
function Get-SynShortcutPath { return (Join-Path $Work 'profile5\Synedria.lnk') }
$cfgFile = Join-Path $env:SYNEDRIA_HOME 'config.json'
function Get-RawPresenceDir { return [string]((Get-Content -Raw -LiteralPath $cfgFile | ConvertFrom-Json).presenceDir) }
Check (-not (Test-Path -LiteralPath $cfgFile)) '5 new computer: no config.json yet'
$w = Get-SynWizardInfo
Check (-not $w.folderSet -and $w.suggestedFolderId -eq 'used' -and $w.suggestedFolder -eq $deep) '5 before any save: the folder in use is proposed'
$r = Set-SynConfigFromBody ([pscustomobject]@{ language = 'en' })
Check ($r.config.language -eq 'en' -and $r.config.presenceDir -eq (Get-SynDefaultPresenceDir)) '5 language saved; the config in memory still carries the default folder'
Check ((Get-RawPresenceDir) -eq '') '5 config.json does not hold the default folder after the language save'
$w = Get-SynWizardInfo
Check (-not $w.folderSet) '5 after the language save the folder is still "not chosen"'
Check ($w.suggestedFolderId -eq 'used' -and $w.suggestedFolder -eq $deep) "5 after the language save the setup still proposes the folder in use ($($w.suggestedFolder))"
# The name step of the setup and the language of "install" save in the same way.
[void](Set-SynConfigFromBody ([pscustomobject]@{ personName = 'Test Person' }))
$c5 = Get-SynConfig; Save-SynConfig $c5
Check ((Get-RawPresenceDir) -eq '' -and -not (Get-SynWizardInfo).folderSet) '5 saving the name, or the whole config again, does not choose a folder either'
# The Presence page sends the folder field together with the name; the untouched field holds the default.
[void](Set-SynConfigFromBody ([pscustomobject]@{ personName = 'Test Person'; presenceDir = (Get-SynDefaultPresenceDir) }))
Check ((Get-RawPresenceDir) -eq '') '5 the default folder sent back by the page is not a choice'

# ---------- 6. hooks installed without a chosen folder: it works, with a warning ----------
$r = Install-SynPresenceHooks -RepoDir $repo
Check ([bool]$r.ok -and $r.warning -and $r.warning.key -eq 'presence.warn.localFolder') '6 install without a chosen folder: ok, with the warning "this computer only"'
Check ([string]$r.warning.vars.path -eq (Get-SynDefaultPresenceDir) -and (Test-Path -LiteralPath (Get-SynDefaultPresenceDir))) '6 the warning names the folder; the folder is inside the (test) profile'
Check ((Get-RawPresenceDir) -eq '' -and -not (Get-SynWizardInfo).folderSet) '6 install did not write the default folder as a choice'
foreach ($lang in 'en', 'el', 'fr', 'es') {
  $loc = Get-Content -Raw -LiteralPath (Join-Path $repo "locales\$lang.json") -Encoding UTF8 | ConvertFrom-Json
  Check ([string]$loc.'presence.warn.localFolder' -match '\{path\}') "6 $lang has the text of the warning"
}

# ---------- 7. a folder the person chose is written, also when it is the default folder ----------
$r = Test-SynPresenceFolder (Get-SynDefaultPresenceDir) $true
Check ([bool]$r.ok -and (Get-RawPresenceDir) -eq (Get-SynDefaultPresenceDir)) '7 the folder step of the setup writes the folder the person chose'
Check ($r.warning -and $r.warning.key -eq 'presence.warn.localFolder') '7 the folder of this computer only: the setup gets the warning'
$w = Get-SynWizardInfo
Check ($w.folderSet -and $w.suggestedFolder -eq (Get-SynDefaultPresenceDir) -and $w.suggestedFolderId -eq '') '7 a chosen folder is shown as chosen'
$r = Install-SynPresenceHooks -RepoDir $repo
Check ([bool]$r.ok -and -not $r.warning) '7 install with a chosen folder: no warning'
$r = Test-SynPresenceFolder $deep $true
Check ([bool]$r.ok -and -not $r.warning) '7 a shared folder: no warning'
[void](Set-SynConfigFromBody ([pscustomobject]@{ language = 'el' }))
Check ((Get-RawPresenceDir) -eq $deep -and (Get-SynConfig).language -eq 'el') '7 a later save of another value keeps the chosen folder'
[void](Set-SynConfigFromBody ([pscustomobject]@{ presenceDir = (Get-SynDefaultPresenceDir) }))
Check ((Get-RawPresenceDir) -eq (Get-SynDefaultPresenceDir)) '7 a config that holds a folder can be changed to the default folder'

# ---------- 8. person id through the page (POST /api/config) ----------
$r = Set-SynConfigFromBody ([pscustomobject]@{ personId = 'Maria-Office_1' })
Check ($r.config.personId -eq 'Maria-Office_1' -and @($r.rejected).Count -eq 0) '8 a valid person id is saved'
$r = Set-SynConfigFromBody ([pscustomobject]@{ personId = 'maria@firm.example' })
Check (@($r.rejected) -contains 'personId' -and $r.config.personId -eq 'Maria-Office_1') '8 an e-mail address as person id is not saved, the answer says so'
$r = Set-SynConfigFromBody ([pscustomobject]@{ personId = 'dimi' })
Check (@($r.rejected) -contains 'personId' -and $r.config.personId -eq 'Maria-Office_1') '8 a person id that is too short is not saved'
$r = Set-SynConfigFromBody ([pscustomobject]@{ personId = '  ' })
Check ($r.config.personId -eq '' -and @($r.rejected).Count -eq 0) '8 an empty person id clears it (the git e-mail decides again)'
$env:USERPROFILE = $realProfile

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
