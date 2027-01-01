# test-transfer.ps1 - send a conversation from a FAKE computer A and take it on FAKE computers B, C, ...
# Every "computer" has its own Synedria home, Claude projects folder and Claude Desktop data folder
# under -Work. Never touches your real ~/.claude, your real Claude Desktop data or P:\.
# ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-transfer.ps1

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-transfer'))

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
$Work = (Get-Item -LiteralPath $Work).FullName
$realName = $env:COMPUTERNAME
$shared = Join-Path $Work 'shared'
$xfer = Join-Path $shared '_synedria-transfer'

# One fake computer = one set of folders. The shared folder is the same for all (like pCloud).
function Use-Pc([string]$which) {
  $base = Join-Path $Work $which
  $env:SYNEDRIA_HOME = Join-Path $base 'home'
  $env:SYNEDRIA_PROJECTS_ROOT = Join-Path $base 'projects'
  $env:SYNEDRIA_DESKTOP_DIR = Join-Path $base 'desktop'
  $env:COMPUTERNAME = 'PC-' + $which
  if (-not (Test-Path -LiteralPath $env:SYNEDRIA_HOME)) {
    New-Item -ItemType Directory -Force -Path $env:SYNEDRIA_HOME, $env:SYNEDRIA_PROJECTS_ROOT, (Join-Path $base 'code') | Out-Null
    # No transferDir in the config: the default (next to the presence folder) is what the owner uses.
    $cfg = '{ "presenceDir": ' + (ConvertTo-Json (Join-Path $shared '_synedria-presence')) + ', "codeRoot": ' + (ConvertTo-Json (Join-Path $base 'code')) + ' }'
    [System.IO.File]::WriteAllText((Join-Path $env:SYNEDRIA_HOME 'config.json'), $cfg)
  }
}
Use-Pc 'A'
$env:SYNEDRIA_SKIP_RUNNING_CHECK = ''
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function New-File([string]$p, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
  [System.IO.File]::WriteAllText($p, $text, $utf8)
}
function Sha([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() }
function Esc([string]$s) { return $s.Replace('\', '\\') }
function Tree([string]$dir) {
  if (-not (Test-Path -LiteralPath $dir)) { return @() }
  return @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force | ForEach-Object { $_.FullName })
}
function Desk([string]$which, [string]$acc, [string]$org) {
  $p = Join-Path $Work "$which\desktop\claude-code-sessions\$acc\$org"
  New-Item -ItemType Directory -Force -Path $p | Out-Null
  return $p
}
function Line([string]$sid, [string]$cwd, [string]$ts, [string]$text) {
  return '{"type":"user","sessionId":"' + $sid + '","cwd":"' + (Esc $cwd) + '","timestamp":"' + $ts + '","message":{"role":"user","content":"' + $text + '"}}'
}
function Zip-Names([string]$zipPath) {
  $z = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
  try { return @($z.Entries | ForEach-Object { $_.FullName }) } finally { $z.Dispose() }
}
function Zip-Text([string]$zipPath, [string]$entry) {
  $z = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
  try {
    $sr = New-Object System.IO.StreamReader($z.GetEntry($entry).Open(), [System.Text.Encoding]::UTF8)
    try { return $sr.ReadToEnd() } finally { $sr.Close() }
  } finally { $z.Dispose() }
}
# A zip made by hand: name inside the zip -> bytes. Names can be anything (also bad ones).
function New-TestZip([string]$path, $entries) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
  $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Create)
  $z = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false, [System.Text.Encoding]::UTF8)
  try {
    foreach ($k in $entries.Keys) {
      $e = $z.CreateEntry($k)
      $s = $e.Open()
      $b = [byte[]]$entries[$k]
      try { $s.Write($b, 0, $b.Length) } finally { $s.Close() }
    }
  } finally { $z.Dispose(); $fs.Close() }
}

# ---------- fake data on computer A ----------
$acc = '11111111-aaaa-4aaa-8aaa-111111111111'
$org = '22222222-bbbb-4bbb-8bbb-222222222222'
$id1 = 'aaaaaaaa-0000-4000-8000-000000000001'
$idPrior = 'aaaaaaaa-0000-4000-8000-000000000009'
$idOther = 'aaaaaaaa-0000-4000-8000-000000000002'
$idGone = 'aaaaaaaa-0000-4000-8000-000000000003'
$idNowhere = 'aaaaaaaa-0000-4000-8000-000000000004'
$idTerm = 'aaaaaaaa-0000-4000-8000-000000000005'
$ds1 = 'local_bbbbbbbb-0000-4000-8000-000000000001'
$dsGone = 'local_bbbbbbbb-0000-4000-8000-000000000003'
$dsNowhere = 'local_bbbbbbbb-0000-4000-8000-000000000004'
# The same code path on every computer (the owner keeps code in C:\_works\<project> everywhere).
$cwd1 = Join-Path $Work 'code\eclipse'
New-Item -ItemType Directory -Force -Path $cwd1 | Out-Null
$cwdGone = 'Q:\_gone\proj2'
$cwdNowhere = 'Q:\_gone\nothing-here'
$greek = -join [char[]](0x0394, 0x03bf, 0x03ba, 0x03b9, 0x03bc, 0x03ae)   # a Greek word, to test UTF-8
# a title with a colour circle (a character outside the first 65536) and an hourglass, as the owner writes them
$title1 = [char]::ConvertFromUtf32(0x1F7E2) + [string][char]0x23F3 + " eClipse $greek 1"

$projA = Join-Path $env:SYNEDRIA_PROJECTS_ROOT (Get-ClaudeFolderName $cwd1)
$t1 = Join-Path $projA "$id1.jsonl"
New-File $t1 ((Line $id1 $cwd1 '2026-11-01T10:00:00.000Z' "first $greek") + "`n" + (Line $id1 $cwd1 '2026-11-01T10:05:00.000Z' 'second') + "`n")
New-File (Join-Path $projA "$idPrior.jsonl") ((Line $idPrior $cwd1 '2026-10-30T09:00:00.000Z' 'before the reset') + "`n")
New-File (Join-Path $projA "$idOther.jsonl") ((Line $idOther $cwd1 '2026-11-02T09:00:00.000Z' 'another conversation') + "`n")
New-File (Join-Path $projA "$id1\subagents\agent-a1.jsonl") ((Line 'agent-a1' $cwd1 '2026-11-01T10:02:00.000Z' 'sub') + "`n")
New-File (Join-Path $projA "$id1\tool-results\out 1.txt") 'tool output with a space in the name'
$big = New-Object byte[] 3300000
(New-Object System.Random(7)).NextBytes($big)
[System.IO.File]::WriteAllBytes((Join-Path $projA "$id1\tool-results\big.bin"), $big)
New-File (Join-Path $projA 'memory\MEMORY.md') '# notes of the project, not of one conversation'

$deskA = Desk 'A' $acc $org
$rec1Text = '{"sessionId":"' + $ds1 + '","cliSessionId":"' + $id1 + '","cwd":"' + (Esc $cwd1) + '","originCwd":"' + (Esc $cwd1) + '","createdAt":1793527200000,"lastActivityAt":1793527500000,"model":"claude-fable-5","isArchived":false,"title":"' + $title1 + '","titleSource":"auto","lastAssistantCliSessionId":"' + $id1 + '","priorCliSessionIds":["' + $idPrior + '"],"bridgeSessionIds":["session_0123456789abcdefghijklmnopqr"],"permissionMode":"bypassPermissions","bypassChosenInApp":true,"alwaysAllowedReasons":["x"],"sessionPermissionUpdates":[{"type":"addRules"}],"emailAddress":"a@example.invalid","sshConfig":{"h":1},"effort":"high","enabledMcpTools":{"a:b":true},"remoteMcpServersConfig":[{"name":"x","url":"https://example.invalid/mcp","tools":[{"name":"t","inputSchema":{"properties":{"password":{"type":"string"}}}}]}],"spawnSeed":{"n":1}}'
New-File (Join-Path $deskA "$ds1.json") $rec1Text
# Session 2: its code folder does not exist on the other computers; it also has worktree fields.
$projGone = Join-Path $env:SYNEDRIA_PROJECTS_ROOT (Get-ClaudeFolderName $cwdGone)
New-File (Join-Path $projGone "$idGone.jsonl") ((Line $idGone $cwdGone '2026-11-03T08:00:00.000Z' 'moved project') + "`n")
$recGoneText = '{"sessionId":"' + $dsGone + '","cliSessionId":"' + $idGone + '","cwd":"' + (Esc $cwdGone) + '","originCwd":"' + (Esc $cwdGone) + '","worktreeName":"wt1","worktreePath":"' + (Esc ($cwdGone + '\.claude\worktrees\wt1')) + '","createdAt":1793700000000,"lastActivityAt":1793700000000,"isArchived":false,"title":"proj2 talk","shellFolders":["' + (Esc $cwdGone) + '"],"spawnSeed":{"cwd":"' + (Esc $cwdGone) + '"}}'
New-File (Join-Path $deskA "$dsGone.json") $recGoneText
# Session 3: no folder with that name anywhere.
$projNowhere = Join-Path $env:SYNEDRIA_PROJECTS_ROOT (Get-ClaudeFolderName $cwdNowhere)
New-File (Join-Path $projNowhere "$idNowhere.jsonl") ((Line $idNowhere $cwdNowhere '2026-11-03T08:00:00.000Z' 'x') + "`n")
New-File (Join-Path $deskA "$dsNowhere.json") ('{"sessionId":"' + $dsNowhere + '","cliSessionId":"' + $idNowhere + '","cwd":"' + (Esc $cwdNowhere) + '","originCwd":"' + (Esc $cwdNowhere) + '","lastActivityAt":1793700000000,"isArchived":false,"title":"nowhere"}')
# Session 4: terminal only, no Desktop record.
New-File (Join-Path $projA "$idTerm.jsonl") ((Line $idTerm $cwd1 '2026-11-04T08:00:00.000Z' 'terminal only') + "`n")

