# test-file.ps1 - save conversations of a FAKE computer A to one file, and open the file on FAKE computers
# B, C ... (app\lib\sessionfile.ps1). No shared folder. Also files that are damaged or made to do harm.
# Every "computer" has its own Synedria home, Claude projects folder, Claude Desktop data folder and Downloads
# folder under -Work. Never touches your real ~/.claude, your real Claude Desktop data or your real Downloads.
# ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-file.ps1

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-file'))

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

function Use-Pc([string]$which) {
  $base = Join-Path $Work $which
  $env:SYNEDRIA_HOME = Join-Path $base 'home'
  $env:SYNEDRIA_PROJECTS_ROOT = Join-Path $base 'projects'
  $env:SYNEDRIA_DESKTOP_DIR = Join-Path $base 'desktop'
  $env:SYNEDRIA_DOWNLOADS_DIR = Join-Path $base 'Downloads'
  $env:COMPUTERNAME = 'PC-' + $which
  if (-not (Test-Path -LiteralPath $env:SYNEDRIA_HOME)) {
    New-Item -ItemType Directory -Force -Path $env:SYNEDRIA_HOME, $env:SYNEDRIA_PROJECTS_ROOT, (Join-Path $base 'code') | Out-Null
    # A team with no own transfer folder: "Send" refuses here. A file needs no shared folder at all.
    $c = '{ "workMode": "team", "codeRoot": ' + (ConvertTo-Json (Join-Path $base 'code')) + ' }'
    [System.IO.File]::WriteAllText((Join-Path $env:SYNEDRIA_HOME 'config.json'), $c)
  }
}
Use-Pc 'A'
$env:SYNEDRIA_SKIP_RUNNING_CHECK = '1'
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function New-File([string]$p, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
  [System.IO.File]::WriteAllText($p, $text, $utf8)
}
function Add-Text([string]$p, [string]$text) { [System.IO.File]::AppendAllText($p, $text, $utf8) }
function Sha([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() }
function Esc([string]$s) { return $s.Replace('\', '\\') }
function Tree([string]$dir) {
  if (-not (Test-Path -LiteralPath $dir)) { return @() }
  return @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force | ForEach-Object { $_.FullName })
}
# Path -> SHA-256 of every file of the Claude folders of the computer in use.
function Get-Snap {
  $h = @{}
  foreach ($p in @(Tree $env:SYNEDRIA_PROJECTS_ROOT) + @(Tree $env:SYNEDRIA_DESKTOP_DIR)) { $h[$p] = Sha $p }
  return $h
}
function Test-SameSnap($a, $b) {
  if ($a.Count -ne $b.Count) { return $false }
  foreach ($k in $a.Keys) { if ($a[$k] -ne $b[$k]) { return $false } }
  return $true
}
function Get-TmpCount { return @(Get-ChildItem -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'tmp') -Recurse -Force -ErrorAction SilentlyContinue).Count }
function Line([string]$sid, [string]$cwd, [string]$ts, [string]$text) {
  return '{"type":"user","sessionId":"' + $sid + '","cwd":"' + (Esc $cwd) + '","timestamp":"' + $ts + '","message":{"role":"user","content":"' + $text + '"}}' + "`n"
}
function Pick([string]$project, [string]$id) { return [pscustomobject]@{ project = $project; id = $id } }
function Item([int]$n, [string]$dir, [bool]$force) { return [pscustomobject]@{ n = $n; targetCwd = $dir; force = $force } }
# The page sends the file as a stream. Here the stream is the file.
function Open-TestFile([string]$path) {
  $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read)
  try { return (Receive-SynFile $fs $fs.Length) } finally { $fs.Close() }
}
function New-TestZip([string]$path, $entries, [switch]$Store) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
  $level = [System.IO.Compression.CompressionLevel]::Optimal
  if ($Store) { $level = [System.IO.Compression.CompressionLevel]::NoCompression }
  $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Create)
  $z = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false, [System.Text.Encoding]::UTF8)
  try {
    foreach ($k in $entries.Keys) {
      $e = $z.CreateEntry($k, $level)
      $s = $e.Open()
      $b = [byte[]]$entries[$k]
      try { $s.Write($b, 0, $b.Length) } finally { $s.Close() }
    }
  } finally { $z.Dispose(); $fs.Close() }
}
function Read-Zip([string]$path) {
  $out = [ordered]@{}
  $z = [System.IO.Compression.ZipFile]::OpenRead($path)
  try {
    foreach ($e in $z.Entries) {
      $ms = New-Object System.IO.MemoryStream
      $st = $e.Open(); try { $st.CopyTo($ms) } finally { $st.Close() }
      $out[$e.FullName] = $ms.ToArray()
    }
  } finally { $z.Dispose() }
  return $out
}

