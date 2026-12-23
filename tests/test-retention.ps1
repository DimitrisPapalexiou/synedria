# test-retention.ps1 - the automatic deletion of old conversations (app\lib\retention.ps1): the numbers of the card, the
# button that raises cleanupPeriodDays, and its undo. And the versions of app\compatibility.json for the Status page.
# Everything is in -Work: never your real ~/.claude.
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-retention.ps1 [-Work C:\temp\synedria-test-x]

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-retention'))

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
$settings = Join-Path (Join-Path $Work 'claude') 'settings.json'
$projects = Join-Path $Work 'projects'
$managed = Join-Path $Work 'managed'
foreach ($d in (Split-Path $settings), $projects, $managed) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
$env:SYNEDRIA_HOME = Join-Path $Work 'home'
$env:SYNEDRIA_CLAUDE_SETTINGS = $settings
$env:SYNEDRIA_PROJECTS_ROOT = $projects
$env:SYNEDRIA_MANAGED_DIR = $managed

foreach ($f in Get-ChildItem -LiteralPath (Join-Path (Join-Path $repo 'app') 'lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'

$utf8 = New-Object System.Text.UTF8Encoding($false)
$nl = "`r`n"
$secret = 'sk-ant-SECRET-0123456789'
function Put([string]$text) { [System.IO.File]::WriteAllText($settings, $text, $utf8) }
function Now2 { return [System.IO.File]::ReadAllText($settings, $utf8) }
function BackupCount { return @(Get-ChildItem -LiteralPath (Get-SynSubDir 'backups') -Filter '*settings-before-keep*' -File).Count }
function KeyOf($r) { return [string]$r.message.key }

# ---------- the text of the file: only this key changes ----------
$greek = -join ([char[]](0x0394, 0x03bf, 0x03ba))
$pretty = '{' + $nl + '    "env": { "ANTHROPIC_API_KEY": "' + $secret + '", "cleanupPeriodDays": 5 },' + $nl + '  "note":"' + $greek + '  {",' + $nl + '  "big": 12345678901234567890,' + $nl + $nl + '  "empty": [ ]' + $nl + '}' + $nl
Put $pretty
$r = Set-SynKeepLonger
$want = '{' + $nl + '    "cleanupPeriodDays": 3650,' + $pretty.Substring(1)
Check ($r.ok -and (KeyOf $r) -eq 'retention.ok') 'raise: ok when the key is not there'
Check ((Now2) -ceq $want) 'raise: one new line, every other character is the same (Greek text, big number, spaces, Windows line ends)'
Check ($r.backup -and [System.IO.File]::ReadAllText($r.backup, $utf8) -ceq $pretty) 'raise: the backup is the file as it was'
Check ((ConvertFrom-Json (Now2)).cleanupPeriodDays -eq 3650) 'raise: the value reads back as 3650'
Check (-not (Test-Path -LiteralPath ($settings + '.synedria-tmp'))) 'raise: no helper file stays'
$st = Get-SynRetention '2.1.355'
Check ($st.days -eq 3650 -and $st.canUndo -and -not $st.canRaise -and $st.isSet) 'state after: 3650 days, undo is offered, the button is not'
# Something else changed in the file after the click: it stays after Undo.
Put ((Now2).Replace('"empty": [ ]', '"empty": [ 1 ]'))
$r = Undo-SynKeepLonger
Check ($r.ok -and $r.backup -and (Now2) -ceq $pretty.Replace('[ ]', '[ 1 ]')) 'undo: the key goes away, a later change of the file stays'
$r = Undo-SynKeepLonger
Check (-not $r.ok -and (KeyOf $r) -eq 'retention.err.nothing') 'undo twice: nothing to put back'

foreach ($case in @(
    @('{"a":1,"cleanupPeriodDays" : 30 ,"b":2}', '{"a":1,"cleanupPeriodDays" : 3650 ,"b":2}', 'a value of 30 on one line'),
    @("{`n  ""a"": 1,`n  ""cleanupPeriodDays"": 7`n}`n", "{`n  ""a"": 1,`n  ""cleanupPeriodDays"": 3650`n}`n", 'the last key of the file'),
    @('{"cleanupPeriodDays":0}', '{"cleanupPeriodDays":3650}', 'the value 0, which Claude Code does not accept'),
    @('{"cleanupPeriodDays":"60"}', '{"cleanupPeriodDays":3650}', 'a text in the place of a number'))) {
  Put $case[0]
  $r = Set-SynKeepLonger
  Check ($r.ok -and (Now2) -ceq $case[1]) ('raise: ' + $case[2])
  $r = Undo-SynKeepLonger
  Check ($r.ok -and (Now2) -ceq $case[0]) ('undo: the file is as before, ' + $case[2])
}
foreach ($t in '{ }', "{`n}`n") {
  Put $t
  $r = Set-SynKeepLonger
  Check ($r.ok -and (ConvertFrom-Json (Now2)).cleanupPeriodDays -eq 3650) 'raise: an empty object'
  $r = Undo-SynKeepLonger
  Check ($r.ok -and @((ConvertFrom-Json (Now2)).PSObject.Properties).Count -eq 0) 'undo: an empty object again'
}

# ---------- never lower, never when it cannot be read ----------
foreach ($high in '3650', '9999', '100000', '1e5') {
  Put ('{"cleanupPeriodDays":' + $high + ',"x":1}')
  $n = BackupCount
  $r = Set-SynKeepLonger
  Check ($r.ok -and (KeyOf $r) -eq 'retention.already' -and (Now2) -ceq ('{"cleanupPeriodDays":' + $high + ',"x":1}') -and (BackupCount) -eq $n) "a value of $high stays, nothing is written"
}
foreach ($bad in ('{"env":{"K":"' + $secret + '"},'), ('{"k":"' + $secret + '"} x'), '[1]', '"text"', ('{ // note' + "`n" + '"k":"' + $secret + '"}')) {
  Put $bad
  $n = BackupCount
  $r = Set-SynKeepLonger
  $st = Get-SynRetention '2.1.355'
  Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.unreadable' -and (Now2) -ceq $bad -and (BackupCount) -eq $n) 'a file that is not one JSON object: refused, nothing written'
  Check ($st.state -eq 'unreadable' -and -not $st.canRaise -and -not (ConvertTo-SynJson $r).Contains('SECRET') -and -not (ConvertTo-SynJson $st).Contains('SECRET')) 'the card says it cannot read the file, and no value of the file is in an answer'
}
# Not UTF-8: writing it back would lose a character.
[System.IO.File]::WriteAllBytes($settings, [byte[]](0x7B, 0x22, 0x61, 0x22, 0x3A, 0x22, 0xC4, 0x22, 0x7D))
$r = Set-SynKeepLonger
Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.unreadable' -and [System.IO.File]::ReadAllBytes($settings).Length -eq 9) 'a file in another encoding: refused'
# A byte order mark stays.
[System.IO.File]::WriteAllText($settings, '{"a":1}', (New-Object System.Text.UTF8Encoding($true)))
$r = Set-SynKeepLonger
$b = [System.IO.File]::ReadAllBytes($settings)
Check ($r.ok -and $b[0] -eq 0xEF -and $b[3] -eq 0x7B) 'the byte order mark of the file stays, once'

# ---------- the backup must be there; the file changed in the meantime ----------
Put '{"a":1}'
$bkDir = Get-SynSubDir 'backups'
Move-Item -LiteralPath $bkDir -Destination ($bkDir + '-aside')
[System.IO.File]::WriteAllText($bkDir, 'not a folder')
$r = Set-SynKeepLonger
Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.backup' -and (Now2) -ceq '{"a":1}') 'no backup possible: nothing is changed'
Remove-Item -LiteralPath $bkDir -Force
Move-Item -LiteralPath ($bkDir + '-aside') -Destination $bkDir
$s = Read-SynSettingsText
Put '{"a":2}'
$why = Write-SynSettingsText $s '{"a":1,"cleanupPeriodDays":3650}' 'settings-before-keep-longer' @{ backup = '' }
Check ($why -eq 'retention.err.changedNow' -and (Now2) -ceq '{"a":2}') 'another program changed the file: its change stays, ours is not written'
Put '{"cleanupPeriodDays":30}'
$null = Set-SynKeepLonger
Put '{"cleanupPeriodDays":100}'
$r = Undo-SynKeepLonger
Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.changed' -and (Now2) -ceq '{"cleanupPeriodDays":100}') 'undo: a value that somebody changed since then stays'
Check (-not (Get-SynRetention '2.1.355').canUndo) 'the undo is then not offered'

# ---------- the exchange of the file fails, or Claude writes at the same time ----------
$swap = ${function:Set-SynFileInPlace}
Put '{"a":1}'
# Windows stops after it took the old file away (error 1176).
function Set-SynFileInPlace([string]$new, [string]$target) { [System.IO.File]::Delete($target); throw (New-Object System.IO.IOException('1176')) }
$r = Set-SynKeepLonger
Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.write' -and (Now2) -ceq '{"a":1}' -and -not (Test-Path -LiteralPath ($settings + '.synedria-tmp'))) 'the exchange fails and the file is gone: the old contents are back at once'
# The same, and Claude has made a new file already: it stays.
function Set-SynFileInPlace([string]$new, [string]$target) { [System.IO.File]::WriteAllText($target, '{"claude":1}'); throw (New-Object System.IO.IOException('x')) }
$r = Set-SynKeepLonger
Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.write' -and (Now2) -ceq '{"claude":1}') 'the exchange fails and another program wrote the file: its contents stay'
# Claude writes right after our exchange: first without our value, then on top of it.
function Set-SynFileInPlace([string]$new, [string]$target) { [System.IO.File]::WriteAllText($target, '{"claude":2}') }
$r = Set-SynKeepLonger
Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.changedNow' -and (Now2) -ceq '{"claude":2}') 'another program writes right after us: its contents stay, and the answer is not "done"'
function Set-SynFileInPlace([string]$new, [string]$target) { [System.IO.File]::WriteAllText($target, '{"cleanupPeriodDays":3650,"claude":3}') }
$r = Set-SynKeepLonger
Check ($r.ok -and (Now2) -ceq '{"cleanupPeriodDays":3650,"claude":3}') 'another program writes right after us and keeps our value: done, its contents stay'
${function:Set-SynFileInPlace} = $swap
# Another program holds the file.
Put '{"a":1}'
$lock = New-Object System.IO.FileStream($settings, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
try { $r = Set-SynKeepLonger; $st = Get-SynRetention '2.1.355' } finally { $lock.Dispose() }
Check ((-not $r.ok) -and (KeyOf $r) -eq 'retention.err.locked' -and $st.state -eq 'locked' -and -not $st.canRaise -and (Now2) -ceq '{"a":1}') 'a locked settings.json: said as locked, not as wrong format'

# ---------- no settings.json ----------
[System.IO.File]::Delete($settings)
$st = Get-SynRetention '2.1.355'
Check ($st.state -eq 'ok' -and $st.days -eq 30 -and -not $st.isSet -and $st.canRaise -and $st.total -eq 0) 'no settings.json: the default of 30 days'
$r = Set-SynKeepLonger
Check ($r.ok -and -not $r.backup -and (Now2) -ceq "{`n  ""cleanupPeriodDays"": 3650`n}`n") 'no settings.json: the button makes one with this key only'
$r = Undo-SynKeepLonger
Check ($r.ok -and (Test-Path -LiteralPath $settings) -and (Get-SynRetention '2.1.355').days -eq 30) 'undo: the default counts again, the file is not deleted'

# ---------- the numbers ----------
$hist = Join-Path $projects 'C--dev-rook'
New-Item -ItemType Directory -Force -Path (Join-Path $hist 'memory') | Out-Null
$script:no = 0
function Conv([double]$ageDays, [string]$first, [string]$last, [string]$name) {
  $script:no++
  $id = '{0:x8}-1111-4111-8111-111111111111' -f $script:no
  if (-not $name) { $name = $id + '.jsonl' }
  $p = Join-Path $hist $name
  $line = '{"type":"user","entrypoint":"@","message":{"content":"the text \"entrypoint\":\"claude-desktop\" inside a message"}}' + "`n"
  $mid = '{"type":"x","t":"' + ('y' * 200000) + '"}' + "`n"
  [System.IO.File]::WriteAllText($p, ($line.Replace('@', $first) + $mid + $line.Replace('@', $last)), $utf8)
  [System.IO.File]::SetLastWriteTimeUtc($p, [DateTime]::UtcNow.AddDays(-$ageDays))
  return $id
}
$null = Conv 1 'cli' 'cli'
$null = Conv 15.5 'cli' 'cli'                      # not yet: 14.5 days left
$null = Conv 20 'cli' 'cli'                        # 10 days left
$null = Conv 27.5 'cli' 'sdk-cli'                  # 2.5 days left: the first one
$null = Conv 31 'cli' 'cli'
$null = Conv 400 'claude-vscode' 'cli'
$null = Conv 50 'claude-desktop' 'cli'             # started in Claude Desktop
$null = Conv 25 'cli' 'claude-desktop-3p'          # last continued there
$gone = Conv 60 'claude-desktop' 'claude-desktop'  # deleted in the list of Claude Desktop
[System.IO.File]::WriteAllText((Join-Path $hist ($gone + '.desktop-released.json')), '{"reason":"delete"}')
$null = Conv 90 'cli' 'cli' 'agent-0123.jsonl'
$null = Conv 90 'cli' 'cli' '00000001-1111-4111-8111-111111111111.orphaned-20261201-ab.jsonl'
Put '{"theme":"dark"}'
$st = Get-SynRetention '2.1.355'
Check ($st.total -eq 9) "9 conversations; agent files and set-aside transcripts do not count ($($st.total))"
Check ($st.over -eq 3) "3 are older than 30 days, also the one that was deleted in the list of Claude Desktop ($($st.over))"
Check ($st.soon -eq 2) "2 pass the limit in the next 14 days ($($st.soon))"
$left = ([DateTimeOffset]::Parse($st.firstAt, $script:Inv).UtcDateTime - [DateTime]::UtcNow).TotalDays
Check ($left -gt 2.4 -and $left -lt 2.6) "the first one in 2.5 days ($left)"
Check ($st.kept -eq 2) "2 are kept, because Claude Desktop wrote them ($($st.kept))"
$st = Get-SynRetention '2.1.247'
Check ($st.over -eq 4 -and $st.soon -eq 3 -and $st.kept -eq 0) 'a Claude Code before 2.1.248 deletes the conversations of Claude Desktop too'
$st = Get-SynRetention ''
Check ($st.over -eq 4 -and $st.kept -eq 0) 'the version of Claude Code is not known: the normal limit counts for all'
$cacheFile = [System.IO.Path]::Combine($env:SYNEDRIA_HOME, 'cache', 'retention-v1.json')
$real = ${function:Open-SynSharedRead}
$script:opened = 0
function Open-SynSharedRead([string]$path) { $script:opened++; return (New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)) }
$null = Get-SynRetention '2.1.355'
$first = $script:opened
$script:opened = 0
$st = Get-SynRetention '2.1.355'
Check ($first -gt 0 -and $script:opened -eq 0 -and $st.kept -eq 2 -and (Test-Path -LiteralPath $cacheFile)) "the second look reads no conversation again (first $first, second $($script:opened))"
${function:Open-SynSharedRead} = $real
Put '{"desktopSessionCleanupPeriodDays":45}'
$st = Get-SynRetention '2.1.355'
Check ($st.over -eq 4 -and $st.soon -eq 2 -and $st.kept -eq 1) 'desktopSessionCleanupPeriodDays 45: the one of 50 days goes, the one of 25 days stays'
Put '{"cleanupPeriodDays":3650}'
$st = Get-SynRetention '2.1.355'
Check ($st.over -eq 0 -and $st.soon -eq 0 -and $st.kept -eq 0 -and -not $st.canRaise) 'with 3650 days nothing is deleted soon'
# A project with a smaller value: it counts for the conversations of all projects.
$code = Join-Path $Work 'code one'
$dot = Join-Path $code '.claude'
New-Item -ItemType Directory -Force -Path $dot | Out-Null
$hist2 = Join-Path $projects 'code-one'
New-Item -ItemType Directory -Force -Path $hist2 | Out-Null
$one = Join-Path $hist2 '99999999-1111-4111-8111-111111111111.jsonl'
[System.IO.File]::WriteAllText($one, ('{"type":"user","cwd":' + (ConvertTo-SynJsonString $code $false) + ',"entrypoint":"cli"}' + "`n"), $utf8)
[System.IO.File]::WriteAllText((Join-Path $dot 'settings.json'), ('{"cleanupPeriodDays":10,"env":{"K":"' + $secret + '"}}'))
$st = Get-SynRetention '2.1.355'
Check ($st.limit -eq 10 -and $st.days -eq 3650 -and $st.projectFile -eq (Join-Path $dot 'settings.json') -and $st.over -eq 6 -and -not $st.canRaise -and -not (ConvertTo-SynJson $st).Contains('SECRET')) "a project with 10 days: its limit counts for all projects, and the card names the file ($($st.over))"
[System.IO.File]::WriteAllText((Join-Path $dot 'settings.local.json'), '{"cleanupPeriodDays":9000}')
$st = Get-SynRetention '2.1.355'
Check ($st.limit -eq 3650 -and -not $st.projectFile) 'settings.local.json of the project wins over its settings.json; a larger value changes nothing'
Check ($null -eq (Get-SynProjectDays '\\server\share') -and $null -eq (Get-SynProjectDays '//server/share') -and $null -eq (Get-SynProjectDays '/\server\share') -and $null -eq (Get-SynProjectDays 'dev')) 'a network path inside a conversation is never opened'
Remove-Item -LiteralPath $hist2 -Recurse -Force
Put '{"cleanupPeriodDays":0}'
$st = Get-SynRetention '2.1.355'
Check ($st.state -eq 'invalid' -and $st.over -eq 0 -and $st.canRaise -and $st.total -eq 9) 'the value 0: said as not valid, no numbers of a deletion'
# Managed settings win, also over the exemption of Claude Desktop.
[System.IO.File]::WriteAllText((Join-Path $managed 'managed-settings.json'), '{"cleanupPeriodDays":22}')
Put '{"cleanupPeriodDays":3650}'
$st = Get-SynRetention '2.1.355'
Check ($st.state -eq 'managed' -and $st.days -eq 22 -and -not $st.canRaise -and $st.kept -eq 0 -and $st.over -eq 6) "managed settings: their limit counts, no button ($($st.over))"
[System.IO.File]::Delete((Join-Path $managed 'managed-settings.json'))

# ---------- compatibility ----------
$c = Get-SynCompatibility
Check ($c.synedria -match '^\d+\.\d+\.\d+$') 'compatibility: the version without "-dev"'
$cf = Join-Path $Work 'compat.json'
[System.IO.File]::WriteAllText($cf, '{"versions":[{"synedria":"0.0.1","claudeDesktop":"1.1","claudeCode":"1.2"},{"synedria":"' + $c.synedria + '","claudeDesktop":"19.5","claudeCode":null}]}')
$c = Get-SynCompatibility $cf
Check ($c.claudeDesktop -eq '19.5' -and $c.claudeCode -eq '') 'compatibility: the line of this version, null is "not recorded"'
Check ((Get-SynCompatibility (Join-Path $Work 'none.json')).claudeCode -eq '') 'compatibility: no file is "not recorded", no error'

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