$beforeA = @{}
foreach ($p in (Tree (Join-Path $Work 'A\projects')) + (Tree (Join-Path $Work 'A\desktop'))) { $beforeA[$p] = Sha $p }

# ---------- transfer folder ----------
Check ((Get-SynTransferDir) -eq $xfer) 'transfer folder: default is <parent of the presence folder>\_synedria-transfer'
$l0 = Get-SynTransferList
Check ($l0.ok -and -not $l0.dirExists -and @($l0.packages).Count -eq 0) 'list: no folder yet, empty list, nothing created'
Check (-not (Test-Path -LiteralPath $xfer)) 'list: reading the list does not create the folder'

# ---------- send (A) ----------
$bad = Export-SynSession -Project '..\..\Windows' -Id $id1
Check ((-not $bad.ok) -and $bad.message.key -eq 'transfer.err.noSession') 'send: path tricks in the project name refused'
$bad = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id '..\..\x'
Check ((-not $bad.ok) -and $bad.message.key -eq 'transfer.err.noSession') 'send: path tricks in the session id refused'
$bad = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id 'aaaaaaaa-0000-4000-8000-00000000ffff'
Check ((-not $bad.ok) -and $bad.message.key -eq 'transfer.err.noSession') 'send: unknown session refused'
Check (-not (Test-Path -LiteralPath $xfer) -or @(Get-ChildItem -LiteralPath $xfer).Count -eq 0) 'send: a refused request writes no file'

$e1 = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $id1
Check ([bool]$e1.ok -and $e1.exported) "send: ok ($($e1.message.key) $($e1.message.vars.error))"
$zips = @(Get-ChildItem -LiteralPath $xfer)
Check ($zips.Count -eq 1 -and $zips[0].Name -eq $e1.package -and $zips[0].Name -match '^synedria-eclipse-aaaaaaaa-PC-A-\d{8}-\d{6}\.zip$') "send: ONE zip file in the transfer folder ($($zips.Name -join ', '))"
Check (@(Tree (Join-Path $env:SYNEDRIA_HOME 'tmp')).Count -eq 0) 'send: no temporary file left'
$pkg1 = $zips[0].FullName
$names = Zip-Names $pkg1
$expect = @('manifest.json', "projects/$id1.jsonl", "projects/$idPrior.jsonl", "projects/$id1/subagents/agent-a1.jsonl", "projects/$id1/tool-results/out 1.txt", "projects/$id1/tool-results/big.bin", "desktop/$ds1.json")
Check ($names.Count -eq $expect.Count -and @($expect | Where-Object { $names -notcontains $_ }).Count -eq 0) "send: the zip holds the transcript, the older transcript, the sibling folder, the Desktop record and the manifest ($($names.Count) entries)"
Check (@($names | Where-Object { $_ -match 'memory|MEMORY|settings|credentials' -or $_ -match $idOther }).Count -eq 0) 'send: no memory, no settings, no other conversation'
$man = ConvertFrom-Json (Zip-Text $pkg1 'manifest.json')
Check ($man.format -eq 'synedria-transfer' -and $man.formatVersion -eq 1) 'manifest: format and version'
Check ($man.source.computer -eq 'PC-A' -and $man.source.user -eq $env:USERNAME -and $null -ne $man.source.claudeCode -and $null -ne $man.source.desktop) 'manifest: source computer, user, Claude Code and Desktop versions'
Check ($man.session.cwd -eq $cwd1 -and $man.session.projectName -eq 'eclipse' -and $man.session.projectFolder -eq (Get-ClaudeFolderName $cwd1)) 'manifest: cwd, project name, history folder name'
Check ($man.session.mainCliSessionId -eq $id1 -and @($man.session.cliSessionIds).Count -eq 2 -and @($man.session.cliSessionIds) -contains $idPrior) 'manifest: both Claude Code session ids'
Check ($man.session.desktopSessionId -eq $ds1 -and $man.session.accountId -eq $acc -and $man.session.orgId -eq $org -and $man.session.title -eq $title1) 'manifest: Desktop session id, account, organization, title (Greek text intact)'
Check ($man.session.lastActivityAt -eq '2026-11-01T10:05:00.000Z' -and $man.session.startedAt -eq '2026-11-01T10:00:00.000Z') 'manifest: timestamps of the conversation'
$mf = @($man.files | Where-Object { $_.entry -eq "projects/$id1.jsonl" })[0]
Check ($mf.sha256 -eq (Sha $t1) -and $mf.size -eq (Get-Item $t1).Length -and $mf.kind -eq 'transcript') 'manifest: size and SHA-256 of the transcript'
$mfBig = @($man.files | Where-Object { $_.entry -like '*big.bin' })[0]
Check ($mfBig.sha256 -eq (Sha (Join-Path $projA "$id1\tool-results\big.bin")) -and $mfBig.size -eq 3300000) 'manifest: SHA-256 of a 3 MB file (read in several blocks)'
# The record that a computer writes for a conversation: this list of fields and nothing else.
$expect1 = '{"sessionId":"' + $ds1 + '","cliSessionId":"' + $id1 + '","lastAssistantCliSessionId":"' + $id1 + '","priorCliSessionIds":["' + $idPrior + '"],"cwd":"' + (Esc $cwd1) + '","originCwd":"' + (Esc $cwd1) + '","title":"' + $title1 + '","titleSource":"auto","createdAt":1793527200000,"lastActivityAt":1793527500000,"isArchived":false,"model":"claude-fable-5","effort":"high","recordKind":"ccd","earlierToolsUnknown":true,"permissionMode":"default","sessionPermissionUpdates":[],"bridgeSessionIds":[]}'
Check ((Zip-Text $pkg1 "desktop/$ds1.json") -ceq $expect1) 'send: the Desktop record in the zip holds only the fields of the list: no permissions, no MCP servers, no e-mail address'
$changedA = @($beforeA.Keys | Where-Object { -not (Test-Path -LiteralPath $_) -or (Sha $_) -ne $beforeA[$_] })
$nowA = (Tree (Join-Path $Work 'A\projects')) + (Tree (Join-Path $Work 'A\desktop'))
Check ($changedA.Count -eq 0 -and $nowA.Count -eq $beforeA.Count) 'send: the source is untouched (copy, not move)'
$la = Get-SynTransferList
Check (@($la.packages).Count -eq 1 -and $la.packages[0].sameComputer -and $la.packages[0].valid) 'list on A: the package is marked as sent from this computer'