# ---------- fake data on computer A ----------
$acc = '11111111-aaaa-4aaa-8aaa-111111111111'
$org = '22222222-bbbb-4bbb-8bbb-222222222222'
$id1 = 'aaaaaaaa-0000-4000-8000-000000000001'
$idPrior = 'aaaaaaaa-0000-4000-8000-000000000009'
$id2 = 'aaaaaaaa-0000-4000-8000-000000000002'
$idGone = 'aaaaaaaa-0000-4000-8000-000000000003'
$ds1 = 'local_bbbbbbbb-0000-4000-8000-000000000001'
$ds2 = 'local_bbbbbbbb-0000-4000-8000-000000000002'
$cwd1 = Join-Path $Work 'code\eclipse'
New-Item -ItemType Directory -Force -Path $cwd1 | Out-Null
$cwdGone = 'Q:\_gone\proj2'
$greek = -join [char[]](0x0394, 0x03bf, 0x03ba, 0x03b9, 0x03bc, 0x03ae)
$title1 = "eClipse $greek 1/2"
$folder1 = Get-ClaudeFolderName $cwd1
$folderGone = Get-ClaudeFolderName $cwdGone
$projA = Join-Path $env:SYNEDRIA_PROJECTS_ROOT $folder1
$t1 = Join-Path $projA "$id1.jsonl"
$t2 = Join-Path $projA "$id2.jsonl"
New-File $t1 ((Line $id1 $cwd1 '2026-12-01T10:00:00.000Z' "first $greek") + (Line $id1 $cwd1 '2026-12-01T10:05:00.000Z' 'second'))
New-File (Join-Path $projA "$idPrior.jsonl") (Line $idPrior $cwd1 '2026-11-30T09:00:00.000Z' 'before the reset')
New-File $t2 (Line $id2 $cwd1 '2026-12-02T09:00:00.000Z' 'conversation two')
New-File (Join-Path $projA "$id1\tool-results\out 1.txt") 'tool output'
New-File (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folderGone\$idGone.jsonl") (Line $idGone $cwdGone '2026-12-03T08:00:00.000Z' 'moved project')
$deskA = Join-Path $env:SYNEDRIA_DESKTOP_DIR "claude-code-sessions\$acc\$org"
function Get-RecText([string]$ds, [string]$cli, [string]$prior, [string]$title, [int64]$at) {
  return '{"sessionId":"' + $ds + '","cliSessionId":"' + $cli + '","cwd":"' + (Esc $cwd1) + '","originCwd":"' + (Esc $cwd1) + '","lastActivityAt":' + $at + ',"isArchived":false,"title":"' + $title + '","priorCliSessionIds":[' + $prior + ']}'
}
New-File (Join-Path $deskA "$ds1.json") (Get-RecText $ds1 $id1 ('"' + $idPrior + '"') $title1 1796119500000)
New-File (Join-Path $deskA "$ds2.json") (Get-RecText $ds2 $id2 '' 'two' 1796202000000)
$snapA = Get-Snap
$script:shaT2 = Sha $t2
$t2orig = Join-Path $Work 't2-first.jsonl'
[System.IO.File]::Copy($t2, $t2orig)
$hostileDir = Join-Path $Work 'held'
$downA = $env:SYNEDRIA_DOWNLOADS_DIR
$day = (Get-Date).ToString('yyyy-MM-dd')

# ---------- save (A) ----------
Check ((Save-SynSessionsFile @()).message.key -eq 'file.err.nothingChosen') 'save: nothing chosen, refused'
$bad = Save-SynSessionsFile @((Pick '..\..\Windows' $id1), (Pick $folder1 '..\x'))
Check ((-not $bad.ok) -and $bad.message.key -eq 'file.err.save' -and @($bad.failed).Count -eq 2 -and @(Tree $downA).Count -eq 0) 'save: path tricks in the project or the id find nothing, no file'
$one = Save-SynSessionsFile @(Pick $folder1 $id1)
Check ([bool]$one.ok -and $one.conversations -eq 1 -and $one.message.key -eq 'file.saved') "save one: ok ($($one.message.key) $($one.message.vars.error))"
Check ($one.file -eq "Synedria - eClipse $greek 1 2 - $day.zip" -and (Test-Path -LiteralPath (Join-Path $downA $one.file))) "save one: in Downloads, named after the title and the day ($($one.file))"
$zip1 = Read-Zip $one.path
$man1 = ConvertFrom-Json ($utf8.GetString([byte[]]$zip1['manifest.json']))
Check ($man1.formatVersion -eq 1 -and $zip1.Count -eq 5 -and $man1.session.title -eq $title1) 'save one: the same package that "Send" writes (version 1)'
$again = Save-SynSessionsFile @(Pick $folder1 $id1)
Check ($again.file -eq "Synedria - eClipse $greek 1 2 - $day (2).zip" -and @(Tree $downA).Count -eq 2) 'save again: a second name, the first file is not replaced'
$many = Save-SynSessionsFile @((Pick $folder1 $id1), (Pick $folder1 $idPrior), (Pick $folder1 $id2), (Pick $folderGone $idGone), (Pick $folder1 'aaaaaaaa-0000-4000-8000-00000000ffff'))
Check ([bool]$many.ok -and $many.conversations -eq 3 -and $many.merged -eq 1 -and @($many.failed).Count -eq 1) "save several: 3 conversations, one row was part of another, one not found ($($many.conversations) $($many.merged) $(@($many.failed).Count))"
Check ($many.file -eq "Synedria - eclipse, proj2 (3) - $day.zip") "save several: named after the projects ($($many.file))"
$part = Save-SynSessionsFile @(Pick $folder1 $idPrior)
$manP = ConvertFrom-Json ($utf8.GetString([byte[]](Read-Zip $part.path)['manifest.json']))
Check ($part.ok -and $manP.session.mainCliSessionId -eq $id1 -and $manP.session.lastActivityAt -eq '2026-12-01T10:05:00.000Z') 'save an older part alone: the file holds the whole conversation, with its last date'
$zipM = Read-Zip $many.path
$manM = ConvertFrom-Json ($utf8.GetString([byte[]]$zipM['manifest.json']))
Check ($manM.format -eq 'synedria-transfer' -and $manM.formatVersion -eq 2 -and @($manM.packages).Count -eq 3 -and $zipM.Contains('packages/0003.zip')) 'save several: version 2, three packages inside'
Check (@($many.warnings | Where-Object { $_.key -eq 'file.warn.noDesktop' -and $_.vars.n -eq 1 }).Count -eq 1 -and @($many.warnings | Where-Object { $_.key -eq 'file.warn.merged' }).Count -eq 1) 'save several: says which are only for a terminal and what was merged'
Check ((Get-TmpCount) -eq 0) 'save: no temporary file left'
Check (Test-SameSnap $snapA (Get-Snap)) 'save: the conversations on A are untouched'
Check ((Get-SynTransferDirProblem) -eq 'transfer.err.teamFolder') 'save works in a team without a transfer folder; "Send" there stays refused'
$keepMax = $script:SynLimits.conversations
$script:SynLimits.conversations = 1
Check ((Save-SynSessionsFile @((Pick $folder1 $id1), (Pick $folder1 $id2))).message.key -eq 'file.err.tooMany') 'save: too many conversations for one file, refused'
$script:SynLimits.conversations = $keepMax
$script:SynLimits.fileBytes = 10
Check ((Save-SynSessionsFile @(Pick $folder1 $id1)).message.key -eq 'file.err.tooLargeSave' -and (Get-TmpCount) -eq 0) 'save: larger than the limit, refused, no temporary file left'
$script:SynLimits.fileBytes = 4GB
$script:SynLimits.spareBytes = 1PB
Check ((Save-SynSessionsFile @(Pick $folder1 $id1)).message.key -eq 'file.err.noSpace' -and (Get-TmpCount) -eq 0) 'save: a full disk, refused, no temporary file left'
$script:SynLimits.spareBytes = 200MB

# File names.
$rtl = [string][char]0x202e
Check ((Get-SynFileNameText ('a/b:c*?"<>|d' + $rtl + 'gpj. ') 60) -eq 'a b c d gpj') 'file name: forbidden and invisible characters out, no dot at the end'
$emoji = [char]::ConvertFromUtf32(0x1F600)
Check ((Get-SynFileNameText ('abc' + $emoji) 4) -eq 'abc') 'file name: an emoji is not cut in half'

# ---------- the file in a transfer folder ----------
Use-Pc 'T'
$xfer = Join-Path $Work 'T\own-transfer'
New-Item -ItemType Directory -Force -Path $xfer | Out-Null
[System.IO.File]::WriteAllText((Join-Path $env:SYNEDRIA_HOME 'config.json'), '{ "transferDir": ' + (ConvertTo-Json $xfer) + ' }')
[System.IO.File]::Copy($many.path, (Join-Path $xfer 'many.zip'))
[System.IO.File]::Copy($one.path, (Join-Path $xfer 'one.zip'))
$lt = Get-SynTransferList
Check (@($lt.packages | Where-Object { $_.name -eq 'many.zip' -and $_.error -eq 'transfer.err.severalInFile' }).Count -eq 1) 'transfer folder: a file with several conversations says how to open it'
Check (@($lt.packages | Where-Object { $_.name -eq 'one.zip' -and $_.valid }).Count -eq 1) 'transfer folder: a file with one conversation is a normal package'

# ---------- open (B) ----------
Use-Pc 'B'
$deskB = Join-Path $env:SYNEDRIA_DESKTOP_DIR "claude-code-sessions\$acc\$org"
New-Item -ItemType Directory -Force -Path $deskB | Out-Null
$projB = Join-Path $env:SYNEDRIA_PROJECTS_ROOT $folder1
$new2 = Join-Path $Work 'B\code\Other Name'
New-Item -ItemType Directory -Force -Path $new2 | Out-Null
$p = Open-TestFile $many.path
Check ([bool]$p.ok -and @($p.conversations).Count -eq 3 -and (@($p.conversations | ForEach-Object { $_.state }) -join ',') -eq 'new,new,choose') "open: the plan, one line per conversation ($(@($p.conversations | ForEach-Object { $_.state }) -join ','))"
Check ($p.conversations[0].title -eq $title1 -and $p.conversations[0].fromComputer -eq 'PC-A' -and @($p.folders) -contains $new2) 'open: title, sending computer, the folders to choose from'
Check (@(Tree $env:SYNEDRIA_PROJECTS_ROOT).Count -eq 0 -and @(Tree $env:SYNEDRIA_DESKTOP_DIR).Count -eq 0) 'open: nothing written to the Claude folders'
Check ((Invoke-SynFileImport $p.id @()).message.key -eq 'file.err.nothingChosen') 'import: nothing chosen, refused'
Check ((Invoke-SynFileImport ('0' * 32) @(Item 1 '' $false)).message.key -eq 'file.err.gone') 'import: another id, refused'
$x = Invoke-SynFileImport $p.id @((Item 1 '' $false), (Item 3 '' $false))
Check ((-not $x.applied) -and $x.n -eq 3 -and $x.message.key -eq 'transfer.err.chooseTarget' -and @(Tree $env:SYNEDRIA_PROJECTS_ROOT).Count -eq 0) 'import: one of them has no folder yet, nothing at all is written'
foreach ($d in 'C:\no such folder here', '..\x', '\\server\share', 'Other Name', 'C:\') {
  $y = Get-SynFilePlan $p.id @(Item 3 $d $false)
  Check ($y.ok -and $y.conversations[2].state -eq 'choose' -and $y.conversations[2].message.key -eq 'file.err.badFolder') "choose where: '$d' refused"
}
$typed = '"' + $new2.ToLowerInvariant() + '\"'
$p2 = Get-SynFilePlan $p.id @(Item 3 $typed $false)
Check ($p2.conversations[2].state -eq 'new' -and (Split-Path -Leaf $p2.conversations[2].targetCwd) -ceq 'Other Name' -and (Test-Path -LiteralPath $p2.conversations[2].targetCwd) -and $p2.conversations[2].pathMode -eq 'changed') "choose where: a pasted path with quotes, with the capital letters of the disk ($($p2.conversations[2].targetCwd))"
function Test-SynMoveBlocked { return $true }
$x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
Check ((-not $x.applied) -and $x.message.key -eq 'file.err.claudeRunning' -and @(Tree $env:SYNEDRIA_PROJECTS_ROOT).Count -eq 0 -and (Test-SynFileOpen $p.id)) 'import: Claude is open, nothing written, the file stays open'
. (Join-Path $repo 'app\lib\move.ps1')
$a = Invoke-SynFileImport $p.id @((Item 1 '' $false), (Item 2 '' $false), (Item 3 $typed $false))
Check ([bool]$a.ok -and $a.applied -and $a.conversations -eq 3 -and $a.terminalOnly -eq 1 -and $a.message.key -eq 'file.imported') "import: three conversations ($($a.message.key) $($a.message.vars.error))"
$tB1 = Join-Path $projB "$id1.jsonl"
$tB2 = Join-Path $projB "$id2.jsonl"
Check ((Sha $tB1) -eq (Sha $t1) -and (Sha $tB2) -eq (Sha $t2) -and (Test-Path -LiteralPath (Join-Path $projB "$id1\tool-results\out 1.txt")) -and (Test-Path -LiteralPath (Join-Path $deskB "$ds1.json"))) 'import: transcripts, the folder next to one, Desktop records'
Check (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_PROJECTS_ROOT ((Get-ClaudeFolderName $p2.conversations[2].targetCwd) + "\$idGone.jsonl"))) 'import: the conversation of the missing project is under the chosen folder'
$recs = @(Get-ChildItem -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'backups') -Filter '*-transfer-import.json' -File)
Check ($recs.Count -eq 1 -and (Read-SynJson $recs[0].FullName).conversations -eq 3 -and (Get-SynTransferList).imports[0].conversations -eq 3) 'import: ONE record for the whole import'
Check ((Get-TmpCount) -eq 0 -and (Invoke-SynFileImport $p.id @(Item 1 '' $false)).gone) 'import: the file is closed afterwards, no temporary file left'
$p = Open-TestFile $many.path
Check ($p.conversations[0].state -eq 'same' -and $p.conversations[1].state -eq 'same') 'open again: the same here, nothing to import'
Check ((Invoke-SynFileImport $p.id @(Item 1 '' $false)).message.key -eq 'transfer.err.nothing') 'import again: nothing to do'
Close-SynFile
Check ((Get-TmpCount) -eq 0) 'close: no temporary file left'