# ---------- list and plan (B) ----------
Use-Pc 'B'
$deskB = Desk 'B' $acc $org
$lb = Get-SynTransferList
$row = $lb.packages[0]
Check (@($lb.packages).Count -eq 1 -and $row.valid -and $row.title -eq $title1 -and $row.project -eq 'eclipse' -and $row.fromComputer -eq 'PC-A' -and -not $row.sameComputer -and -not $row.present -and $row.hasDesktop -and $row.files -eq 6) 'list on B: title, project, sending computer, not yet here'
$projB = Join-Path $env:SYNEDRIA_PROJECTS_ROOT (Get-ClaudeFolderName $cwd1)
$p1 = Invoke-SynTransferImport -Package $e1.package
Check ([bool]$p1.ok -and -not $p1.applied -and $p1.pathMode -eq 'same' -and $p1.targetCwd -eq $cwd1) 'plan: ok, same code path, nothing applied'
Check ($p1.add -eq 6 -and $p1.same -eq 0 -and $p1.replace -eq 0 -and $p1.conflict -eq 0 -and $p1.sidecar -eq 3) "plan: 6 new files (add=$($p1.add))"
Check ($p1.desktop.mode -eq 'record' -and $p1.desktop.sameAccount -and $p1.desktop.dir -eq $deskB -and -not $p1.experimental) 'plan: the Desktop record goes to the same account and organization folder'
Check (@(Tree (Join-Path $Work 'B\projects')).Count -eq 0 -and @(Tree (Join-Path $Work 'B\desktop')).Count -eq 0 -and @(Tree (Join-Path $Work 'B\home\backups')).Count -eq 0) 'plan: no file written'

foreach ($n in '..\x.zip', 'sub/x.zip', 'C:\x.zip', '..zip', 'x.zip:s', '', 'a..b.zip', 'missing.zip') {
  $x = Invoke-SynTransferImport -Package $n -Apply
  Check ((-not $x.ok) -and $x.message.key -eq 'transfer.err.noPackage') "take: package name '$n' refused"
}

# ---------- refuse while Claude runs ----------
if (Test-SynClaudeRunning) {
  $x = Invoke-SynTransferImport -Package $e1.package -Apply
  Check ((-not $x.applied) -and $x.message.key -eq 'transfer.err.claudeRunning' -and @(Tree (Join-Path $Work 'B\projects')).Count -eq 0 -and @(Tree (Join-Path $Work 'B\desktop')).Count -eq 0) 'take: refused while Claude is running, nothing written'
} else { Write-Host '  (Claude is not running: the "refused while running" check is skipped)' }
$env:SYNEDRIA_SKIP_RUNNING_CHECK = '1'