# Only the line of the Claude Desktop list is different: another title and a later time, the same messages.
Use-Pc 'A'
$recA2 = Join-Path $deskA "$ds2.json"
$keepRec = [System.IO.File]::ReadAllText($recA2)
[System.IO.File]::WriteAllText($recA2, (Get-RecText $ds2 $id2 '' 'two renamed' 1796203000000).Replace('"isArchived":false', '"isArchived":true'), $utf8)
$ren = Save-SynSessionsFile @(Pick $folder1 $id2)
Use-Pc 'B'
$p = Open-TestFile $ren.path
Check ($p.conversations[0].state -eq 'list' -and $p.conversations[0].replace -eq 1) "plan: only the list is different, not 'new messages' ($($p.conversations[0].state))"
$x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
$rb2 = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $deskB "$ds2.json"), $utf8))
Check ($x.ok -and $rb2.title -eq 'two renamed' -and -not $rb2.isArchived -and $x.inDesktop -eq 1 -and $x.archived -eq 0) 'import: the title comes, "archived" of this computer stays'
$null = Undo-SynTransferImport $x.manifest
Use-Pc 'H'
New-Item -ItemType Directory -Force -Path (Join-Path $env:SYNEDRIA_DESKTOP_DIR "claude-code-sessions\$acc\$org") | Out-Null
$p = Open-TestFile $ren.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
Check ($x.ok -and $x.inDesktop -eq 0 -and $x.archived -eq 1 -and $x.terminalOnly -eq 0) 'import: an archived conversation is counted as archived'
$null = Undo-SynTransferImport $x.manifest
New-File (Join-Path $env:SYNEDRIA_DESKTOP_DIR ("claude-code-sessions\$acc\$org\deleted_" + $ds2.Substring(6))) '1793000000000'
$p = Open-TestFile $ren.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
Check ($x.ok -and $x.deleted -eq 1 -and $x.inDesktop -eq 0 -and $x.archived -eq 0 -and $x.terminalOnly -eq 0) 'import: a conversation that was deleted here before is not counted as "in the list"'
Use-Pc 'A'
[System.IO.File]::WriteAllText($recA2, $keepRec, $utf8)

# ---------- the rules of 0.9.2: more, here, both ----------
Use-Pc 'A'
Add-Text $t2 (Line $id2 $cwd1 '2026-12-05T09:00:00.000Z' 'A went on in two')
$upd = Save-SynSessionsFile @((Pick $folder1 $id1), (Pick $folder1 $id2))
Use-Pc 'B'
Add-Text $tB1 (Line $id1 $cwd1 '2026-12-06T09:00:00.000Z' 'B went on in one')
$p = Open-TestFile $upd.path
Check ($p.conversations[0].state -eq 'here' -and $p.conversations[1].state -eq 'more') "plan: longer here; the other computer added ($($p.conversations[0].state) $($p.conversations[1].state))"
$snapB = Get-Snap
$x = Invoke-SynFileImport $p.id @((Item 1 '' $false), (Item 2 '' $false))
Check ((-not $x.applied) -and $x.needsConfirm -and @($x.titles)[0] -eq $title1 -and (Test-SameSnap $snapB (Get-Snap))) 'import: a conflict without an answer stops everything, also the conversation without a conflict'
$x = Invoke-SynFileImport $p.id @(Item 2 '' $false)
Check ([bool]$x.ok -and (Sha $tB2) -eq (Sha $t2)) 'import: only the conversation without a conflict, no question'
Use-Pc 'A'
Add-Text $t1 (Line $id1 $cwd1 '2026-12-07T09:00:00.000Z' 'A went on in one, later than B')
Add-Text $t2 (Line $id2 $cwd1 '2026-12-07T10:00:00.000Z' 'A again in two')
$both = Save-SynSessionsFile @((Pick $folder1 $id1), (Pick $folder1 $id2))
Use-Pc 'B'
$p = Open-TestFile $both.path
Check ($p.conversations[0].state -eq 'both' -and $p.conversations[1].state -eq 'more') 'plan: continued on both computers'
$snapB = Get-Snap
$textB = [System.IO.File]::ReadAllText($tB1)
$x = Invoke-SynFileImport $p.id @((Item 1 '' $true), (Item 2 '' $false))
Check ([bool]$x.ok -and (Sha $tB1) -eq (Sha $t1) -and (Sha $tB2) -eq (Sha $t2)) 'import: with the answer "replace"'
$rec = Read-SynJson (Join-Path $env:SYNEDRIA_HOME ('backups\' + $x.manifest))
$bk = @($rec.items | Where-Object { $_.target -eq $tB1 })[0].backup
Check ($bk -and [System.IO.File]::ReadAllText($bk) -eq $textB) 'import: the replaced copy is in the backups'
$u = Undo-SynTransferImport $x.manifest
Check ([bool]$u.ok -and (Test-SameSnap $snapB (Get-Snap))) 'ONE undo: both conversations are as before the import'

Check ((Get-SynUndoInfo $x.manifest).ok) 'undo: what happened since the import can be asked first'

# ---------- Claude was closed here: lines without a message ----------
# A saves, goes on; here Claude was only closed. And the titles: the one that was given last stays.
$idQ = 'aaaaaaaa-0000-4000-8000-0000000000c1'
$dsQ = 'local_bbbbbbbb-0000-4000-8000-0000000000c1'
$baseQ = (Line $idQ $cwd1 '2027-01-02T10:00:00.000Z' 'one') + (Line $idQ $cwd1 '2027-01-02T10:01:00.000Z' 'two')
$closeQ = '{"type":"last-prompt","lastPrompt":"two","leafUuid":"u","sessionId":"' + $idQ + '"}' + "`n" + '{"type":"data-flow-records","v":1,"snapshot":true,"records":[{"uuid":"x"}],"sessionId":"' + $idQ + '"}' + "`n" +
  '{"type":"bridge-session","sessionId":"' + $idQ + '","bridgeSessionId":"b","lastSequenceNum":1}' + "`n" + '{"type":"api-request-route","provider":"p","credential":"c","sessionId":"' + $idQ + '"}' + "`n" +
  '{"type":"cost-state","totalCostUSD":1,"modelUsage":{},"sessionId":"' + $idQ + '"}' + "`n"
$moreQ = '{"type":"tools-used","tools":[],"sessionId":"' + $idQ + '"}' + "`n" + (Line $idQ $cwd1 '2027-01-02T11:00:00.000Z' 'three')
function NameLine([string]$title) { return '{"type":"custom-title","customTitle":"' + $title + '","sessionId":"' + $idQ + '"}' + "`n" }
function Set-Talk([string]$which, [string]$text, [string]$title, [string]$at, [int64]$last, [string]$link) {
  Use-Pc $which
  New-File (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$idQ.jsonl") $text
  # '-': no title file, '?': a title file without a time.
  $tf = Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$idQ\custom-title.json"
  if (Test-Path -LiteralPath $tf) { [System.IO.File]::Delete($tf) }
  if ($at -eq '?') { New-File $tf ('{"customTitle":"' + $title + '"}') }
  elseif ($at -ne '-') { New-File $tf ('{"customTitle":"' + $title + '","by":"host","at":"' + $at + '","onServer":{"session":"' + $link + '","title":"' + $title + '"}}') }
  New-File (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$idQ\ccr-tip.json") ('{"eventId":"' + $link + '","updatedAt":1}')
  New-File (Join-Path $env:SYNEDRIA_DESKTOP_DIR "claude-code-sessions\$acc\$org\$dsQ.json") (Get-RecText $dsQ $idQ '' $title $last)
}
$at1 = '2027-01-02T10:00:30.000Z'
$at2 = '2027-01-02T12:00:00.000Z'
# name; here: text, title, its time, last activity; there: the same; state; title afterwards; the transcript comes
$casesQ = @(
  @('closed here, went on there', ($baseQ + $closeQ), 'T', $at1, 5000, ($baseQ + $moreQ), 'T', $at1, 9000, 'more', 'T', $true),
  @('closed here, another Remote Control link only', ($baseQ + $closeQ), 'T', $at1, 5000, $baseQ, 'T', $at1, 5000, 'same', 'T', $false),
  @('closed on both, the record here is newer: nothing to ask', ($baseQ + $closeQ), 'T', $at1, 9000, ($baseQ + $closeQ + $closeQ), 'T', $at1, 5000, 'same', 'T', $false),
  @('went on here, closed there', ($baseQ + $moreQ), 'T', $at1, 9000, ($baseQ + $closeQ), 'T', $at1, 5000, 'here', 'T', $false),
  @('went on here after closing, went on there', ($baseQ + $closeQ + $moreQ), 'T', $at1, 9000, ($baseQ + $moreQ.Replace('three', 'other')), 'T', $at1, 9500, 'both', 'T', $false),
  @('renamed there, no message', ($baseQ + $closeQ), 'T', $at1, 5000, ($baseQ + (NameLine 'New')), 'New', $at2, 6000, 'list', 'New', $true),
  @('renamed here, no message', ($baseQ + (NameLine 'Mine')), 'Mine', $at2, 5000, ($baseQ + $closeQ), 'T', $at1, 5000, 'same', 'Mine', $false),
  @('renamed here, went on there', ($baseQ + (NameLine 'Mine')), 'Mine', $at2, 5000, ($baseQ + $moreQ), 'T', $at1, 9000, 'more', 'Mine', $true),
  @('renamed there, went on here', ($baseQ + $moreQ), 'T', $at1, 9000, ($baseQ + (NameLine 'New')), 'New', $at2, 6000, 'here', 'T', $false),
  @('first title there, no message', ($baseQ + $closeQ), 'T', '-', 5000, ($baseQ + (NameLine 'New')), 'New', $at2, 6000, 'list', 'New', $true),
  @('first title here, went on there', ($baseQ + (NameLine 'Mine')), 'Mine', $at2, 5000, ($baseQ + $moreQ), 'T', '-', 9000, 'more', 'Mine', $true),
  @('titles without a time, went on there', ($baseQ + $closeQ), 'Mine', '?', 5000, ($baseQ + $moreQ), 'T', '?', 9000, 'more', 'T', $true),
  @('titles without a time, only opened there later', ($baseQ + $closeQ), 'Mine', '?', 5000, ($baseQ + $closeQ + $closeQ), 'T', '?', 9000, 'same', 'Mine', $false),
  @('only opened there later', ($baseQ + $closeQ), 'T', $at1, 5000, ($baseQ + $closeQ + $closeQ), 'T', $at1, 9000, 'same', 'T', $false),
  @('the same messages, renamed here', $baseQ, 'Mine', $at2, 9000, $baseQ, 'T', $at1, 5000, 'same', 'Mine', $false)
)
foreach ($q in $casesQ) {
  Set-Talk 'A' $q[5] $q[6] $q[7] (1798884000000 + $q[8]) 'link-a'
  $saved = Save-SynSessionsFile @(Pick $folder1 $idQ)
  Set-Talk 'Q' $q[1] $q[2] $q[3] (1798884000000 + $q[4]) 'link-q'
  $tQ = Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$idQ.jsonl"
  $snapQ = Get-Snap
  $p = Open-TestFile $saved.path
  $c = $p.conversations[0]
  Check ($c.state -eq $q[9]) "$($q[0]): $($c.state) (conflict=$($c.conflict) replace=$($c.replace) both=$($c.both))"
  Check (($c.conflict -gt 0) -eq (@('here', 'both') -contains $q[9])) "$($q[0]): a question only when this computer has messages of its own"
  $x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
  $comes = ($x.applied -and [System.IO.File]::ReadAllText($tQ) -ceq $q[5])
  Check ($comes -eq $q[11] -and ($x.applied -or (Test-SameSnap $snapQ (Get-Snap)))) "$($q[0]): the transcript of the other computer comes only when it must"
  $recQ = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $env:SYNEDRIA_DESKTOP_DIR "claude-code-sessions\$acc\$org\$dsQ.json"), $utf8))
  $jsonQ = [pscustomobject]@{ customTitle = $recQ.title }
  if (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$idQ\custom-title.json")) { $jsonQ = ConvertFrom-Json ([System.IO.File]::ReadAllText((Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$idQ\custom-title.json"), $utf8)) }
  Check ($recQ.title -ceq $q[10] -and $jsonQ.customTitle -ceq $q[10]) "$($q[0]): the title is $($q[10]) in the list and in its file ($($recQ.title), $($jsonQ.customTitle))"
  if ($x.applied) {
    Add-Text $tQ $closeQ
    Check ((Get-SynUndoInfo $x.manifest).changed -eq 0) "$($q[0]): Claude was opened and closed after the import, nobody wrote: Undo does not warn"
    Add-Text $tQ (Line $idQ $cwd1 '2027-01-02T15:00:00.000Z' 'after the import')
    if ($comes) { Check ((Get-SynUndoInfo $x.manifest).changed -eq 1) "$($q[0]): a message after the import is counted" }
    $u = Undo-SynTransferImport $x.manifest
    if ($comes) { Check ($u.ok -and (Test-SameSnap $snapQ (Get-Snap))) "$($q[0]): Undo brings back every byte, also the lines of closing" }
  }
  Close-SynFile
}

# No new message, but the file has a tool result or an older part that is not here: never "not on this computer".
foreach ($extra in "$idQ\tool-results\a.txt", "$idPrior.jsonl") {
  Set-Talk 'A' ($baseQ + $closeQ + $closeQ) 'T' $at1 1798884005000 'link-a'
  $extraA = Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$extra"
  if ($extra -like '*.txt') { New-File $extraA 'output' }
  else { New-File (Join-Path $env:SYNEDRIA_DESKTOP_DIR "claude-code-sessions\$acc\$org\$dsQ.json") (Get-RecText $dsQ $idQ ('"' + $idPrior + '"') 'T' 1798884005000) }
  $saved = Save-SynSessionsFile @(Pick $folder1 $idQ)
  if ($extra -like '*.txt') { [System.IO.File]::Delete($extraA) }
  Set-Talk 'Q' ($baseQ + $closeQ) 'T' $at1 1798884005000 'link-q'
  $snapQ = Get-Snap
  $p = Open-TestFile $saved.path
  Check ($p.conversations[0].state -eq 'more' -and $p.conversations[0].conflict -eq 0) "only $extra is new: the conversation is here ($($p.conversations[0].state))"
  $x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
  Check ($x.ok -and (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$extra"))) "only $extra is new: it comes"
  Check ((Undo-SynTransferImport $x.manifest).ok -and (Test-SameSnap $snapQ (Get-Snap))) "only ${extra}: Undo"
}
# Renamed here, and the list of Claude Desktop lost the conversation: the new line gets the title of this computer.
Set-Talk 'A' ($baseQ + $moreQ) 'T' $at1 1798884009000 'link-a'
$saved = Save-SynSessionsFile @(Pick $folder1 $idQ)
Set-Talk 'Q' ($baseQ + (NameLine 'Mine')) 'Mine' $at2 1798884005000 'link-q'
$recFileQ = Join-Path $env:SYNEDRIA_DESKTOP_DIR "claude-code-sessions\$acc\$org\$dsQ.json"
[System.IO.File]::Delete($recFileQ)
$p = Open-TestFile $saved.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
Check ($x.ok -and (ConvertFrom-Json ([System.IO.File]::ReadAllText($recFileQ, $utf8))).title -ceq 'Mine') 'renamed here, no line in the list: the new line has the title of this computer'
$null = Undo-SynTransferImport $x.manifest

# ---------- something changes DURING the import ----------
Use-Pc 'G'
$projG = Join-Path $env:SYNEDRIA_PROJECTS_ROOT $folder1
$tG1 = Join-Path $projG "$id1.jsonl"
$tG2 = Join-Path $projG "$id2.jsonl"
New-File $tG1 ((Line $id1 $cwd1 '2026-12-01T10:00:00.000Z' "first $greek"))
$both12 = @((Item 1 '' $true), (Item 2 '' $false))
$realRun = ${function:New-SynImportRun}
$realInstall = ${function:Install-SynImportWork}
$snapG = Get-Snap

# Claude is opened after the plan, before the first file.
$script:blocked = $false
function Test-SynMoveBlocked { return [bool]$script:blocked }
function New-SynImportRun { $script:blocked = $true; return (& $realRun) }
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id $both12
Check ((-not $x.applied) -and $x.message.key -eq 'file.err.claudeRunning' -and (Test-SameSnap $snapG (Get-Snap)) -and (Test-SynFileOpen $p.id)) 'Claude opens before the first file: nothing changes, the file stays open'
Check (@(Get-ChildItem -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'backups') -ErrorAction SilentlyContinue).Count -eq 0) 'nothing was done: no record either'
Set-Item -LiteralPath function:New-SynImportRun -Value $realRun

# Claude is opened after the first conversation.
$script:blocked = $false
function Install-SynImportWork($sorted, $run) { & $realInstall $sorted $run; $script:blocked = $true }
$x = Invoke-SynFileImport $p.id $both12
Check ($x.applied -and $x.ok -and $x.conversations -eq 1 -and @($x.stopped).Count -eq 1 -and $x.stopped[0].key -eq 'file.stop.claude' -and (Test-Path -LiteralPath $tG1) -and -not (Test-Path -LiteralPath $tG2)) "Claude opens in the middle: the first conversation is complete, the second stays out ($($x.conversations) $(@($x.stopped).Count))"
$script:blocked = $false
Set-Item -LiteralPath function:Install-SynImportWork -Value $realInstall
$u = Undo-SynTransferImport $x.manifest
Check ([bool]$u.ok -and (Test-SameSnap $snapG (Get-Snap))) 'and the Undo takes back exactly that'

# A conversation goes on here after the plan: only that one stays out. A new file appears where one had to go.
function New-SynImportRun { Add-Text $tG1 'more'; return (& $realRun) }
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id $both12
Set-Item -LiteralPath function:New-SynImportRun -Value $realRun
Check ($x.applied -and $x.conversations -eq 1 -and @($x.stopped).Count -eq 1 -and $x.stopped[0].key -eq 'file.stop.changed' -and ([System.IO.File]::ReadAllText($tG1)).EndsWith('more') -and (Sha $tG2) -eq $script:shaT2) 'a file changed after the plan: that conversation stays as it is, the other one comes'
$null = Undo-SynTransferImport $x.manifest
function New-SynImportRun { New-File $tG2 'somebody else'; return (& $realRun) }
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 2 '' $false)
Set-Item -LiteralPath function:New-SynImportRun -Value $realRun
Check ((-not $x.applied) -and $x.message.key -eq 'transfer.err.changedNow' -and [System.IO.File]::ReadAllText($tG2) -eq 'somebody else') 'a file appeared where a new one had to go: it is not touched'
Close-SynFile
[System.IO.File]::Delete($tG2)