# ---------- take, same path (B) ----------
$a1 = Invoke-SynTransferImport -Package $e1.package -Apply
Check ([bool]$a1.ok -and $a1.applied -and $a1.copied -eq 6 -and $a1.message.key -eq 'transfer.imported' -and $a1.message.vars.title -eq $title1) "take: 6 files copied, next step names the title ($($a1.message.key))"
$tB = Join-Path $projB "$id1.jsonl"
Check ((Test-Path $tB) -and (Sha $tB) -eq (Sha $t1)) 'take: transcript under the same history folder name, same SHA-256'
Check ((Sha (Join-Path $projB "$idPrior.jsonl")) -eq (Sha (Join-Path $projA "$idPrior.jsonl"))) 'take: the older transcript of the same conversation too'
Check ((Sha (Join-Path $projB "$id1\tool-results\big.bin")) -eq (Sha (Join-Path $projA "$id1\tool-results\big.bin")) -and (Test-Path (Join-Path $projB "$id1\tool-results\out 1.txt")) -and (Test-Path (Join-Path $projB "$id1\subagents\agent-a1.jsonl"))) 'take: sibling folder with the same content'
Check (-not (Test-Path (Join-Path $projB 'memory')) -and -not (Test-Path (Join-Path $projB "$idOther.jsonl"))) 'take: no memory folder, no other conversation'
$recB = Join-Path $deskB "$ds1.json"
$recBText = [System.IO.File]::ReadAllText($recB, [System.Text.Encoding]::UTF8)
Check ($recBText -ceq $expect1) 'take: a new Desktop record, with the default permissions and no Remote Control link'
$ro = ConvertFrom-Json $recBText
Check ($ro.sessionId -eq $ds1 -and $ro.cliSessionId -eq $id1 -and $ro.cwd -eq $cwd1 -and $ro.title -eq $title1) 'take: same session ids, cwd and title (no duplicate conversation)'
$bytesB = [System.IO.File]::ReadAllBytes($recB)
Check ($bytesB[0] -eq 0x7B) 'take: the record has no BOM'
Check ((Test-Path -LiteralPath $pkg1) -and @(Get-ChildItem -LiteralPath $xfer).Count -eq 1) 'take: the package stays in the transfer folder'
Check (@(Tree (Join-Path $env:SYNEDRIA_HOME 'tmp')).Count -eq 0) 'take: no temporary file left'
$im1 = Join-Path $env:SYNEDRIA_HOME ('backups\' + $a1.manifest)
$imo = Read-SynJson $im1
Check ((Test-Path $im1) -and @($imo.items).Count -eq 6 -and @($imo.items | Where-Object { $_.backup }).Count -eq 0 -and $imo.package -eq $e1.package) 'take: import record written to backups (6 new files, no backup needed)'
$lb2 = Get-SynTransferList
Check ($lb2.packages[0].present -and @($lb2.imports).Count -eq 1 -and $lb2.imports[0].title -eq $title1) 'list on B: the conversation is here now, the transfer is in the history'
$s = Get-SynSessions -Refresh
$sp = @($s.projects | Where-Object { $_.folder -eq (Get-ClaudeFolderName $cwd1) })[0]
$si = @($sp.items | Where-Object { $_.id -eq $id1 })[0]
Check ($si -and $si.inDesktop -and $si.title -eq $title1) 'Sessions list of B shows the conversation with its Desktop title'

$a1b = Invoke-SynTransferImport -Package $e1.package -Apply
Check ((-not $a1b.ok) -and -not $a1b.applied -and $a1b.message.key -eq 'transfer.err.nothing' -and $a1b.same -eq 6) 'take again: identical files are skipped, nothing to do'

# ---------- conflict rules ----------
# A continues the conversation and sends it again: the incoming copy is newer.
Use-Pc 'A'
[System.IO.File]::AppendAllText($t1, ((Line $id1 $cwd1 '2026-11-05T12:00:00.000Z' 'A continued') + "`n"), $utf8)
$rec1New = $rec1Text.Replace('"lastActivityAt":1793527500000', '"lastActivityAt":1793880000000')
[System.IO.File]::WriteAllText((Join-Path $deskA "$ds1.json"), $rec1New, $utf8)
Start-Sleep -Milliseconds 1100
$e2 = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $id1
Check ([bool]$e2.ok -and $e2.package -ne $e1.package -and @(Get-ChildItem -LiteralPath $xfer -Filter '*.zip').Count -eq 2) 'send again: a second package, the first one stays'
Use-Pc 'B'
$lb3 = Get-SynTransferList
$older = @($lb3.packages | Where-Object { $_.name -eq $e1.package })[0]
Check ($lb3.packages[0].name -eq $e2.package -and $older.older -and -not $lb3.packages[0].older) 'list: newest package first, the first package is marked as an older copy'
$oldT = [System.IO.File]::ReadAllText($tB)
$p2 = Invoke-SynTransferImport -Package $e2.package
Check ($p2.replace -eq 2 -and $p2.same -eq 4 -and $p2.add -eq 0 -and $p2.conflict -eq 0 -and -not $p2.needsConfirm) "plan: newer transcript and record replace the old ones (replace=$($p2.replace) same=$($p2.same))"
$a2 = Invoke-SynTransferImport -Package $e2.package -Apply
Check ([bool]$a2.ok -and $a2.applied -and $a2.copied -eq 2) 'take: the newer copy replaces the older one without a question'
Check ((Sha $tB) -eq (Sha $t1)) 'take: transcript of B equals the new transcript of A'
$imo2 = Read-SynJson (Join-Path $env:SYNEDRIA_HOME ('backups\' + $a2.manifest))
$bk = @($imo2.items | Where-Object { $_.kind -eq 'transcript' })[0].backup
Check ($bk -and (Test-Path -LiteralPath $bk) -and [System.IO.File]::ReadAllText($bk) -eq $oldT) 'take: the replaced transcript was first copied to backups'
Check (@($imo2.items | Where-Object { $_.kind -eq 'desktop' -and $_.backup -and (Test-Path -LiteralPath $_.backup) }).Count -eq 1) 'take: the replaced Desktop record was first copied to backups'

# B continues. Then somebody takes the OLD package: the local copy is newer.
[System.IO.File]::AppendAllText($tB, ((Line $id1 $cwd1 '2026-11-06T09:00:00.000Z' 'B continued') + "`n"), $utf8)
$newB = [System.IO.File]::ReadAllText($tB)
$recNewB = [System.IO.File]::ReadAllText($recB)
$p3 = Invoke-SynTransferImport -Package $e1.package
Check ($p3.ok -and $p3.conflict -eq 2 -and $p3.needsConfirm -and $p3.replace -eq 0 -and $p3.both -eq 0) "plan: the copy on this computer is newer, not 'continued on both' (conflict=$($p3.conflict) both=$($p3.both))"
$a3 = Invoke-SynTransferImport -Package $e1.package -Apply
Check ((-not $a3.ok) -and -not $a3.applied -and $a3.message.key -eq 'transfer.err.localNewer' -and $a3.needsConfirm) 'take: stops and asks when the local copy is newer'
Check ([System.IO.File]::ReadAllText($tB) -eq $newB -and [System.IO.File]::ReadAllText($recB) -eq $recNewB) 'take: nothing changed after the stop'
$a3f = Invoke-SynTransferImport -Package $e1.package -Apply -Force
Check ([bool]$a3f.ok -and $a3f.applied -and $a3f.copied -eq 2 -and (Sha $tB) -eq $mf.sha256) 'take after the answer "replace": the package copy is in place'
$imo3 = Read-SynJson (Join-Path $env:SYNEDRIA_HOME ('backups\' + $a3f.manifest))
$bk3 = @($imo3.items | Where-Object { $_.kind -eq 'transcript' })[0].backup
Check ($bk3 -and [System.IO.File]::ReadAllText($bk3) -eq $newB) 'take after the answer: the newer local transcript is in backups'

# ---------- undo ----------
$filesBefore = @(Tree (Join-Path $Work 'B')).Count
$u = Undo-SynTransferImport $a3f.manifest
Check ([bool]$u.ok -and $u.back -eq 2) "undo: 2 files handled ($($u.back))"
Check ([System.IO.File]::ReadAllText($tB) -eq $newB -and [System.IO.File]::ReadAllText($recB) -eq $recNewB) 'undo: the files from before the transfer are back'
$undoDir = Join-Path $env:SYNEDRIA_HOME ('backups\' + $a3f.manifest.Substring(0, 19) + '-transfer-undo')
Check (@(Tree $undoDir).Count -eq 2 -and @(Tree $undoDir | Where-Object { (Sha $_) -eq $mf.sha256 }).Count -eq 1) 'undo: the files of the transfer moved into a backups subfolder (not deleted)'
Check (@(Tree (Join-Path $Work 'B')).Count -eq $filesBefore + 2) 'undo: no file disappeared (2 more files than before: the restored ones)'
$u2 = Undo-SynTransferImport $a3f.manifest
Check ((-not $u2.ok) -and $u2.message.key -eq 'transfer.err.alreadyUndone') 'undo twice refused'
$u3 = Undo-SynTransferImport '..\..\x-transfer-import.json'
Check ((-not $u3.ok) -and $u3.message.key -eq 'transfer.err.noManifest') 'undo: bad record name refused'
# A record file that points outside the Claude folders moves nothing.
$victim = Join-Path $Work 'victim.txt'
New-File $victim 'do not move me'
$evil = '20260101-000000-000-transfer-import.json'
Write-SynJson (Join-Path $env:SYNEDRIA_HOME ('backups\' + $evil)) ([ordered]@{ at = (Get-SynNowIso); title = 'evil'; items = @([ordered]@{ kind = 'transcript'; target = $victim; action = 'add'; backup = ''; sha256 = '' }); undoneAt = '' })
$u4 = Undo-SynTransferImport $evil
Check ((-not $u4.ok) -and (Test-Path -LiteralPath $victim)) 'undo: a path outside the Claude folders is not touched'

# ---------- a backup that fails, a backup that is gone or damaged ----------
# The copy into the backups folder fails: a file with that name is there already (half a copy).
$keepT = Sha $tB
$keepR = Sha $recB
$realInit = ${function:Initialize-SynDir}
function Initialize-SynDir([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { New-Item -ItemType Directory -Force -Path $path | Out-Null }
  if ($path -match '-transfer$') { foreach ($i in 1..9) { foreach ($leaf in "$id1.jsonl", "$ds1.json") { [System.IO.File]::WriteAllText((Join-Path $path ('{0:d6}-{1}' -f $i, $leaf)), 'half') } } }
  return $path
}
$ab = Invoke-SynTransferImport -Package $e1.package -Apply -Force
Set-Item -LiteralPath function:Initialize-SynDir -Value $realInit
$iab = Read-SynJson (Join-Path $env:SYNEDRIA_HOME ('backups\' + $ab.manifest))
Check ((-not $ab.ok) -and $ab.message.key -eq 'transfer.importedErrors' -and (Sha $tB) -eq $keepT) 'backup fails: the import stops, the file of this computer is untouched'
Check (@($iab.items | Where-Object { $_ }).Count -eq 0) 'backup fails: the untouched file is not in the record'
$uab = Undo-SynTransferImport $ab.manifest
Check ((Sha $tB) -eq $keepT -and (Sha $recB) -eq $keepR) 'backup fails: Undo leaves the untouched files where they are'
# A backup that is damaged or gone before the Undo: nothing moves.
foreach ($how in 'damaged', 'gone') {
  $ad = Invoke-SynTransferImport -Package $e1.package -Apply -Force
  $iad = Read-SynJson (Join-Path $env:SYNEDRIA_HOME ('backups\' + $ad.manifest))
  $good = @{}
  foreach ($it in $iad.items) {
    $good[$it.backup] = [System.IO.File]::ReadAllBytes($it.backup)
    if ($how -eq 'gone') { [System.IO.File]::Delete($it.backup) } else { [System.IO.File]::WriteAllText($it.backup, 'half') }
  }
  $now = Sha $tB
  $ud = Undo-SynTransferImport $ad.manifest
  Check ((-not $ud.ok) -and @($ud.errors).Count -eq 2 -and (Sha $tB) -eq $now -and $now -ne $keepT -and -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $tB) '~syn.tmp'))) "Undo with a backup that is ${how}: says so, no file moves"
  # Put the computer back as it was for the next checks.
  foreach ($it in $iad.items) { [System.IO.File]::WriteAllBytes($it.target, $good[$it.backup]) }
}
Check ((Sha $tB) -eq $keepT -and (Sha $recB) -eq $keepR) 'the fake computer is as before these checks'

# ---------- continued on both computers ----------
# B continued (above, its copy is back after the undo). A continues too, LATER than B, and sends again.
# The incoming copy has the later time, but the copy of B is not its start: a conflict that asks first,
# never a replace without a question. The Desktop record follows the conversation.
Use-Pc 'A'
[System.IO.File]::AppendAllText($t1, ((Line $id1 $cwd1 '2026-11-07T09:00:00.000Z' 'A again, later than B') + "`n"), $utf8)
$rec1Both = $rec1New.Replace('"lastActivityAt":1793880000000', '"lastActivityAt":1794000000000')
[System.IO.File]::WriteAllText((Join-Path $deskA "$ds1.json"), $rec1Both, $utf8)
Start-Sleep -Milliseconds 1100
$e4 = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $id1
Check ([bool]$e4.ok) 'send: A continued too, a new package'
Use-Pc 'B'
$tBBefore = [System.IO.File]::ReadAllText($tB)
$recBBefore = [System.IO.File]::ReadAllText($recB)
$p4 = Invoke-SynTransferImport -Package $e4.package
Check ($p4.ok -and $p4.conflict -eq 2 -and $p4.replace -eq 0 -and $p4.both -eq 1 -and $p4.needsConfirm) "plan: continued on both computers is a conflict, also for the record (conflict=$($p4.conflict) replace=$($p4.replace) both=$($p4.both))"
$a4 = Invoke-SynTransferImport -Package $e4.package -Apply
Check ((-not $a4.ok) -and -not $a4.applied -and $a4.message.key -eq 'transfer.err.localNewer' -and $a4.needsConfirm) 'take: continued on both computers, stops and asks'
Check ([System.IO.File]::ReadAllText($tB) -eq $tBBefore -and [System.IO.File]::ReadAllText($recB) -eq $recBBefore) 'take: nothing changed after the stop'

# ---------- a conversation that changed its folder in the middle, without a Desktop record ----------
Use-Pc 'A'
$idMoved = 'aaaaaaaa-0000-4000-8000-0000000000a7'
$cwdOld = Join-Path $Work 'code\old place'
$projMoved = Join-Path $env:SYNEDRIA_PROJECTS_ROOT (Get-ClaudeFolderName $cwd1)
$movedFile = Join-Path $projMoved "$idMoved.jsonl"
New-File $movedFile ((Line $idMoved $cwdOld '2026-11-04T08:00:00.000Z' 'started there') + "`n" + '{"type":"relocated","relocatedCwd":"' + (Esc $cwd1) + '","sessionId":"' + $idMoved + '"}' + "`n")
$srcMoved = Get-SynSessionSource (Split-Path -Leaf $projMoved) $idMoved $null
Check ($srcMoved -and $srcMoved.cwd -eq $cwd1) "moved conversation: its folder is the new one, not the one of its first line ($($srcMoved.cwd))"
Check ((Find-SynFolderInTranscript $movedFile 'C--no-such-folder') -eq '') 'moved conversation: no folder is made up when none fits'
Remove-Item -LiteralPath $movedFile

# ---------- project in another folder on the receiving computer (experimental) ----------
Use-Pc 'A'
# The package name has the project, the first 8 characters of the id and the time to the second; the fake
# ids all start with "aaaaaaaa". A new second before each export keeps the names apart.
Start-Sleep -Milliseconds 1100
$eG = Export-SynSession -Project (Get-ClaudeFolderName $cwdGone) -Id $idGone
Start-Sleep -Milliseconds 1100
$eN = Export-SynSession -Project (Get-ClaudeFolderName $cwdNowhere) -Id $idNowhere
Start-Sleep -Milliseconds 1100
$eT = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $idTerm
Check ([bool]$eG.ok -and [bool]$eN.ok -and [bool]$eT.ok) 'send: three more conversations'
Check (@($eT.warnings) -contains 'transfer.warn.noDesktop' -and -not $eT.hasDesktop -and @(Zip-Names $eT.path | Where-Object { $_ -like 'desktop/*' }).Count -eq 0) 'send: a terminal-only conversation has no Desktop record, with a warning'
Use-Pc 'B'
$newCwd = Join-Path $Work 'B\code\proj2'
New-Item -ItemType Directory -Force -Path $newCwd | Out-Null
$pg = Invoke-SynTransferImport -Package $eG.package
Check ($pg.ok -and $pg.pathMode -eq 'choose' -and @($pg.candidates).Count -eq 1 -and $pg.candidates[0] -eq $newCwd -and @($pg.items).Count -eq 0) 'plan: code folder missing here, the folder with the same name under the code folder is offered'
$ag = Invoke-SynTransferImport -Package $eG.package -Apply
Check ((-not $ag.ok) -and -not $ag.applied -and $ag.message.key -eq 'transfer.err.chooseTarget') 'take: without a chosen folder nothing happens'
$pgBad = Invoke-SynTransferImport -Package $eG.package -TargetCwd $env:SystemRoot -Apply
Check ((-not $pgBad.ok) -and -not $pgBad.applied -and $pgBad.message.key -eq 'transfer.err.badTarget') 'take: a folder that is not one of the choices is refused'
$pg2 = Invoke-SynTransferImport -Package $eG.package -TargetCwd $newCwd
Check ($pg2.ok -and $pg2.pathMode -eq 'changed' -and $pg2.experimental -and $pg2.add -eq 2) 'plan: other folder chosen, marked experimental'
$ag2 = Invoke-SynTransferImport -Package $eG.package -TargetCwd $newCwd -Apply
$tG = Join-Path (Join-Path $env:SYNEDRIA_PROJECTS_ROOT (Get-ClaudeFolderName $newCwd)) "$idGone.jsonl"
Check ([bool]$ag2.ok -and $ag2.applied -and (Test-Path $tG) -and (Sha $tG) -eq (Sha (Join-Path $projGone "$idGone.jsonl"))) 'take: transcript under the history folder of the NEW path, content unchanged'
$recG = [System.IO.File]::ReadAllText((Join-Path $deskB "$dsGone.json"), [System.Text.Encoding]::UTF8)
# The Sessions page (and its terminal command) shows the folder of THIS computer, with and without a Desktop record.
$sg = @((Get-SynSessions -Refresh).projects | Where-Object { $_.folder -eq (Get-ClaudeFolderName $newCwd) })[0]
Check ($sg -and $sg.cwd -eq $newCwd -and $sg.cwdExists -and @($sg.items | Where-Object { $_.id -eq $idGone })[0].cwd -eq $newCwd) "Sessions: a conversation of another computer shows the folder that was chosen here ($($sg.cwd))"
$knownG = Get-SynKnownFolders ''
Check ((Resolve-SynSessionCwd $cwdGone (Get-ClaudeFolderName $newCwd) $null $tG $knownG) -eq $newCwd) 'Sessions: the same without a Desktop record (from the import record)'
Check ((Resolve-SynSessionCwd $cwdGone 'C--no-such-folder' $null $tG @{}) -eq $cwdGone) 'Sessions: nothing known, the folder of the first line stays'
$rg = ConvertFrom-Json $recG
Check ($rg.cwd -eq $newCwd -and $rg.originCwd -eq $newCwd -and $rg.sessionId -eq $dsGone -and $rg.cliSessionId -eq $idGone -and $rg.title -eq 'proj2 talk') 'take: record has the new path in cwd and originCwd, same ids and title, still valid JSON'
Check (-not $recG.Contains('worktreePath') -and -not $recG.Contains('worktreeName')) 'take: worktree fields of the sending computer removed'
Check ($rg.lastActivityAt -eq 1793700000000 -and $rg.permissionMode -eq 'default' -and -not $recG.Contains((Esc $cwdGone))) 'take: nothing in the record names the folder of the other computer'
# Undo of a transfer that only added files.
$ug = Undo-SynTransferImport $ag2.manifest
Check ([bool]$ug.ok -and $ug.back -eq 2 -and -not (Test-Path $tG) -and -not (Test-Path (Join-Path $deskB "$dsGone.json"))) 'undo of new files: they left the Claude folders'
$undoG = Join-Path $env:SYNEDRIA_HOME ('backups\' + $ag2.manifest.Substring(0, 19) + '-transfer-undo')
Check (@(Tree $undoG).Count -eq 2) 'undo of new files: they are in a backups subfolder'

$pn = Invoke-SynTransferImport -Package $eN.package -Apply
Check ((-not $pn.ok) -and -not $pn.applied -and $pn.pathMode -eq 'missing' -and $pn.message.key -eq 'transfer.err.noCwd') 'take: no code folder on this computer, clear stop'
$at = Invoke-SynTransferImport -Package $eT.package -Apply
Check ([bool]$at.ok -and $at.applied -and $at.desktop.mode -eq 'noRecord' -and $at.message.key -eq 'transfer.importedTerminal' -and (Test-Path (Join-Path $projB "$idTerm.jsonl"))) 'take: terminal-only conversation, transcript only, message says terminal'

# ---------- where the Desktop record goes ----------
Use-Pc 'C'   # two account folders, none is the account of A
Desk 'C' 'cccccccc-0000-4000-8000-00000000000c' $org | Out-Null
Desk 'C' 'dddddddd-0000-4000-8000-00000000000d' $org | Out-Null
$ac = Invoke-SynTransferImport -Package $e2.package -Apply
Check ((-not $ac.ok) -and -not $ac.applied -and $ac.message.key -eq 'transfer.err.manyAccounts' -and @(Tree (Join-Path $Work 'C\projects')).Count -eq 0 -and @(Tree (Join-Path $Work 'C\desktop')).Count -eq 0) 'take: several accounts and none matches, clear stop, nothing written'
Desk 'C' $acc $org | Out-Null
$pc = Invoke-SynTransferImport -Package $e2.package
Check ($pc.ok -and $pc.desktop.mode -eq 'record' -and $pc.desktop.sameAccount -and $pc.desktop.dir -eq (Join-Path $Work "C\desktop\claude-code-sessions\$acc\$org")) 'plan: several accounts, the one of the sending computer is chosen'

Use-Pc 'D'   # exactly one account folder, another account; the session was deleted there before
$deskD = Desk 'D' 'eeeeeeee-0000-4000-8000-00000000000e' 'ffffffff-0000-4000-8000-00000000000f'
New-File (Join-Path $deskD ('deleted_' + $ds1.Substring(6))) '1793000000000'
$pd = Invoke-SynTransferImport -Package $e2.package
Check ($pd.ok -and $pd.desktop.mode -eq 'record' -and -not $pd.desktop.sameAccount -and $pd.desktop.dir -eq $deskD -and $pd.experimental) 'plan: only one account folder here, the record goes there, marked experimental'
Check ([bool]$pd.desktop.tombstone) 'plan: sees that this conversation was deleted in Claude Desktop on this computer'
$ad = Invoke-SynTransferImport -Package $e2.package -Apply
Check ([bool]$ad.ok -and $ad.message.key -eq 'transfer.importedDeleted' -and (Test-Path (Join-Path $deskD "$ds1.json")) -and (Test-Path (Join-Path $deskD ('deleted_' + $ds1.Substring(6))))) 'take: record written to the only account folder, the deleted-mark of Claude Desktop is not touched'

Use-Pc 'E'   # no Claude Desktop at all
$pe = Invoke-SynTransferImport -Package $e2.package
Check ($pe.ok -and $pe.desktop.mode -eq 'none' -and $pe.add -eq 5) 'plan: no Claude Desktop here, transcript files only'
$ae = Invoke-SynTransferImport -Package $e2.package -Apply
Check ([bool]$ae.ok -and $ae.message.key -eq 'transfer.importedTerminal' -and (Test-Path (Join-Path $Work ('E\projects\' + (Get-ClaudeFolderName $cwd1) + "\$id1.jsonl"))) -and -not (Test-Path (Join-Path $Work 'E\desktop'))) 'take: no Claude Desktop, transcript only, no Desktop folder created'

# ---------- damaged and hostile packages ----------
Use-Pc 'F'
Desk 'F' $acc $org | Out-Null
function Assert-Clean([string]$what) {
  Check (@(Tree (Join-Path $Work 'F\projects')).Count -eq 0 -and @(Tree (Join-Path $Work 'F\desktop')).Count -eq 0 -and @(Tree (Join-Path $Work 'F\home\tmp')).Count -eq 0) $what
}
# Same manifest, same sizes, but one byte of the transcript changed on the way.
$manText = Zip-Text $pkg1 'manifest.json'
$entries = [ordered]@{}
$z = [System.IO.Compression.ZipFile]::OpenRead($pkg1)
try {
  foreach ($e in $z.Entries) {
    $ms = New-Object System.IO.MemoryStream
    $st = $e.Open(); try { $st.CopyTo($ms) } finally { $st.Close() }
    $b = $ms.ToArray()
    if ($e.FullName -eq "projects/$id1.jsonl") { $b[20] = [byte]($b[20] -bxor 1) }
    $entries[$e.FullName] = $b
  }
} finally { $z.Dispose() }
New-TestZip (Join-Path $xfer 'damaged-content.zip') $entries
$x = Invoke-SynTransferImport -Package 'damaged-content.zip'
Check ($x.ok -and $x.add -eq 6) 'damaged package: the plan cannot see it yet (the sizes are right)'
$x = Invoke-SynTransferImport -Package 'damaged-content.zip' -Apply
Check ((-not $x.ok) -and -not $x.applied -and $x.message.key -eq 'transfer.err.hash') 'damaged package: SHA-256 check stops the transfer'
Assert-Clean 'damaged package: nothing written to the Claude folders, no temporary file left'

$mb = $utf8.GetBytes($manText)
$one = $utf8.GetBytes('x')
$badZips = [ordered]@{
  'evil-dotdot.zip'    = [ordered]@{ 'manifest.json' = $mb; '../evil.txt' = $one }
  'evil-deep.zip'      = [ordered]@{ 'manifest.json' = $mb; 'projects/../../evil.txt' = $one }
  'evil-abs.zip'       = [ordered]@{ 'manifest.json' = $mb; '/evil.txt' = $one }
  'evil-drive.zip'     = [ordered]@{ 'manifest.json' = $mb; 'C:/evil.txt' = $one }
  'evil-backslash.zip' = [ordered]@{ 'manifest.json' = $mb; '..\evil.txt' = $one }
  'no-manifest.zip'    = [ordered]@{ 'projects/a.jsonl' = $one }
}
foreach ($k in $badZips.Keys) {
  New-TestZip (Join-Path $xfer $k) $badZips[$k]
  $x = Invoke-SynTransferImport -Package $k -Apply
  Check ((-not $x.ok) -and -not $x.applied -and $x.message.key -eq 'transfer.err.badPackage') "hostile package ${k}: refused"
}
[System.IO.File]::WriteAllBytes((Join-Path $xfer 'not-a-zip.zip'), $big)
$x = Invoke-SynTransferImport -Package 'not-a-zip.zip' -Apply
Check ((-not $x.ok) -and $x.message.key -eq 'transfer.err.badPackage') 'a file that is not a zip: refused'

# Manifests with tricks. Start from the good manifest and change one thing.
function New-ManifestZip([string]$name, [scriptblock]$change, $extra) {
  $m = ConvertFrom-Json $manText
  & $change $m
  $en = [ordered]@{}
  foreach ($k in $entries.Keys) { if ($k -ne 'manifest.json') { $en[$k] = $entries[$k] } }
  if ($extra) { foreach ($k in $extra.Keys) { $en[$k] = $extra[$k] } }
  $en['manifest.json'] = $utf8.GetBytes((ConvertTo-SynJson $m))
  New-TestZip (Join-Path $xfer $name) $en
}
$goodBytes = $entries["projects/$idPrior.jsonl"]
$goodSha = Get-SynSha256Bytes $goodBytes
$cases = [ordered]@{
  'm-entry-dotdot.zip' = { param($m) $m.files += [pscustomobject]@{ entry = 'projects/../../x.jsonl'; kind = 'transcript'; size = 1; sha256 = $goodSha } }
  'm-entry-other.zip'  = { param($m) $m.files[0].entry = 'projects/zzzz.jsonl' }
  'm-cwd-dotdot.zip'   = { param($m) $m.session.cwd = 'C:\a\..\..\Windows' }
  'm-cwd-relative.zip' = { param($m) $m.session.cwd = '..\..\Windows' }
  'm-desktop-id.zip'   = { param($m) $m.session.desktopSessionId = 'local_..\..\x' }
  'm-account.zip'      = { param($m) $m.session.accountId = '..\..' }
  'm-cli-id.zip'       = { param($m) $m.session.cliSessionIds = @('..\..\x') }
  'm-format.zip'       = { param($m) $m.format = 'something-else' }
  'm-size.zip'         = { param($m) $m.files[0].size = 5 }
  'm-kind.zip'         = { param($m) $m.files[0].kind = 'settings' }
}
foreach ($k in $cases.Keys) {
  New-ManifestZip $k $cases[$k] $null
  $x = Invoke-SynTransferImport -Package $k -Apply
  Check ((-not $x.ok) -and -not $x.applied -and $x.message.key -eq 'transfer.err.badPackage') "hostile manifest ${k}: refused"
}
# The word "memory" (or any other name that is not a UUID) as an id: the files would land in the memory
# folder of the project, which Claude reads in every new conversation.
foreach ($fake in 'memory', 'MEMORY', "$id1`n", ('x' + $id1), 'agent-a1') {
  New-ManifestZip 'x-memory.zip' { param($m) $m.session.cliSessionIds = @($m.session.cliSessionIds) + @($fake); $m.files += [pscustomobject]@{ entry = "projects/$($fake.Trim())/MEMORY.md"; kind = 'sidecar'; size = 1; sha256 = (Get-SynSha256Bytes $one) } } ([ordered]@{ "projects/$($fake.Trim())/MEMORY.md" = $one })
  $x = Invoke-SynTransferImport -Package 'x-memory.zip' -Apply
  Check ((-not $x.ok) -and -not $x.applied -and $x.message.key -eq 'transfer.err.badPackage' -and $x.message.vars.error -eq 'bad session id') "hostile manifest: '$($fake.Trim())' as a session id is refused ($($x.message.vars.error))"
}
[System.IO.File]::Delete((Join-Path $xfer 'x-memory.zip'))
# The Desktop record says something else than the manifest.
$dEntry = "desktop/$ds1.json"
$recChanges = [ordered]@{
  'another folder'          = { param($t) $t.Replace('"cwd":"' + (Esc $cwd1) + '"', '"cwd":"C:\\Windows"') }
  'another original folder' = { param($t) $t.Replace('"originCwd":"' + (Esc $cwd1) + '"', '"originCwd":"C:\\Windows"') }
  'another conversation'    = { param($t) $t.Replace('"cliSessionId":"' + $id1 + '"', '"cliSessionId":"' + $idOther + '"') }
  'another record id'       = { param($t) $t.Replace($ds1, $dsGone) }
}
function New-RecordZip([string]$text) {
  $rb = $utf8.GetBytes($text)
  New-ManifestZip 'x-record.zip' { param($m) foreach ($f in $m.files) { if ($f.entry -eq $dEntry) { $f.size = $rb.Length; $f.sha256 = (Get-SynSha256Bytes $rb) } } } ([ordered]@{ $dEntry = $rb })
}
foreach ($k in $recChanges.Keys) {
  New-RecordZip (& $recChanges[$k] $expect1)
  $x = Invoke-SynTransferImport -Package 'x-record.zip' -Apply
  Check ((-not $x.ok) -and -not $x.applied -and $x.message.key -eq 'transfer.err.recordMismatch' -and $x.message.vars.error -like 'the record *') "hostile record: ${k}, refused ($($x.message.vars.error))"
}
Assert-Clean 'hostile records: nothing written'
# A package of 0.9.2 or older, or one written by hand: the whole record of A with every permission.
# $entries still has the damaged transcript of the checks above: here the good one goes in.
$goodTalk = [byte[]]$entries["projects/$id1.jsonl"].Clone()
$goodTalk[20] = [byte]($goodTalk[20] -bxor 1)
$rb1 = $utf8.GetBytes($rec1Text)
New-ManifestZip 'x-record.zip' { param($m) foreach ($f in $m.files) { if ($f.entry -eq $dEntry) { $f.size = $rb1.Length; $f.sha256 = (Get-SynSha256Bytes $rb1) } } } ([ordered]@{ $dEntry = $rb1; "projects/$id1.jsonl" = $goodTalk })
$x = Invoke-SynTransferImport -Package 'x-record.zip' -Apply
$rf = Join-Path $Work "F\desktop\claude-code-sessions\$acc\$org\$ds1.json"
$got = ''
if (Test-Path -LiteralPath $rf) { $got = [System.IO.File]::ReadAllText($rf, [System.Text.Encoding]::UTF8) }
Check ([bool]$x.ok -and $x.applied) "a package of 0.9.2 (the whole record is in it) opens ($($x.message.key) $($x.message.vars.error) $(@($x.errors) -join '; '))"
Check ($got -ceq $expect1) "a record with bypassPermissions and MCP servers: only the fields of the list are written, with the default permissions ($got)"
$x = Undo-SynTransferImport ([string]$x.manifest)
Check ([bool]$x.ok) "the check above is undone ($($x.message.key) $(@($x.errors) -join '; '))"
# The conversation changed its folder: the record of 0.9.2 names the new one, the manifest the first one. It is
# accepted, because a transcript of the package names that folder.
$moved = 'C:\some where\else'
$talk2 = $utf8.GetBytes($utf8.GetString($goodTalk) + (Line $id1 $moved '2026-11-01T10:06:00.000Z' 'in another folder') + "`n")
$rb1 = $utf8.GetBytes($rec1Text.Replace('"cwd":"' + (Esc $cwd1) + '"', '"cwd":"' + (Esc $moved) + '"'))
New-ManifestZip 'x-record.zip' { param($m) foreach ($f in $m.files) {
    if ($f.entry -eq $dEntry) { $f.size = $rb1.Length; $f.sha256 = (Get-SynSha256Bytes $rb1) }
    if ($f.entry -eq "projects/$id1.jsonl") { $f.size = $talk2.Length; $f.sha256 = (Get-SynSha256Bytes $talk2) }
  } } ([ordered]@{ $dEntry = $rb1; "projects/$id1.jsonl" = $talk2 })
$x = Invoke-SynTransferImport -Package 'x-record.zip'
Check ([bool]$x.ok -and $x.targetCwd -eq $cwd1) "a package of 0.9.2 whose conversation changed its folder opens ($($x.message.key) $($x.message.vars.error))"
# The forms of cwd and originCwd that a normal package of 0.9.1 and 0.9.2 has.
$sm = [pscustomobject]@{ desktopSessionId = $ds1; mainCliSessionId = $id1; cliSessionIds = @($id1); cwd = 'C:\dev\app\.claude\worktrees\w1'; originCwd = 'C:\dev\app' }
$forms = [ordered]@{
  'a worktree: cwd and originCwd differ' = '"cwd":"C:\\dev\\app\\.claude\\worktrees\\w1","originCwd":"C:\\dev\\app"'
  'the record is in the main folder'     = '"cwd":"C:\\dev\\app","originCwd":"C:\\dev\\app"'
  'no originCwd'                         = '"cwd":"c:\\dev\\app\\"'
}
foreach ($k in $forms.Keys) {
  $why = Test-SynRecordMatches (Get-SynRecordInfo ('{"sessionId":"' + $ds1 + '","cliSessionId":"' + $id1 + '",' + $forms[$k] + '}')) $sm
  Check ($why -eq '') "record of an older package, ${k}: accepted ($why)"
}
[System.IO.File]::Delete((Join-Path $xfer 'x-record.zip'))
New-ManifestZip 'm-newer.zip' { param($m) $m.formatVersion = 99 } $null
$x = Invoke-SynTransferImport -Package 'm-newer.zip' -Apply
Check ((-not $x.ok) -and $x.message.key -eq 'transfer.err.newerFormat') 'package of a newer Synedria: refused with its own message'
Assert-Clean 'hostile packages: nothing written to the Claude folders, no temporary file left'
Check (-not (Test-Path (Join-Path $Work 'evil.txt')) -and -not (Test-Path (Join-Path $xfer '..\evil.txt')) -and -not (Test-Path (Join-Path $env:SYNEDRIA_HOME 'evil.txt'))) 'hostile packages: no file escaped'
$lf = Get-SynTransferList
$bad = @($lf.packages | Where-Object { -not $_.valid })
Check ($lf.ok -and $bad.Count -eq 18 -and @($lf.packages | Where-Object { $_.valid }).Count -eq 7) "list: bad files are shown as not ready, good ones still listed (bad=$($bad.Count))"

# ---------- the Desktop record text edits ----------
$j = '{ "sub":{"title":"in, {side}"}, "title" : "old \\" , "n":[1,{"title":2}],"last":true}'
Check ((Set-SynJsonTop $j ([ordered]@{ title = '"new"' })) -ceq '{ "sub":{"title":"in, {side}"}, "title" : "new" , "n":[1,{"title":2}],"last":true}') 'record text: only the outermost key changes, also when the same key is inside before it'
Check ((Set-SynJsonTop $j ([ordered]@{ last = 'false'; add = '5' })) -ceq '{"add":5, "sub":{"title":"in, {side}"}, "title" : "old \\" , "n":[1,{"title":2}],"last":false}') 'record text: the last key, and a key that was missing'
Check ((Set-SynJsonTop '{}' ([ordered]@{ a = '1' })) -ceq '{"a":1}') 'record text: an empty object'
Check ((Set-SynJsonTop '{"Count":1,"":2,"a":"x]}","b":{"c":["}",{"d":"\\\""}]}}' ([ordered]@{ b = '3'; e = '4' })) -ceq '{"e":4,"Count":1,"":2,"a":"x]}","b":3}') 'record text: brackets and quotes inside texts, keys with odd names'
foreach ($badJson in '{"a":1,}', '{"a" 1}', '{"a":[1}', '', '[1]', '{"a":1', '{"a":1}}', '{"a":1}{"b":2}') {
  $threw = $false
  try { $null = Set-SynJsonTop $badJson ([ordered]@{ a = '2' }) } catch { $threw = $true }
  Check $threw "record text: not one JSON object, refused ('$badJson')"
}
# Values with another type, or text that is no model name, do not go through.
$odd = Get-SynRecordInfo ('{"sessionId":"' + $ds1 + '","cliSessionId":"' + $id1 + '","title":{"a":1},"model":"x --dangerously y","effort":["high"],"isArchived":"yes","createdAt":"soon","lastActivityAt":99999999999999999,"priorCliSessionIds":"' + $idPrior + '","titleSource":"a b"}')
$odd = New-SynDesktopRecord $odd $ds1 $id1 @($id1) 'C:\x'
Check ((ConvertTo-SynJson $odd -Compress) -ceq ('{"sessionId":"' + $ds1 + '","cliSessionId":"' + $id1 + '","priorCliSessionIds":[],"cwd":"C:\\x","originCwd":"C:\\x","isArchived":false,"recordKind":"ccd","earlierToolsUnknown":true,"permissionMode":"default","sessionPermissionUpdates":[],"bridgeSessionIds":[]}')) "record: a value with the wrong type is left out ($(ConvertTo-SynJson $odd -Compress))"
# Every field with the right value inside a list, or as another type.
$list1 = '{"sessionId":["' + $ds1 + '"],"cliSessionId":["' + $id1 + '"],"lastAssistantCliSessionId":["' + $id1 + '"],"cwd":["C:\\x"],"originCwd":["C:\\x"],"title":["t"],"titleSource":["auto"],"model":["claude-x"],"effort":["high"],"isArchived":[true],"createdAt":[1793527200000],"lastActivityAt":[1793527200000]}'
$type2 = '{"title":5,"titleSource":true,"model":7,"effort":true,"isArchived":1,"createdAt":"1793527200000","lastActivityAt":true,"priorCliSessionIds":{"a":"' + $idPrior + '"}}'
# The last one cannot be read by the JSON parser of PowerShell 5.1 (the same key in two forms): the second way.
$type3 = $type2.Replace('{"title":5', '{"Zz":1,"zz":2,"title":5')
foreach ($bad3 in $list1, $type2, $type3) {
  $ri = Get-SynRecordInfo $bad3
  $rn = ConvertTo-SynJson (New-SynDesktopRecord $ri $ds1 $id1 @($id1, $idPrior) 'C:\x') -Compress
  $rx1 = '^\{"sessionId":"' + $ds1 + '","cliSessionId":"' + $id1 + '","priorCliSessionIds":\[\],"cwd":"C:\\\\x","originCwd":"C:\\\\x","isArchived":false,"recordKind":"ccd","earlierToolsUnknown":true,"permissionMode":"default","sessionPermissionUpdates":\[\],"bridgeSessionIds":\[\]\}\z'
  Check (-not $ri.sessionId -and -not $ri.cwd -and $rn -cmatch $rx1) "record: a list or another type in the place of a value is left out ($rn)"
}
$ri = Get-SynRecordInfo $rec1Text
Check ($ri.sessionId -ceq $ds1 -and $ri.title -ceq $title1 -and $ri.model -ceq 'claude-fable-5' -and @($ri.prior).Count -eq 1 -and $ri.lastActivityAt -eq 1793527500000) 'record: a normal record is read as before'
# A record of 5 MB: many small values, long texts, deep lists. A loop over its parts would take a minute.
$big5 = New-Object System.Text.StringBuilder
[void]$big5.Append('{"sessionId":"' + $ds1 + '","snap":[')
for ($i = 0; $i -lt 40000; $i++) { [void]$big5.Append('{"n":').Append($i).Append(',"t":"a \"quoted\" text, {with} [brackets] and more of it to be long","l":[[1,2],{"title":"x"}]},') }
[void]$big5.Append('0],"cliSessionId":"' + $id1 + '","long":"').Append('y' * 1500000).Append('","title":"old","isArchived":false}')
$big5 = $big5.ToString()
$sw5 = [System.Diagnostics.Stopwatch]::StartNew()
$bi = Get-SynRecordInfo $big5
$bm = Merge-SynDesktopRecord $big5 (New-SynDesktopRecord (Get-SynRecordInfo $rec1Text) $ds1 $id1 @($id1) $cwd1)
$sw5.Stop()
Check ($big5.Length -gt 5000000 -and $bi.title -eq 'old' -and $bi.cliSessionId -eq $id1 -and (Get-SynRecordInfo $bm).title -eq $title1 -and $bm.Length -gt 5000000) "record of $([math]::Round($big5.Length / 1MB, 1)) MB: read and changed"
Check ($sw5.Elapsed.TotalSeconds -lt 10) "record of 5 MB: $([math]::Round($sw5.Elapsed.TotalSeconds, 2)) s"
# The record of this computer stays as it is, only the conversation part changes.
$mine = '{"sessionId":"' + $ds1 + '","permissionMode":"bypassPermissions","cliSessionId":"' + $idPrior + '","cwd":"C:\\mine","title":"old","lastActivityAt":5,"spawnSeed":{"n":1}}'
$inc = New-SynDesktopRecord (Get-SynRecordInfo $rec1Text) $ds1 $id1 @($id1, $idPrior) $cwd1
$mrg = Merge-SynDesktopRecord $mine $inc
$mo = ConvertFrom-Json $mrg
Check ($mo.permissionMode -eq 'bypassPermissions' -and $mo.cwd -eq 'C:\mine' -and $mo.spawnSeed.n -eq 1 -and $mo.cliSessionId -eq $id1 -and $mo.title -eq $title1 -and $mo.lastActivityAt -eq 1793527500000 -and @($mo.priorCliSessionIds).Count -eq 1) 'record that is here: its own settings stay, ids, title and last activity come'
Check ((Merge-SynDesktopRecord $mrg $inc) -ceq $mrg) 'record that is here: a second time not one character changes'

# ---------- a team, or no shared folder: the send asks for a folder first (C, H) ----------
Use-Pc 'A'
$cfgPath = Join-Path $env:SYNEDRIA_HOME 'config.json'
$cfgKeep = [System.IO.File]::ReadAllText($cfgPath)
$zipsBefore = @(Get-ChildItem -LiteralPath $xfer -Filter '*.zip').Count
function Set-TestCfg([string]$extra) {
  $c = '{ "presenceDir": ' + (ConvertTo-Json (Join-Path $shared '_synedria-presence')) + ', "codeRoot": ' + (ConvertTo-Json (Join-Path $Work 'A\code')) + $extra + ' }'
  [System.IO.File]::WriteAllText($cfgPath, $c)
}
Set-TestCfg ', "workMode": "team"'
Start-Sleep -Milliseconds 1100
$xt = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $id1
Check ((-not $xt.ok) -and $xt.message.key -eq 'transfer.err.teamFolder' -and $xt.needsFolder -and (Get-SynTransferList).dirProblem -eq 'transfer.err.teamFolder') 'send in a team without an own transfer folder: refused, the page asks for a folder'
Check (@(Get-ChildItem -LiteralPath $xfer -Filter '*.zip').Count -eq $zipsBefore) 'send in a team without an own transfer folder: no zip written'
$own = Join-Path $Work 'A\own-transfer'
Set-TestCfg (', "workMode": "team", "transferDir": ' + (ConvertTo-Json $own))
$xo = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $id1
Check ([bool]$xo.ok -and (Test-Path -LiteralPath (Join-Path $own $xo.package)) -and -not (Get-SynTransferList).dirProblem) 'send in a team with an own transfer folder: works, the zip is there'
# One click on "Save the folder" with the automatic folder in the field does not unlock the send (also
# with other capital letters or a slash at the end); nor does the shared presence folder itself.
$pres = Join-Path $shared '_synedria-presence'
foreach ($same in @($xfer, ($xfer.ToUpperInvariant() + '\'), $xfer.Replace('\', '/').Insert(2, '\').Remove(3, 1), $pres, (Join-Path $pres 'mine'))) {
  Set-TestCfg (', "workMode": "team", "transferDir": ' + (ConvertTo-Json $same))
  $xs = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $id1
  Check ((-not $xs.ok) -and $xs.message.key -eq 'transfer.err.teamFolder' -and @(Get-ChildItem -LiteralPath $xfer -Filter '*.zip').Count -eq $zipsBefore) "send in a team: the saved folder $same is refused, no zip written"
}
# One person with a shared folder: the automatic folder is fine, also when it is saved.
Set-TestCfg (', "workMode": "many", "transferDir": ' + (ConvertTo-Json $xfer))
Check (-not (Get-SynTransferDirProblem)) 'send alone with a shared folder: the automatic folder saved as the choice is accepted'
# No shared folder at all: the default is a folder of this computer, the other computer never sees it.
[System.IO.File]::WriteAllText($cfgPath, '{ "codeRoot": ' + (ConvertTo-Json (Join-Path $Work 'A\code')) + ' }')
$xl = Export-SynSession -Project (Get-ClaudeFolderName $cwd1) -Id $id1
Check ((-not $xl.ok) -and $xl.message.key -eq 'transfer.err.localFolder' -and -not $xl.package -and @(Get-ChildItem -LiteralPath $xfer -Filter '*.zip').Count -eq $zipsBefore) 'send without a shared folder: refused before any file is written'
[System.IO.File]::WriteAllText($cfgPath, '{ "transferDir": ' + (ConvertTo-Json (Get-SynTransferDir)) + ' }')
Check ((Get-SynTransferDirProblem) -eq 'transfer.err.localFolder') 'send without a shared folder: the local folder saved as the choice is refused too'
[System.IO.File]::WriteAllText($cfgPath, $cfgKeep)

$env:SYNEDRIA_SKIP_RUNNING_CHECK = ''
$env:COMPUTERNAME = $realName
Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