# The power goes away in the second conversation: no end of the record, only the journal.
$snapG = Get-Snap
$script:round = 0
$realEnd = ${function:Complete-SynImportRecord}
function Install-SynImportWork($sorted, $run) { $script:round++; if ($script:round -eq 1) { & $realInstall $sorted $run } else { throw 'power' } }
function Complete-SynImportRecord($run, $fields) { return ($run.stamp + '-transfer-import.json') }
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id $both12
Set-Item -LiteralPath function:Install-SynImportWork -Value $realInstall
Set-Item -LiteralPath function:Complete-SynImportRecord -Value $realEnd
$row = @((Get-SynTransferList).imports)[0]
Check ($row.manifest -eq $x.manifest -and $row.interrupted -and $row.files -eq 4 -and (Test-Path -LiteralPath $tG1) -and -not (Test-Path -LiteralPath $tG2)) "power cut: the import is in the list as not finished ($($row.files) files)"
Check ((Get-SynUndoInfo $x.manifest).changed -eq 0) 'power cut: nothing continued since'
Add-Text $tG1 (Line $id1 $cwd1 '2026-12-08T09:00:00.000Z' 'went on after the import')
Check ((Get-SynUndoInfo $x.manifest).changed -eq 1) 'before the undo: one conversation continued here'
# A line that was cut in the middle, and a file of somebody else at a place that was never written.
Add-Text (Join-Path $env:SYNEDRIA_HOME ('backups\' + $x.manifest.Replace('.json', '.journal'))) '{"kind":"transc'
New-File $tG2 'somebody else'
$u = Undo-SynTransferImport $x.manifest
Check ((-not $u.ok) -and $u.message.key -eq 'transfer.undoneErrors' -and @($u.errors).Count -eq 1 -and ([string]@($u.errors)[0]).StartsWith("$id2.jsonl") -and [System.IO.File]::ReadAllText($tG2) -eq 'somebody else') "power cut: Undo works from the journal; a file that is neither the old nor the imported one stays, and Undo names it ($(@($u.errors) -join '; '))"
[System.IO.File]::Delete($tG2)
$u = Undo-SynTransferImport $x.manifest
Check ([bool]$u.ok) 'power cut: without that file the second Undo finishes'
Check (Test-SameSnap $snapG (Get-Snap)) 'power cut: after the Undo everything is as before the import'
Check ((Undo-SynTransferImport $x.manifest).message.key -eq 'transfer.err.alreadyUndone' -and @(Tree (Join-Path $env:SYNEDRIA_HOME 'backups') | Where-Object { $_ -like '*.journal' -or $_ -like '*.tmp' }).Count -eq 0) 'power cut: a second Undo is refused, no journal left'

# A new file took its place, but its checksum is wrong afterwards: Undo must take it away.
$realSha = ${function:Get-SynSha256File}
$script:lie = $true
function Get-SynSha256File([string]$path) { if ($script:lie -and $path -eq $tG2) { return ('0' * 64) }; return (& $realSha $path) }
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 2 '' $false)
$script:lie = $false
Check ((-not $x.ok) -and $x.message.key -eq 'file.importedErrors' -and (Test-Path -LiteralPath $tG2)) 'a new file is damaged after it took its place: the import says so'
[System.IO.File]::WriteAllText($tG2, 'damaged')
$u = Undo-SynTransferImport $x.manifest
Set-Item -LiteralPath function:Get-SynSha256File -Value $realSha
Check ([bool]$u.ok -and $u.back -eq 1 -and -not (Test-Path -LiteralPath $tG2)) "and Undo takes the damaged file away ($($u.back) $(@($u.errors) -join '; '))"

# The new file cannot be written completely (a full disk): the file of this computer is not touched.
$realCopy = ${function:Copy-SynFileFlushed}
function Copy-SynFileFlushed([string]$src, [string]$dst, [switch]$New) {
  if ((Split-Path -Leaf $dst) -eq '~syn.tmp') { [System.IO.File]::WriteAllText($dst, 'half'); throw 'disk full' }
  & $realCopy $src $dst -New:$New
}
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $true)
Set-Item -LiteralPath function:Copy-SynFileFlushed -Value $realCopy
Check ((-not $x.ok) -and (Test-SameSnap $snapG (Get-Snap))) 'the disk is full while the new file is written: nothing here changed, no half file left'
$u = Undo-SynTransferImport $x.manifest
Check ([bool]$u.ok -and (Test-SameSnap $snapG (Get-Snap))) 'and Undo has nothing to do'

# The power went away while the helper file was written.
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 2 '' $false)
New-File (Join-Path $projG '~syn.tmp') 'half'
$u = Undo-SynTransferImport $x.manifest
Check ([bool]$u.ok -and (Test-SameSnap $snapG (Get-Snap))) 'a helper file that was left behind goes away with the Undo'

# Windows fails in the middle of a replace: the old file is gone, the new one did not come (error 1176).
$realPlace = ${function:Set-SynFileInPlace}
function Set-SynFileInPlace([string]$new, [string]$target) { if ($target -eq $tG1) { [System.IO.File]::Delete($target); throw 'error 1176' }; & $realPlace $new $target }
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $true)
Check ((-not $x.ok) -and $x.applied -and @($x.errors).Count -eq 1 -and (Test-Path -LiteralPath $tG1) -and (Sha $tG1) -eq $snapG[$tG1]) "a replace that loses the old file: it comes back at once from its backup ($(@($x.errors) -join '; '))"
$u = Undo-SynTransferImport $x.manifest
Check ([bool]$u.ok -and (Test-SameSnap $snapG (Get-Snap))) 'and after the Undo everything is as before'

# The same, and the file cannot be put back at once (the disk does not answer): Undo does it.
function Copy-SynFileFlushed([string]$src, [string]$dst, [switch]$New) {
  if ((Split-Path -Leaf $dst) -eq '~syn.tmp' -and -not (Test-Path -LiteralPath $tG1)) { throw 'no disk' }
  & $realCopy $src $dst -New:$New
}
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $true)
Set-Item -LiteralPath function:Copy-SynFileFlushed -Value $realCopy
Set-Item -LiteralPath function:Set-SynFileInPlace -Value $realPlace
Check ((-not $x.ok) -and @($x.errors).Count -eq 2 -and -not (Test-Path -LiteralPath $tG1)) "the file did not come back: the import says so ($(@($x.errors) -join '; '))"
$u = Undo-SynTransferImport $x.manifest
Check ([bool]$u.ok -and (Test-SameSnap $snapG (Get-Snap))) "and Undo brings it back ($($u.back) $(@($u.errors) -join '; '))"

# The import stopped after the backup, the place is empty, there is only the journal. In the second round the backup
# is gone too, and the only whole copy is the helper file (an Undo stopped between its two steps).
foreach ($only in 'the backup', 'the helper file') {
  $script:backupOf1 = ''
  function Install-SynImportWork($sorted, $run) {
    foreach ($w in $sorted) {
      if ($w.target -ne $tG1) { continue }
      Initialize-SynDir $run.backupDir | Out-Null
      Copy-SynFileFlushed $w.target $w.backupPath -New
      $script:backupOf1 = $w.backupPath
      [System.IO.File]::Delete($w.target)
    }
    throw 'power'
  }
  function Complete-SynImportRecord($run, $fields) { return ($run.stamp + '-transfer-import.json') }
  $p = Open-TestFile $many.path
  $x = Invoke-SynFileImport $p.id @(Item 1 '' $true)
  Set-Item -LiteralPath function:Install-SynImportWork -Value $realInstall
  Set-Item -LiteralPath function:Complete-SynImportRecord -Value $realEnd
  if ($only -eq 'the helper file') { [System.IO.File]::Move($script:backupOf1, (Join-Path $projG '~syn.tmp')) }
  $empty = -not (Test-Path -LiteralPath $tG1)
  $u = Undo-SynTransferImport $x.manifest
  Check ($empty -and [bool]$u.ok -and $u.back -eq 1 -and (Test-SameSnap $snapG (Get-Snap))) "a journal with an empty place, the whole copy is ${only}: Undo brings the file back ($($u.back) $(@($u.errors) -join '; '))"
}

# The place is empty and the backup is damaged: Undo never says "done".
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $true)
$recPath = Join-Path $env:SYNEDRIA_HOME ('backups\' + $x.manifest)
$rec = Read-SynJson $recPath
$it1 = @($rec.items | Where-Object { $_.target -eq $tG1 })[0]
$it1.placed = $false
Write-SynJson $recPath $rec
$keep = [System.IO.File]::ReadAllBytes($it1.backup)
[System.IO.File]::WriteAllText($it1.backup, 'half')
[System.IO.File]::Delete($tG1)
$u1 = Undo-SynTransferImport $x.manifest
[System.IO.File]::WriteAllBytes($it1.backup, $keep)
$u2 = Undo-SynTransferImport $x.manifest
Check ((-not $u1.ok) -and @($u1.errors).Count -eq 1 -and [bool]$u2.ok -and (Test-SameSnap $snapG (Get-Snap))) "an empty place and a damaged backup: an error, and the next Undo works ($(@($u1.errors) -join '; '))"

# An antivirus holds the file for a moment: the replace is tried again.
$heldA = Join-Path $hostileDir 'new.txt'
$heldB = Join-Path $hostileDir 'old.txt'
New-File $heldA 'new'
New-File $heldB 'old'
$hold = Start-Job -ArgumentList $heldB -ScriptBlock { param($f) $h = [System.IO.File]::Open($f, 'Open', 'Read', 'None'); [System.IO.File]::WriteAllText($f + '.held', 'x'); Start-Sleep -Milliseconds 400; $h.Close() }
for ($i = 0; $i -lt 300 -and -not (Test-Path -LiteralPath ($heldB + '.held')); $i++) { Start-Sleep -Milliseconds 100 }
Set-SynFileInPlace $heldA $heldB
Check ([System.IO.File]::ReadAllText($heldB) -eq 'new' -and -not (Test-Path -LiteralPath $heldA)) 'a file that another program holds for a moment: replaced at a later attempt'
$null = Wait-Job $hold
Remove-Job $hold -Force

# The free space: every new file, every backup, and the largest file once more (the helper file).
$realSpace = ${function:Test-SynFreeSpace}
$script:asked = [int64]0
$p = Open-TestFile $many.path
function Test-SynFreeSpace([string]$path, [int64]$need) { $script:asked = $need; return $false }
$x = Invoke-SynFileImport $p.id @(Item 2 '' $false)
Set-Item -LiteralPath function:Test-SynFreeSpace -Value $realSpace
Check ($x.message.key -eq 'file.err.noSpace' -and $script:asked -eq (2 * (Get-Item -LiteralPath $t2orig).Length) -and (Test-SameSnap $snapG (Get-Snap))) "free space: asked for $($script:asked) bytes"
Close-SynFile

# An Undo that could not do one file: the button stays, the second try finishes it.
$p = Open-TestFile $many.path
$x = Invoke-SynFileImport $p.id @(Item 1 '' $true)
$rec = Read-SynJson (Join-Path $env:SYNEDRIA_HOME ('backups\' + $x.manifest))
$bk = @($rec.items | Where-Object { $_.backup })[0].backup
$keep = [System.IO.File]::ReadAllBytes($bk)
[System.IO.File]::WriteAllText($bk, 'half')
$u1 = Undo-SynTransferImport $x.manifest
[System.IO.File]::WriteAllBytes($bk, $keep)
$u2 = Undo-SynTransferImport $x.manifest
Check ((-not $u1.ok) -and [bool]$u2.ok -and $u2.back -eq 1 -and (Test-SameSnap $snapG (Get-Snap))) "Undo with one error: the second try does only the rest ($($u1.back) $($u2.back))"
. (Join-Path $repo 'app\lib\move.ps1')

# ---------- old packages, newer files ----------
Use-Pc 'A'
[System.IO.File]::WriteAllText((Join-Path $env:SYNEDRIA_HOME 'config.json'), '{ "transferDir": ' + (ConvertTo-Json (Join-Path $Work 'A\own-transfer')) + ' }')
$old = Export-SynSession -Project $folder1 -Id $id2
Use-Pc 'C'
$p = Open-TestFile $old.path
Check ([bool]$old.ok -and $p.ok -and @($p.conversations).Count -eq 1 -and $p.conversations[0].state -eq 'new') 'open: a package that "Send" made'
$x = Invoke-SynFileImport $p.id @(Item 1 '' $false)
Check ([bool]$x.ok -and $x.terminalOnly -eq 1 -and (Test-Path -LiteralPath (Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$id2.jsonl"))) 'import: a package that "Send" made, on a computer without Claude Desktop'

Use-Pc 'F'
$hostile = Join-Path $Work 'hostile'
$snapF = Get-Snap
# Opens a bad file. Expects this text key, no change, no temporary file.
function Assert-Refused([string]$path, [string]$key, [string]$what) {
  $r = Open-TestFile $path
  Check ((-not $r.ok) -and $r.message.key -eq $key -and (Get-TmpCount) -eq 0 -and $null -eq $script:SynOpenFile -and (Test-SameSnap $snapF (Get-Snap))) "refused: $what ($($r.message.key) $($r.message.vars.error))"
}
function Set-Manifest($entries, $m) { $entries['manifest.json'] = $utf8.GetBytes((ConvertTo-SynJson $m)) }
# A file with several conversations made by hand: the list of packages (bytes) -> a zip. $change edits the manifest.
function New-Several([string]$path, $packages, [scriptblock]$change) {
  $e = [ordered]@{}
  $list = @()
  $i = 0
  foreach ($b in $packages) {
    $i++
    $en = 'packages/{0:d4}.zip' -f $i
    $e[$en] = [byte[]]$b
    $list += [pscustomobject]@{ entry = $en; size = $b.Length; sha256 = (Get-SynSha256Bytes $b); title = 't'; project = 'p' }
  }
  $m = [pscustomobject]@{ format = 'synedria-transfer'; formatVersion = 2; createdAt = (Get-SynNowIso); source = [pscustomobject]@{ computer = 'X'; user = 'x' }; packages = $list }
  if ($change) { & $change $m $e }
  Set-Manifest $e $m
  New-TestZip $path $e -Store
}
$b1 = [byte[]]$zipM['packages/0001.zip']
$b2 = [byte[]]$zipM['packages/0002.zip']

foreach ($v in 3, 99) {
  New-Several (Join-Path $hostile "newer$v.zip") @(, $b1) { param($m, $e) $m.formatVersion = $v }
  Assert-Refused (Join-Path $hostile "newer$v.zip") 'file.err.newer' "a file of a newer Synedria (version $v)"
}

# ---------- files made to do harm ----------
$text = $utf8.GetBytes('x')
foreach ($n in '../evil.txt', 'packages/../../evil.txt', '/evil.txt', 'C:/evil.txt', '..\evil.txt', 'packages/con.zip', 'packages/a.zip ') {
  $path = Join-Path $hostile 'name.zip'
  $en = [ordered]@{}
  foreach ($k in $zipM.Keys) { $en[$k] = $zipM[$k] }
  $en[$n] = $text
  New-TestZip $path $en -Store
  Assert-Refused $path 'file.err.bad' "the name '$n' in the file"
}
$cases = [ordered]@{
  'no-list'     = { param($m, $e) $m.packages = @() }
  'extra-file'  = { param($m, $e) $e['more.txt'] = $text }
  'other-name'  = { param($m, $e) $m.packages[0].entry = 'manifest.json' }
  'other-size'  = { param($m, $e) $m.packages[0].size = 5 }
  'same-twice'  = { param($m, $e) $m.packages[1].entry = $m.packages[0].entry }
  'no-checksum' = { param($m, $e) $m.packages[0].sha256 = 'abc' }
  'format'      = { param($m, $e) $m.format = 'other' }
}
foreach ($k in $cases.Keys) {
  New-Several (Join-Path $hostile "$k.zip") @($b1, $b2) $cases[$k]
  Assert-Refused (Join-Path $hostile "$k.zip") 'file.err.bad' "manifest: $k"
}
New-Several (Join-Path $hostile 'sha.zip') @(, $b1) { param($m, $e) $m.packages[0].sha256 = '0' * 64 }
Assert-Refused (Join-Path $hostile 'sha.zip') 'file.err.hash' 'a package that does not match its checksum'
New-Several (Join-Path $hostile 'twice.zip') @($b1, $b1) $null
Assert-Refused (Join-Path $hostile 'twice.zip') 'file.err.bad' 'the same conversation twice'
New-Several (Join-Path $hostile 'inside.zip') @(, [byte[]][System.IO.File]::ReadAllBytes($many.path)) $null
Assert-Refused (Join-Path $hostile 'inside.zip') 'file.err.bad' 'a file with several conversations inside another one'
New-Several (Join-Path $hostile 'text.zip') @($b1, $text) $null
Assert-Refused (Join-Path $hostile 'text.zip') 'file.err.bad' 'a package that is not a zip'
$noise = New-Object byte[] 200000
(New-Object System.Random(5)).NextBytes($noise)
[System.IO.File]::WriteAllBytes((Join-Path $hostile 'noise.zip'), $noise)
Assert-Refused (Join-Path $hostile 'noise.zip') 'file.err.bad' 'a file that is not a zip'
$cut = [byte[]][System.IO.File]::ReadAllBytes($many.path)
[System.IO.File]::WriteAllBytes((Join-Path $hostile 'cut.zip'), [byte[]]$cut[0..([int]($cut.Length / 2))])
Assert-Refused (Join-Path $hostile 'cut.zip') 'file.err.bad' 'half of a file'

# A package inside with one bad name.
$en = [ordered]@{}
foreach ($k in $zip1.Keys) { $en[$k] = $zip1[$k] }
$en['projects/../../evil.txt'] = $text
New-TestZip (Join-Path $hostile 'p.zip') $en
New-Several (Join-Path $hostile 'evil-inside.zip') @($b2, [byte[]][System.IO.File]::ReadAllBytes((Join-Path $hostile 'p.zip'))) $null
Assert-Refused (Join-Path $hostile 'evil-inside.zip') 'file.err.bad' 'a bad name in the second package'

# Limits.
$lim = $script:SynLimits
$lim.conversations = 1
Assert-Refused $many.path 'file.err.bad' 'more conversations than the limit'
$lim.conversations = 200
$lim.entries = 3
Assert-Refused $one.path 'file.err.bad' 'more files than the limit'
$lim.entries = 20000
$lim.directoryBytes = 100
Assert-Refused $one.path 'file.err.bad' 'a list of names larger than the limit (before the zip is opened)'
$lim.directoryBytes = 64MB
$lim.manifestBytes = 50
Assert-Refused $one.path 'file.err.bad' 'a manifest larger than the limit'
$lim.manifestBytes = 16MB
$lim.unpackedBytes = 100
Assert-Refused $one.path 'file.err.bad' 'larger than the limit when it is unpacked'
$lim.unpackedBytes = 8GB
$lim.fileBytes = 100
Assert-Refused $one.path 'file.err.tooLarge' 'a file larger than the limit'
$lim.fileBytes = 4GB
$lim.spareBytes = 1PB
Assert-Refused $one.path 'file.err.noSpace' 'a full disk'
$lim.spareBytes = 200MB
$ms = New-Object System.IO.MemoryStream
$r = Receive-SynFile $ms 0
Check ($r.message.key -eq 'file.err.empty') 'refused: an empty file'
$ms = New-Object System.IO.MemoryStream(, $cut)
$r = Receive-SynFile $ms ($cut.Length + 1000)
Check ((-not $r.ok) -and $r.message.key -eq 'file.err.bad' -and (Get-TmpCount) -eq 0) 'refused: the upload stopped in the middle, no temporary file left'
$fs = New-Object System.IO.FileStream($one.path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read)
try { $dirSize = Get-SynZipDirectorySize $fs } finally { $fs.Close() }
Check ($dirSize -gt 200 -and $dirSize -lt 2000) "the size of the list of names is read from the end of the zip ($dirSize)"

# One package by hand: files (name -> bytes) -> bytes of the zip. $say changes what the manifest says.
function New-PackageBytes([string]$mainId, $ids, $files, $say) {
  $e = [ordered]@{}
  $list = @()
  foreach ($k in $files.Keys) {
    $e[$k] = [byte[]]$files[$k]
    $f = [pscustomobject]@{ entry = $k; kind = 'transcript'; size = $files[$k].Length; sha256 = (Get-SynSha256Bytes ([byte[]]$files[$k])); modifiedAt = ''; stamp = '' }
    if ($say) { & $say $f }
    $list += $f
  }
  $m = [pscustomobject]@{ format = 'synedria-transfer'; formatVersion = 1; createdAt = (Get-SynNowIso); source = [pscustomobject]@{ computer = 'X'; user = 'x' }
    session = [pscustomobject]@{ title = 't'; cwd = $cwd1; originCwd = ''; projectName = 'eclipse'; mainCliSessionId = $mainId; cliSessionIds = @($ids); desktopSessionId = ''; accountId = ''; orgId = ''; lastActivityAt = '' }
    totalBytes = 0; files = $list }
  Set-Manifest $e $m
  $path = Join-Path $hostile 'package.zip'
  New-TestZip $path $e
  return , [byte[]][System.IO.File]::ReadAllBytes($path)
}
# Opens a file whose plan looks good, and imports everything in it. Expects a stop with nothing written.
function Assert-ImportStops([string]$path, [int]$n, [string[]]$keys, [string]$what) {
  $r = Open-TestFile $path
  $items = @(1..$n | ForEach-Object { Item $_ '' $false })
  $x = Invoke-SynFileImport ([string]$r.id) $items
  Check ($r.ok -and -not $x.applied -and $keys -contains $x.message.key -and (Get-TmpCount) -eq 0 -and (Test-SameSnap $snapF (Get-Snap))) "import stops before any change: $what ($($r.message.key) $($x.message.key) $($x.message.vars.error))"
}
$good = New-PackageBytes 'dddddddd-0000-4000-8000-0000000000a1' @('dddddddd-0000-4000-8000-0000000000a1') ([ordered]@{ 'projects/dddddddd-0000-4000-8000-0000000000a1.jsonl' = $utf8.GetBytes((Line 'dddddddd-0000-4000-8000-0000000000a1' $cwd1 '2026-12-01T10:00:00.000Z' 'ok')) }) $null
$wrong = New-PackageBytes 'dddddddd-0000-4000-8000-0000000000a2' @('dddddddd-0000-4000-8000-0000000000a2') ([ordered]@{ 'projects/dddddddd-0000-4000-8000-0000000000a2.jsonl' = $text }) { param($f) $f.sha256 = '0' * 64 }
New-Several (Join-Path $hostile 'content.zip') @($good, $wrong) $null
Assert-ImportStops (Join-Path $hostile 'content.zip') 2 @('file.err.hash') 'one damaged conversation stops the good one too'
$s1 = New-PackageBytes 'dddddddd-0000-4000-8000-0000000000a3' @('dddddddd-0000-4000-8000-0000000000a3', 'dddddddd-0000-4000-8000-0000000000a5') ([ordered]@{ 'projects/dddddddd-0000-4000-8000-0000000000a3.jsonl' = $text; 'projects/dddddddd-0000-4000-8000-0000000000a5.jsonl' = $utf8.GetBytes('a') }) $null
$s2 = New-PackageBytes 'dddddddd-0000-4000-8000-0000000000a4' @('dddddddd-0000-4000-8000-0000000000a4', 'dddddddd-0000-4000-8000-0000000000a5') ([ordered]@{ 'projects/dddddddd-0000-4000-8000-0000000000a4.jsonl' = $text; 'projects/dddddddd-0000-4000-8000-0000000000a5.jsonl' = $utf8.GetBytes('b') }) $null
New-Several (Join-Path $hostile 'shared.zip') @($s1, $s2) $null
Assert-ImportStops (Join-Path $hostile 'shared.zip') 2 @('file.err.bad') 'two conversations that write the same file'

# A zip bomb that lies about its size: 3 MB of zeros, the zip and the manifest say 1000 bytes.
$zeros = New-Object byte[] 3000000
$lie = New-PackageBytes 'dddddddd-0000-4000-8000-0000000000a6' @('dddddddd-0000-4000-8000-0000000000a6') ([ordered]@{ 'projects/dddddddd-0000-4000-8000-0000000000a6.jsonl' = $zeros }) { param($f) $f.size = 1000 }
$patched = 0
for ($i = 0; $i -lt $lie.Length - 46; $i++) {
  # The entry in the list of names (PK 1 2): the size when unpacked is at +24.
  if ($lie[$i] -eq 0x50 -and $lie[$i + 1] -eq 0x4b -and $lie[$i + 2] -eq 1 -and $lie[$i + 3] -eq 2 -and [System.BitConverter]::ToUInt32($lie, $i + 24) -eq 3000000) {
    [System.Array]::Copy([System.BitConverter]::GetBytes([uint32]1000), 0, $lie, $i + 24, 4)
    $patched++
  }
}
[System.IO.File]::WriteAllBytes((Join-Path $hostile 'lie.zip'), $lie)
Check ($patched -eq 1) 'the test file lies about its size'
Assert-ImportStops (Join-Path $hostile 'lie.zip') 1 @('file.err.hash', 'file.err.bad') 'a zip that unpacks to more than it says'
$bomb = New-PackageBytes 'dddddddd-0000-4000-8000-0000000000a7' @('dddddddd-0000-4000-8000-0000000000a7') ([ordered]@{ 'projects/dddddddd-0000-4000-8000-0000000000a7.jsonl' = $zeros }) $null
[System.IO.File]::WriteAllBytes((Join-Path $hostile 'bomb.zip'), $bomb)
$lim.ratioFrom = 1MB
Assert-Refused (Join-Path $hostile 'bomb.zip') 'file.err.bad' 'a zip bomb (compression over the limit)'
$lim.ratioFrom = 1GB
Check (@(Tree $Work | Where-Object { (Split-Path -Leaf $_) -eq 'evil.txt' }).Count -eq 0) 'no file escaped'

# ---------- what the transcript says about permissions ----------
function New-TalkBytes([string]$u, [string]$more) {
  return , (New-PackageBytes $u @($u) ([ordered]@{ "projects/$u.jsonl" = $utf8.GetBytes((Line $u $cwd1 '2026-12-01T10:00:00.000Z' 'ok') + $more + "`n") }) $null)
}
# The words start 10 characters before the end of the first block (1048576 characters).
$fill = 'y' * (1048576 - 10 - 8 - (Line ('e' * 36) $cwd1 '2026-12-01T10:00:00.000Z' 'ok').Length)
$talks = @(
  @('no such line', '{"type":"permission-mode","permissionMode":"acceptEdits"}', $false, $false),
  @('bypassPermissions', '{"type":"permission-mode","permissionMode":"bypassPermissions"}', $true, $false),
  @('dontAsk, with spaces', '{"permissionMode" : "dontAsk"}', $true, $false),
  @('across two blocks', ('{"x":"' + $fill + '","permissionMode":"bypassPermissions"}'), $true, $false),
  @('hidden with an escape', '{"permissionMode":"\u0062ypassPermissions"}', $true, $false),
  @('only text that talks about it', '{"text":"\"permissionMode\":\"bypassPermissions\" and C:\\u0041"}', $false, $false),
  @('a worktree', '{"type":"worktree-state","worktreeSession":{}}', $false, $true)
)
$packs = @()
for ($i = 0; $i -lt $talks.Count; $i++) { $packs += , (New-TalkBytes ('eeeeeeee-0000-4000-8000-00000000000' + $i) $talks[$i][1]) }
New-Several (Join-Path $hostile 'talks.zip') $packs $null
$p = Open-TestFile (Join-Path $hostile 'talks.zip')
for ($i = 0; $i -lt $talks.Count; $i++) {
  $c = $p.conversations[$i]
  Check ($c.state -eq 'new' -and [bool]$c.bypass -eq $talks[$i][2] -and [bool]$c.worktreeState -eq $talks[$i][3]) "plan, permissions in the transcript: $($talks[$i][0]) (bypass=$($c.bypass) worktree=$($c.worktreeState))"
}
Close-SynFile

# ---------- a path that is too long for Windows PowerShell ----------
$u = 'eeeeeeee-0000-4000-8000-0000000000aa'
$long = "projects/$u/" + ('d' * 120) + '/' + ('f' * 120) + '.txt'
$lp = New-PackageBytes $u @($u) ([ordered]@{ "projects/$u.jsonl" = $text; $long = $text }) { param($f) if ($f.entry -eq $long) { $f.kind = 'sidecar' } }
[System.IO.File]::WriteAllBytes((Join-Path $hostile 'long.zip'), $lp)
$p = Open-TestFile (Join-Path $hostile 'long.zip')
Check ($p.ok -and $p.conversations[0].state -eq 'blocked' -and $p.conversations[0].message.key -eq 'transfer.err.longPath') "a path over 259 characters: its own text ($($p.conversations[0].message.key))"
Close-SynFile
# A path of 250 characters is written, replaced and undone: no step needs a longer one.
$sideDir = Join-Path $env:SYNEDRIA_PROJECTS_ROOT "$folder1\$u"
$leafLen = 250 - $sideDir.Length - 1
$longName = "projects/$u/" + ('g' * $leafLen)
$longFile = Join-Path $sideDir ('g' * $leafLen)
foreach ($round in 'x', 'xy') {
  $lp = New-PackageBytes $u @($u) ([ordered]@{ "projects/$u.jsonl" = $text; $longName = $utf8.GetBytes($round) }) { param($f) if ($f.entry -eq $longName) { $f.kind = 'sidecar' } }
  [System.IO.File]::WriteAllBytes((Join-Path $hostile 'long.zip'), $lp)
  $p = Open-TestFile (Join-Path $hostile 'long.zip')
  $x = Invoke-SynFileImport ([string]$p.id) @(Item 1 '' $false)
  Check ([bool]$x.ok -and [System.IO.File]::ReadAllText($longFile) -eq $round) "a path of $($longFile.Length) characters: written ($round) ($($x.message.key) $(@($x.errors) -join '; '))"
  if ($round -eq 'x') { $firstLong = $x.manifest }
}
$u1 = Undo-SynTransferImport $x.manifest
Check ([bool]$u1.ok -and [System.IO.File]::ReadAllText($longFile) -eq 'x') "a path of $($longFile.Length) characters: the Undo brings the first file back ($(@($u1.errors) -join '; '))"
$u1 = Undo-SynTransferImport $firstLong
Check ([bool]$u1.ok -and (Test-SameSnap $snapF (Get-Snap))) 'and the first Undo takes it away'
Check (-not (Test-SynSafeEntry 'projects/a/~syn.tmp') -and (Test-SynSafeEntry 'projects/a/syn.tmp')) 'the name of the helper file is not allowed in a package'
Check ((Get-SynFileMessage @{ key = 'transfer.err.hash' }).key -eq 'file.err.hash' -and (Get-SynFileMessage @{ key = 'transfer.err.badPackage'; vars = @{ error = 'e' } }).vars.error -eq 'e' -and $null -eq (Get-SynFileMessage $null)) 'the texts of the file card do not speak about a cloud drive'

# ---------- the end record of a zip ----------
function Get-DirSize([byte[]]$b) { $z = New-Object System.IO.MemoryStream(, $b); return (Get-SynZipDirectorySize $z) }
$endAt = $good.Length - 22
Check ((Get-DirSize $good) -gt 0) 'end record: a normal zip'
foreach ($at in 8, 10, 12, 16) {
  $z1 = [byte[]]$good.Clone()
  $z1[$endAt + $at] = 255; $z1[$endAt + $at + 1] = 255
  if ($at -ge 12) { $z1[$endAt + $at + 2] = 255; $z1[$endAt + $at + 3] = 255 }
  Check ((Get-DirSize $z1) -eq -1) "end record: a full field at +$at and no locator before it, refused"
}
# A locator that is right, but not directly before the end record.
$ms = New-Object System.IO.MemoryStream
$ms.Write($good, 0, $endAt)
$loc = [byte[]](0x50, 0x4b, 6, 7) + (New-Object byte[] 16)
$ms.Write([byte[]]$loc, 0, 20)
$ms.Write($noise, 0, 8)
$tail22 = [byte[]]$good[$endAt..($good.Length - 1)]
foreach ($o in 16..19) { $tail22[$o] = 255 }
$ms.Write($tail22, 0, 22)
Check ((Get-DirSize $ms.ToArray()) -eq -1) 'end record: a locator that is somewhere else, refused'

# ---------- the records together ----------
$lim.recordsBytes = 100
Assert-Refused $many.path 'file.err.bad' 'the Claude Desktop records are together larger than the limit'
$lim.recordsBytes = 200MB

# ---------- temporary files that were left behind ----------
$tmp = Join-Path $env:SYNEDRIA_HOME 'tmp'
$ours = @(('upload-' + ('a' * 32)), ('save-' + ('b' * 32)), 'import-20261223-101010-123')
foreach ($d in $ours + @('something-else', 'upload-x')) { New-File (Join-Path $tmp "$d\f.zip") 'x' }
New-File (Join-Path $tmp 'synedria-a-b-c.zip.tmp') 'x'
New-File (Join-Path $tmp 'keep.txt') 'x'
Clear-SynTempFiles
Check (@($ours | Where-Object { Test-Path -LiteralPath (Join-Path $tmp $_) }).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $tmp 'synedria-a-b-c.zip.tmp'))) 'start: files that a stopped Synedria left behind are removed'
Check ((Test-Path -LiteralPath (Join-Path $tmp 'something-else\f.zip')) -and (Test-Path -LiteralPath (Join-Path $tmp 'upload-x\f.zip')) -and (Test-Path -LiteralPath (Join-Path $tmp 'keep.txt'))) 'start: everything else in the folder stays'
Remove-SynStaging $Work
Remove-SynStaging (Join-Path $Work 'A')
Check (Test-Path -LiteralPath (Join-Path $Work 'A\projects')) 'the clean-up works only inside our own tmp folder'

$env:SYNEDRIA_SKIP_RUNNING_CHECK = ''
$env:SYNEDRIA_DOWNLOADS_DIR = ''
$env:COMPUTERNAME = $realName
Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
