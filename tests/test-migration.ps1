# test-migration.ps1 - tests of "Export Windows -> Import Mac" on a FAKE tree.
# It builds a fake source root (4 projects, one empty folder, one project whose folder is gone),
# a fake Claude Code history folder, a fake Claude Desktop data folder and fake .env files
# (with obviously fake values) under %TEMP%\synedria-test-migration, runs
# scripts\windows\export-for-mac.ps1 on them and checks the result. The last section (END TO END)
# gives the staging folder to scripts\mac\import-from-windows.py and checks a fake home.
# Sections 6a-6d use a second fake tree (git origin with a fake token, work on other branches, a
# repository that git refuses), fake TEMP folders, and one run in a hidden console that gets Ctrl+C.
# It never touches your real ~/.claude, your real Claude Desktop data, drive P: or a real .env:
# every run passes the override parameters. It makes no archive and uses no network.
# ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-migration.ps1
#   ... -Keep   leaves the fake tree in place for a look

param(
  [string]$Work = (Join-Path $env:TEMP 'synedria-test-migration'),
  [switch]$Keep
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$exporter = Join-Path $repo 'scripts\windows\export-for-mac.ps1'
$launcher = Join-Path $repo 'scripts\windows\Export-for-Mac.cmd'
$importer = Join-Path $repo 'scripts\mac\import-from-windows.py'
$script:fail = 0
$script:pass = 0
$script:skip = 0
function Check([bool]$cond, [string]$what) {
  if ($cond) { $script:pass++; Write-Host "  PASS  $what" -ForegroundColor Green }
  else { $script:fail++; Write-Host "  FAIL  $what" -ForegroundColor Red }
}
function Skip([string]$what) { $script:skip++; Write-Host "  SKIP  $what" -ForegroundColor Yellow }

# The fake tree lives under the system temp folder and nowhere else.
$Work = [System.IO.Path]::GetFullPath($Work)
$tempFull = [System.IO.Path]::GetFullPath($env:TEMP).TrimEnd('\')
if ((Split-Path -Leaf $Work) -notmatch 'synedria-test') { throw "Refusing to use $Work (the folder name must hold 'synedria-test')" }
if (-not $Work.StartsWith($tempFull + '\', [System.StringComparison]::OrdinalIgnoreCase)) { throw "Refusing to use $Work (it must be under $tempFull)" }
function Remove-Tree([string]$dir) {
  if (-not (Test-Path -LiteralPath $dir)) { return }
  if (-not $dir.StartsWith($Work, [System.StringComparison]::OrdinalIgnoreCase)) { throw "Refusing to remove $dir" }
  Remove-Item -LiteralPath ('\\?\' + $dir) -Recurse -Force
}
Remove-Tree $Work
New-Item -ItemType Directory -Force -Path $Work | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)

# ---------- helpers ----------
function New-File([string]$p, [string]$text) {
  [void][System.IO.Directory]::CreateDirectory('\\?\' + (Split-Path -Parent $p))
  [System.IO.File]::WriteAllText('\\?\' + $p, $text, $utf8)
}
function New-Bytes([string]$p, [byte[]]$bytes) {
  [void][System.IO.Directory]::CreateDirectory('\\?\' + (Split-Path -Parent $p))
  [System.IO.File]::WriteAllBytes('\\?\' + $p, $bytes)
}
function Read-Utf8([string]$p) { return [System.IO.File]::ReadAllText('\\?\' + $p, [System.Text.Encoding]::UTF8) }
function Sha([string]$p) { return (Get-FileHash -LiteralPath ('\\?\' + $p) -Algorithm SHA256).Hash.ToLower() }
function Esc([string]$s) { return $s.Replace('\', '\\') }
function Enc([string]$s) { return [regex]::Replace($s, '[^A-Za-z0-9]', '-') }
function GitBash([string]$p) { return '/' + $p.Substring(0, 1).ToLower() + '/' + $p.Substring(3).Replace('\', '/') }
# Sorted copy, byte order of the characters (the same order on every computer and language).
function Sort-Ordinal($items) {
  $l = New-Object System.Collections.Generic.List[string]
  foreach ($x in @($items)) { $l.Add([string]$x) }
  $l.Sort([System.StringComparer]::Ordinal)
  return , $l.ToArray()
}
# Names, sizes and times of everything under a folder, as one text.
function Get-Listing([string]$dir) {
  if (-not (Test-Path -LiteralPath $dir)) { return '' }
  $pre = '\\?\' + $dir
  $lines = New-Object System.Collections.Generic.List[string]
  foreach ($i in @(Get-ChildItem -LiteralPath $pre -Recurse -Force)) {
    $rel = $i.FullName.Substring($pre.Length)
    if ($i.PSIsContainer) { $lines.Add('D ' + $rel) } else { $lines.Add('F ' + $rel + ' ' + $i.Length + ' ' + $i.LastWriteTimeUtc.Ticks) }
  }
  $a = $lines.ToArray()
  $a = Sort-Ordinal $a
  return ($a -join "`n")
}
# Names and SHA-256 of every file under a folder, as one text.
function Get-HashListing([string]$dir) {
  if (-not (Test-Path -LiteralPath $dir)) { return '' }
  $pre = '\\?\' + $dir
  $lines = New-Object System.Collections.Generic.List[string]
  foreach ($i in @(Get-ChildItem -LiteralPath $pre -Recurse -Force)) {
    $rel = $i.FullName.Substring($pre.Length)
    if ($i.PSIsContainer) { $lines.Add('D ' + $rel) } else { $lines.Add('F ' + $rel + ' ' + (Get-FileHash -LiteralPath $i.FullName -Algorithm SHA256).Hash) }
  }
  $a = $lines.ToArray()
  $a = Sort-Ordinal $a
  return ($a -join "`n")
}
function Get-FileNames([string]$dir) {
  if (-not (Test-Path -LiteralPath $dir)) { return @() }
  $pre = '\\?\' + $dir
  return @(Get-ChildItem -LiteralPath $pre -Recurse -Force | Where-Object { -not $_.PSIsContainer } | ForEach-Object { $_.FullName.Substring($pre.Length + 1) })
}
# Runs a program and returns its exit code and its output as text. (In Windows PowerShell 5.1
# "exe 2>&1" throws when the preference is Stop, so it is lowered for the call.)
function Invoke-Tool([string]$exe, [string[]]$argList) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $out = @()
  $code = -1
  try {
    $out = @(& $exe @argList 2>&1 | ForEach-Object { [string]$_ })
    $code = $LASTEXITCODE
  } catch { $out = @([string]$_); $code = -1 }
  finally { $ErrorActionPreference = $old }
  return [pscustomobject]@{ code = $code; text = ($out -join "`n") }
}
function Invoke-Exporter([string[]]$argList) {
  return (Invoke-Tool 'powershell.exe' (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $exporter) + $argList))
}
function Copy-Tree([string]$from, [string]$to) {
  foreach ($rel in (Get-FileNames $from)) {
    $d = $to + '\' + $rel
    [void][System.IO.Directory]::CreateDirectory('\\?\' + $d.Substring(0, $d.LastIndexOf('\')))
    [System.IO.File]::Copy('\\?\' + $from + '\' + $rel, '\\?\' + $d)
  }
}
function Read-Jsonl([string]$p) {
  $list = New-Object System.Collections.Generic.List[object]
  foreach ($line in ((Read-Utf8 $p) -split "`n")) { if ($line.Trim()) { $list.Add(($line | ConvertFrom-Json)) } }
  return , $list
}

# ---------- 0. the files themselves ----------
Write-Host 'The files:'
Check ($PSVersionTable.PSVersion.Major -eq 5) "this test runs in Windows PowerShell 5.1 (found $($PSVersionTable.PSVersion))"
Check (Test-Path -LiteralPath $exporter) 'scripts\windows\export-for-mac.ps1 exists'
Check (Test-Path -LiteralPath $launcher) 'scripts\windows\Export-for-Mac.cmd exists'
foreach ($f in @($exporter, $launcher, $PSCommandPath)) {
  $bad = 0
  if (Test-Path -LiteralPath $f) { foreach ($b in [System.IO.File]::ReadAllBytes($f)) { if ($b -gt 127) { $bad++ } } } else { $bad = -1 }
  Check ($bad -eq 0) ("ASCII only: " + (Split-Path -Leaf $f))
}
$tokens = $null
$parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($exporter, [ref]$tokens, [ref]$parseErrors)
Check (@($parseErrors).Count -eq 0) 'the exporter has no syntax error in Windows PowerShell 5.1'
$paramNames = @((Get-Command $exporter).Parameters.Keys)
Check (@($paramNames | Where-Object { $_ -match '(?i)pass|pwd|secret|key' }).Count -eq 0) 'the exporter has no password parameter'
$wantParams = @('SourceRoot', 'ProjectsRoot', 'DesktopDir', 'TargetUser', 'TargetHome', 'TargetRoot', 'OutDir', 'NameMap', 'MapFile', 'Only', 'Execute', 'StagingOnly', 'StagingDir', 'ReportPath')
Check (@($wantParams | Where-Object { $paramNames -notcontains $_ }).Count -eq 0) 'the exporter has every parameter of the contract'
$cmdLines = @(Get-Content -LiteralPath $launcher)
$psLine = @($cmdLines | Where-Object { $_ -match '^\s*powershell' })
Check ($psLine.Count -eq 1 -and $psLine[0] -match 'export-for-mac\.ps1' -and $psLine[0] -notmatch '(?i)-Execute\b' -and $psLine[0] -notmatch '%\*') 'the launcher starts the exporter in dry run (no -Execute, no arguments passed on)'
Check (@($cmdLines | Where-Object { $_ -match '^\s*pause\s*$' }).Count -eq 1) 'the launcher ends with pause'

$git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
Check ([bool]$git) 'git is on PATH (the fake projects are made with "git init", no network)'
if (-not $git) {
  Write-Host ''
  Write-Host ("Passed: {0}  Failed: {1}  Skipped: {2}" -f $script:pass, $script:fail, $script:skip) -ForegroundColor Red
  exit 1
}

# ---------- 1. the fake computer ----------
$src = Join-Path $Work 'src'                                  # like C:\_works
$winHome = Join-Path $Work 'winhome'                          # like C:\Users\<user>
$projRoot = Join-Path $winHome '.claude\projects'
$deskData = Join-Path $Work 'desktop-data'                    # like %LOCALAPPDATA%\Claude-Data\claude_x
$deskSessions = Join-Path $deskData 'claude-code-sessions'
$outDir = Join-Path $Work 'out'                               # where an archive would go; no real archive is made
$tools = Join-Path $Work 'tools'
$acc = '11111111-aaaa-4aaa-8aaa-111111111111'
$org = '22222222-bbbb-4bbb-8bbb-222222222222'
$greek = -join [char[]](0x0394, 0x03bf, 0x03ba, 0x03b9, 0x03bc, 0x03ae)   # a Greek word, to test UTF-8
$secret = 'FAKEVALUE-DO-NOT-USE'                               # every fake .env holds this word; it must never be printed
function Sid([int]$n) { return ('aaaaaaaa-0000-4000-8000-{0:d12}' -f $n) }
function Did([int]$n) { return ('local_bbbbbbbb-0000-4000-8000-{0:d12}' -f $n) }

$pRook = Join-Path $src 'Rook'             # folder "Rook", repository "rook": the name differs in case
$pMkt = Join-Path $src 'magazines'         # origin has another name: pathfinders
$pNotes = Join-Path $src 'notes-app'       # not a git folder
$pWool = Join-Path $src 'wool'             # has a worktree under .claude\worktrees
$pEmpty = Join-Path $src 'empty-one'       # nothing to move
$pGone = Join-Path $src 'gone-proj'        # the folder does not exist; only its history folder does
$wtWool = Join-Path $pWool '.claude\worktrees\fix-1'
$rookDocs = Join-Path $pRook 'docs'

# project files
New-File (Join-Path $pRook 'README.md') "# Rook (fake)`n"
New-File (Join-Path $pRook '.env') "API_KEY=$secret-0001`n"
New-File (Join-Path $pRook '.env.example') "API_KEY=put-your-key-here`n"
New-File (Join-Path $rookDocs 'notes.txt') "notes`n"
New-File (Join-Path $rookDocs '.env.local') "LOCAL_TOKEN=$secret-0002`n"
New-File (Join-Path $pRook 'node_modules\pkg\.env') "X=$secret-in-node-modules`n"
New-File (Join-Path $pRook 'build\.env.production') "X=$secret-in-build`n"
New-File (Join-Path $pMkt 'README.md') "# magazines (fake)`n"
New-File (Join-Path $pMkt '.env.example') "MAIL_PASSWORD=change-me`n"
New-File (Join-Path $pNotes 'readme.txt') "not a git folder`n"
New-File (Join-Path $pNotes 'sub dir\.env.staging') "DB_URL=$secret-0003`n"
New-File (Join-Path $pWool '.gitignore') ".claude/`n.env*`n"
New-File (Join-Path $pWool 'main.py') "print('wool')`n"
New-File (Join-Path $pWool '.claude\.env.test') "T=$secret-0004`n"
New-File (Join-Path $wtWool '.env') "X=$secret-in-worktree`n"
New-File (Join-Path $wtWool 'main.py') "print('wool fix-1')`n"
New-File (Join-Path $pEmpty 'readme.txt') "nothing here`n"

# git: no network, fake addresses on example.com
function Invoke-Git([string]$path, [string[]]$argList) {
  $r = Invoke-Tool $git.Source (@('-C', $path) + $argList)
  if ($r.code -ne 0) { throw ("git failed in the fake tree: " + ($argList -join ' ') + " -> " + $r.text) }
}
$idArgs = @('-c', 'user.name=Synedria Test', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false')
# Rook: no commit yet, files not committed
Invoke-Git $pRook @('init', '-q')
Invoke-Git $pRook @('remote', 'add', 'origin', 'https://github.com/example/rook.git')
# magazines: one commit that is not pushed, then one changed file
Invoke-Git $pMkt @('init', '-q')
Invoke-Git $pMkt @('remote', 'add', 'origin', 'https://github.com/example/pathfinders.git')
Invoke-Git $pMkt @('add', '-A')
Invoke-Git $pMkt ($idArgs + @('commit', '-q', '-m', 'first'))
New-File (Join-Path $pMkt 'draft.txt') "not committed`n"
# wool: one commit, and a remote ref that says it is pushed (made by hand, no network)
Invoke-Git $pWool @('init', '-q')
Invoke-Git $pWool @('remote', 'add', 'origin', 'git@github.com:example/wool.git')
Invoke-Git $pWool @('add', '-A')
Invoke-Git $pWool ($idArgs + @('commit', '-q', '-m', 'first'))
Invoke-Git $pWool @('update-ref', 'refs/remotes/origin/main', 'HEAD')

# transcripts: one compact JSON object per line, LF, Greek text as raw UTF-8
function TitleLine([string]$sid) { return '{"type":"custom-title","customTitle":"' + $greek + ' 1","sessionId":"' + $sid + '"}' }
function UserLine([string]$sid, [string]$cwd, [string]$text) {
  return '{"type":"user","sessionId":"' + $sid + '","cwd":"' + (Esc $cwd) + '","timestamp":"2026-11-01T10:00:00.000Z","message":{"role":"user","content":"' + $text + '"}}'
}
function AsstLine([string]$sid, [string]$cwd, [string]$text) {
  $gb = GitBash $cwd
  return '{"type":"assistant","sessionId":"' + $sid + '","cwd":"' + (Esc $cwd) + '","serverClassifierContext":{"context":{"live_cwd":"' + $gb + '","git_state":{"cwd":"' + $gb + '","root":"' + $gb + '"}}},"wireIngestContext":{"toolu_01":{"cwd":"' + $gb + '"}},"message":{"role":"assistant","content":[{"type":"text","text":"' + $text + '"}]}}'
}
function Transcript([string]$sid, [string]$cwd, [string]$extra) {
  $t = (TitleLine $sid) + "`n" + (UserLine $sid $cwd ("first $greek")) + "`n" + (AsstLine $sid $cwd ('open ' + (Esc (Esc $cwd)) + '\\\\file.txt now')) + "`n"
  if ($extra) { $t += $extra + "`n" }
  return $t
}

$h1 = Enc $pRook                                   # exact
$h2 = Enc $rookDocs                                # a sub folder of the project
$woolLower = $pWool.Substring(0, 1).ToLower() + $pWool.Substring(1)
$h3 = Enc $woolLower                               # exact, but the drive letter is lower case
$h4 = Enc $wtWool                                  # a worktree
$h5 = Enc $pMkt
$h6 = Enc $pNotes
$h7 = (Enc $pWool) + '-mystery-sub'                # the transcripts do not say where it worked
$h8 = 'Q--elsewhere-proj'                          # outside the source root
$h9 = Enc $src                                     # the source root itself
$h10 = Enc $pGone                                  # project folder is gone
$h1Dir = Join-Path $projRoot $h1

$extra1 = '{"type":"relocated","relocatedCwd":"' + (Esc $pRook) + '"}' + "`n" +
  '{"type":"file-history-snapshot","snapshot":{"trackedFileBackups":{"a.txt":{"realParentDir":"' + (Esc $h1Dir) + '"}}}}' + "`n" +
  (UserLine (Sid 1) 'Q:\outside\place' 'from another place')
New-File (Join-Path $h1Dir ((Sid 1) + '.jsonl')) (Transcript (Sid 1) $pRook $extra1)
New-File (Join-Path $h1Dir ((Sid 2) + '.jsonl')) (Transcript (Sid 2) $pRook '')
New-File (Join-Path $h1Dir ((Sid 1) + '\subagents\agent-a1.jsonl')) ((UserLine 'agent-a1' $pRook 'sub agent') + "`n")
New-File (Join-Path $h1Dir ((Sid 1) + '\subagents\agent-a1.meta.json')) '{"agentType":"general-purpose"}'
$greekFile = $greek + '.txt'
$oddFile = 'out [1] copy.png'
New-File (Join-Path $h1Dir ((Sid 1) + '\tool-results\' + $greekFile)) ("tool output " + $greek)
$rnd = New-Object byte[] 70000
(New-Object System.Random(7)).NextBytes($rnd)
New-Bytes (Join-Path $h1Dir ((Sid 1) + '\tool-results\' + $oddFile)) $rnd
New-File (Join-Path $h1Dir ((Sid 1) + '\note.json')) '{"k":1}'
# next to the conversations, but not one: the check on the server must not ask for it
New-File (Join-Path $h1Dir ((Sid 1) + '.orphaned-1793527200.jsonl')) ((UserLine (Sid 1) $pRook 'left over') + "`n")
New-File (Join-Path $h1Dir 'memory\MEMORY.md') "- memory index`n"
New-File (Join-Path $h1Dir ('memory\' + $greek + ' note.md')) ("note " + $greek + "`n")
New-File (Join-Path $projRoot ($h2 + '\' + (Sid 3) + '.jsonl')) (Transcript (Sid 3) $rookDocs '')
New-File (Join-Path $projRoot ($h3 + '\' + (Sid 4) + '.jsonl')) (Transcript (Sid 4) $woolLower '')
New-File (Join-Path $projRoot ($h4 + '\' + (Sid 5) + '.jsonl')) (Transcript (Sid 5) $wtWool '')
New-File (Join-Path $projRoot ($h4 + '\' + (Sid 6) + '.jsonl')) (Transcript (Sid 6) $wtWool '')
New-File (Join-Path $projRoot ($h4 + '\' + (Sid 5) + '\tool-results\r.txt')) 'result'
New-File (Join-Path $projRoot ($h5 + '\' + (Sid 7) + '.jsonl')) (Transcript (Sid 7) $pMkt '')
New-File (Join-Path $projRoot ($h6 + '\' + (Sid 8) + '.jsonl')) (Transcript (Sid 8) $pNotes '')
New-File (Join-Path $projRoot ($h7 + '\' + (Sid 9) + '.jsonl')) (Transcript (Sid 9) $pWool '')
New-File (Join-Path $projRoot ($h8 + '\' + (Sid 10) + '.jsonl')) (Transcript (Sid 10) 'Q:\elsewhere\proj' '')
New-File (Join-Path $projRoot ($h9 + '\' + (Sid 11) + '.jsonl')) (Transcript (Sid 11) $src '')
New-File (Join-Path $projRoot ($h10 + '\' + (Sid 12) + '.jsonl')) (Transcript (Sid 12) $pGone '')

# Desktop records: one compact line. A nested "cwd" comes BEFORE the top-level one on purpose.
function Record([string]$did, [string]$cwd, [string]$originCwd, [string]$sid) {
  return '{"sessionId":"' + $did + '","folderPlace":{"cwd":"Q:\\wrong\\nested","realPath":"Q:\\wrong\\nested"},"title":"' + $greek + '","cliSessionId":"' + $sid + '","cwd":"' + (Esc $cwd) + '","originCwd":"' + (Esc $originCwd) + '","bridgeSessionIds":["bridge-1"],"shellFolders":["' + (Esc $cwd) + '"],"isArchived":false}'
}
$orgDir = Join-Path $deskSessions ($acc + '\' + $org)
New-File (Join-Path $orgDir ((Did 1) + '.json')) (Record (Did 1) $pRook $pRook (Sid 1))                 # Rook
New-File (Join-Path $orgDir ((Did 2) + '.json')) (Record (Did 2) $wtWool '' (Sid 5))                    # wool: originCwd empty, cwd is used
New-File (Join-Path $orgDir ((Did 3) + '.json')) (Record (Did 3) 'Q:\elsewhere\proj' 'Q:\elsewhere\proj' (Sid 10))   # outside
New-File (Join-Path $orgDir ((Did 4) + '.json')) (Record (Did 4) 'Q:\elsewhere\proj' $pMkt (Sid 7))     # magazines: originCwd wins over cwd
New-File (Join-Path $orgDir ((Did 5) + '.json')) (Record (Did 5) $src $src (Sid 11))                    # the root itself: no project
New-File (Join-Path $orgDir 'archived-sessions.idx') 'not a record'
New-File (Join-Path $orgDir 'scheduled-tasks.json') '[]'

# Arguments of EVERY run: the exporter sees only the fake tree.
$base = @('-SourceRoot', $src, '-ProjectsRoot', $projRoot, '-DesktopDir', $deskSessions, '-SourceHome', $winHome, '-SourceUser', 'tester', '-SourceComputer', 'FAKE-PC',
  '-TargetUser', 'macuser', '-TargetHome', '/Users/macuser', '-TargetRoot', '/Users/macuser/dev', '-OutDir', $outDir)
$sourceBefore = (Get-HashListing $src) + "`n---`n" + (Get-HashListing $winHome) + "`n---`n" + (Get-HashListing $deskData)
$allOutput = New-Object System.Collections.Generic.List[string]

# ---------- 2. dry run ----------
Write-Host ''
Write-Host 'Dry run:'
$env:SYNEDRIA_7Z_PATH = Join-Path $tools 'no-such-7z.exe'      # the search for 7-Zip never leaves the fake tree
$before = Get-Listing $Work
$r = Invoke-Exporter $base
$allOutput.Add($r.text)
$after = Get-Listing $Work
Check ($r.code -eq 0) "dry run: exit code 0 (got $($r.code))"
Check ($before -eq $after) 'dry run: nothing was written (listing of the whole fake tree is the same before and after)'
Check ($r.text -match 'DRY RUN') 'dry run: the report says DRY RUN'
Check ($r.text -match '(?m)^\| Rook \| 3 \| 0 \|.*\| 1 \| https://github\.com/example/rook\.git \| 0 \| \d+ \| 2 \| `/Users/macuser/dev/rook` \|\s*$') 'report: row of Rook (3 conversations, 1 Desktop record, origin, 2 .env, target path with the repository name)'
Check ($r.text -match '(?m)^\| magazines \| 1 \| 0 \|.*\| 1 \| https://github\.com/example/pathfinders\.git \| 1 \| 1 \| 0 \| `/Users/macuser/dev/pathfinders` \|\s*$') 'report: row of magazines (1 commit not pushed, 1 changed file, target name from the origin)'
Check ($r.text -match '(?m)^\| wool \| 4 \| 2 \|.*\| 1 \| git@github\.com:example/wool\.git \| 0 \| 0 \| 1 \| `/Users/macuser/dev/wool` \|\s*$') 'report: row of wool (4 conversations, 2 of them in a worktree, clean)'
Check ($r.text -match '(?m)^\| notes-app \| 1 \| 0 \|.*not on GitHub.*\| 1 \| `/Users/macuser/dev/notes-app` \|\s*$') 'report: row of notes-app says "not on GitHub"'
Check ($r.text -match '(?m)^\| \*\*Total\*\* \| \*\*10\*\* \| \*\*2\*\* \|.*\| \*\*3\*\* \|.*\| \*\*4\*\* \|') 'report: totals (10 conversations, 2 in worktrees, 3 Desktop records, 4 .env)'
Check ($r.text -match '(?s)## Projects with no git origin.*- notes-app: not a git folder.*## Projects with work') 'report: list of projects with no git origin'
Check ($r.text -match '(?s)work that is only on this computer.*- magazines: 1 commits not pushed, 1 changed files') 'report: list of work that is only on this computer'
Check ($r.text -match '(?m)^- 1 folders, 1 conversations, ') 'report: history folders outside the source root (count and size only)'
Check ($r.text -notmatch 'Q--elsewhere-proj') 'report: the name of the outside folder is not shown'
Check ($r.text -match [regex]::Escape('`Q:\outside\place`')) 'report: cwd value with no row in the path map is listed'
Check ($r.text -match '(?s)## 7-Zip.*NOT found.*winget install --id 7zip\.7zip -e') 'report: says that 7-Zip was not found and how to install it'
Check ($r.text -match 'empty-one') 'report: folder with nothing to move is named'
Check (-not (Test-Path -LiteralPath $outDir)) 'dry run: the output folder was not created'

$reportFile = Join-Path $Work 'report.md'
$before = Get-Listing $Work
$r = Invoke-Exporter (@('-SourceRoot', $src, '-ProjectsRoot', $projRoot, '-DesktopDir', $deskData, '-SourceHome', $winHome, '-SourceUser', 'tester', '-SourceComputer', 'FAKE-PC',
    '-TargetUser', 'macuser', '-OutDir', $outDir, '-ReportPath', $reportFile))
$allOutput.Add($r.text)
Check ($r.code -eq 0 -and (Test-Path -LiteralPath $reportFile)) 'dry run with -ReportPath: the report file is written'
$rep = ''
if (Test-Path -LiteralPath $reportFile) { $rep = Read-Utf8 $reportFile; Remove-Item -LiteralPath $reportFile -Force }
Check ($before -eq (Get-Listing $Work)) 'dry run with -ReportPath: the report file is the only thing that was written'
Check ($rep -match '(?m)^\| Rook \| 3 \|' -and $rep -notmatch "`r") 'report file: Markdown table, LF line ends'
Check ($rep -match '\*\*3\*\* \|' -and $rep -match '`/Users/macuser/dev/rook`') 'report file: -DesktopDir may be the data folder itself (same 3 records); TargetHome and TargetRoot follow -TargetUser'

# -NameMap is a hashtable, so this run is in-process (the script still sees only the fake tree).
$p = @{ SourceRoot = $src; ProjectsRoot = $projRoot; DesktopDir = $deskSessions; SourceHome = $winHome; OutDir = $outDir; TargetUser = 'macuser'; NameMap = @{ magazines = 'promo' } }
$before = Get-Listing $Work
$txt = (@(& $exporter @p *>&1 | ForEach-Object { [string]$_ }) -join "`n")
$allOutput.Add($txt)
Check ($LASTEXITCODE -eq 0 -and $txt -match '`/Users/macuser/dev/promo`' -and $txt -notmatch 'dev/pathfinders') '-NameMap gives the target name of a project'
Check ($before -eq (Get-Listing $Work)) '-NameMap dry run: nothing was written'

# ---------- 3. staging folder ----------
Write-Host ''
Write-Host 'Staging (-Execute -StagingOnly):'
$stage1 = Join-Path $Work 'stage1'
$r = Invoke-Exporter ($base + @('-Execute', '-StagingOnly', '-StagingDir', $stage1))
$allOutput.Add($r.text)
Check ($r.code -eq 0) "staging: exit code 0 (got $($r.code))"
$manFile = Join-Path $stage1 'manifest.json'
Check (Test-Path -LiteralPath $manFile) 'staging: manifest.json exists'
Check (-not (Test-Path -LiteralPath $outDir)) 'staging only: no archive, the output folder was not created'
$m = $null
$manText = ''
try {
  $manBytes = [System.IO.File]::ReadAllBytes($manFile)
  $manText = [System.Text.Encoding]::UTF8.GetString($manBytes)
  Check (-not ($manBytes[0] -eq 0xEF -and $manBytes[1] -eq 0xBB) -and $manBytes[0] -eq 0x7B) 'manifest: UTF-8 without BOM'
  Check ($manText -notmatch "`r") 'manifest: LF line ends'
  $m = $manText | ConvertFrom-Json
} catch { Check $false ("manifest: can be read as JSON (" + $_.Exception.Message + ")") }

if ($null -ne $m) {
  Check ($m.format -eq 'synedria-migration' -and $m.version -eq 1 -and $m.tool -eq 'export-for-mac.ps1') 'manifest: format, version, tool'
  Check ([string]$m.createdAt -match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$') 'manifest: createdAt is UTC ISO 8601'
  $topNames = @($m.PSObject.Properties | ForEach-Object { $_.Name })
  Check (($topNames -join ',') -eq 'format,version,createdAt,tool,source,target,projects,pathMap,files,totals,warnings,notMoved') 'manifest: the top-level keys of the contract, in order'
  # Not in the package: one conversation opened in the source root itself, one outside it (counted as conversations).
  Check ($m.notMoved.root -eq $src -and $m.notMoved.rootSessions -eq 1 -and $m.notMoved.rootFolders -eq 1 -and $m.notMoved.otherSessions -eq 1 -and $m.notMoved.otherFolders -eq 1) 'manifest: notMoved counts the conversations of the root itself and outside it'
  Check ($m.source.os -eq 'windows' -and $m.source.pathStyle -eq 'windows' -and $m.source.computer -eq 'FAKE-PC' -and $m.source.user -eq 'tester' -and $m.source.home -eq $winHome -and $m.source.projectsRoot -eq $projRoot -and $m.source.root -eq $src) 'manifest: source (os, pathStyle, computer, user, home, projectsRoot, root)'
  Check ($m.target.os -eq 'macos' -and $m.target.pathStyle -eq 'posix' -and $m.target.user -eq 'macuser' -and $m.target.home -eq '/Users/macuser' -and $m.target.root -eq '/Users/macuser/dev') 'manifest: target (os, pathStyle, user, home, root)'

  $projs = @($m.projects)
  $byName = @{}
  foreach ($p in $projs) { $byName[[string]$p.name] = $p }
  Check ((@($projs | ForEach-Object { $_.name }) -join ',') -ceq 'gone-proj,magazines,notes-app,Rook,wool') 'manifest: the projects that have something to move (empty-one is not there)'
  $keysOk = $true
  foreach ($p in $projs) {
    if ((@($p.PSObject.Properties | ForEach-Object { $_.Name }) -join ',') -ne 'name,path,git,origin,dirty,ahead,targetName,targetPath,historyFolders,env,desktopRecords') { $keysOk = $false }
    foreach ($h in @($p.historyFolders)) { if ((@($h.PSObject.Properties | ForEach-Object { $_.Name }) -join ',') -ne 'name,cwd,targetCwd,targetName,worktree,sessions,bytes') { $keysOk = $false } }
  }
  Check $keysOk 'manifest: every project and history folder has the keys of the contract'
  $rook = $byName['Rook']; $mkt = $byName['magazines']; $notes = $byName['notes-app']; $wool = $byName['wool']; $gone = $byName['gone-proj']
  Check ($rook.path -ceq $pRook -and $rook.git -eq $true -and $rook.origin -eq 'https://github.com/example/rook.git') 'Rook: path, git, origin'
  Check ($rook.targetName -ceq 'rook' -and $rook.targetPath -ceq '/Users/macuser/dev/rook') 'targetName: repository name when the folder name differs in case (Rook -> rook)'
  Check ($mkt.targetName -ceq 'pathfinders' -and $mkt.targetPath -ceq '/Users/macuser/dev/pathfinders') 'targetName: last part of the origin without .git (magazines -> pathfinders)'
  Check ($notes.git -eq $false -and $notes.origin -eq '' -and $notes.targetName -ceq 'notes-app') 'targetName: Windows folder name when there is no origin (notes-app)'
  Check ($wool.targetName -ceq 'wool' -and $wool.origin -eq 'git@github.com:example/wool.git') 'targetName: ssh form of the origin (wool)'
  Check ($rook.ahead -eq 0 -and $rook.dirty -ge 1) 'git: Rook has no commit and has files that are not committed'
  Check ($mkt.ahead -eq 1 -and $mkt.dirty -eq 1) 'git: magazines has 1 commit not pushed and 1 changed file'
  Check ($wool.ahead -eq 0 -and $wool.dirty -eq 0) 'git: wool is clean and pushed'
  Check ($gone.git -eq $false -and $gone.path -ceq $pGone -and @($gone.historyFolders).Count -eq 1 -and @($gone.historyFolders)[0].cwd -ceq $pGone) 'a project whose folder is gone still gets its conversations packed'

  $rh = @{}
  foreach ($p in $projs) { foreach ($h in @($p.historyFolders)) { $rh[[string]$h.name] = $h } }
  Check ($rh.Count -eq 8 -and -not $rh.ContainsKey($h8) -and -not $rh.ContainsKey($h9)) 'history folders: 8 packed; the outside folder and the folder of the root itself are not'
  Check (@($rook.historyFolders).Count -eq 2 -and $rh[$h1].cwd -ceq $pRook -and $rh[$h1].sessions -eq 2 -and $rh[$h1].worktree -eq $false) 'history folder with the exact name: cwd is the project path, 2 conversations'
  Check ($rh[$h1].targetCwd -ceq '/Users/macuser/dev/rook' -and $rh[$h1].targetName -ceq '-Users-macuser-dev-rook') 'history folder: targetName is computed from the NEW path'
  Check ($rh[$h2].cwd -ceq $rookDocs -and $rh[$h2].targetCwd -ceq '/Users/macuser/dev/rook/docs' -and $rh[$h2].targetName -ceq '-Users-macuser-dev-rook-docs') 'history folder of a sub folder: cwd found in its transcripts'
  Check ($rh.ContainsKey($h3) -and $rh[$h3].cwd -ceq $pWool -and $rh[$h3].targetCwd -ceq '/Users/macuser/dev/wool') 'history folder name compared without case (lower-case drive letter)'
  Check ($rh[$h4].worktree -eq $true -and $rh[$h4].cwd -ceq $wtWool -and $rh[$h4].sessions -eq 2 -and $rh[$h4].targetCwd -ceq '/Users/macuser/dev/wool/.claude/worktrees/fix-1' -and $rh[$h4].targetName -ceq '-Users-macuser-dev-wool--claude-worktrees-fix-1') 'history folder of a worktree: worktree = true, cwd and target from the transcripts'
  Check ($rh[$h7].cwd -eq '' -and $rh[$h7].targetCwd -eq '' -and $rh[$h7].targetName -ceq '-Users-macuser-dev-wool-mystery-sub') 'history folder with no cwd in its transcripts: packed with cwd "", name = new project name + rest of the old name'
  Check (@($m.warnings | Where-Object { $_ -match [regex]::Escape($h7) }).Count -eq 1) 'history folder with no cwd: there is a warning'
  $bytesOk = $true
  foreach ($k in $rh.Keys) {
    $sum = 0
    foreach ($f in @(Get-ChildItem -LiteralPath ('\\?\' + (Join-Path $projRoot $k)) -Recurse -Force | Where-Object { -not $_.PSIsContainer })) { $sum += $f.Length }
    if ([int64]$rh[$k].bytes -ne $sum) { $bytesOk = $false }
  }
  Check $bytesOk 'history folders: bytes is the size of the folder'

  # path map
  $rows = @($m.pathMap)
  $sorted = $true
  for ($i = 1; $i -lt $rows.Count; $i++) { if (([string]$rows[$i].from).Length -gt ([string]$rows[$i - 1].from).Length) { $sorted = $false } }
  Check ($rows.Count -eq 13 -and $sorted) 'pathMap: one row per project root and per history folder (13), longest "from" first'
  $pm = @{}
  foreach ($row in $rows) { $pm[[string]$row.from] = [string]$row.to }
  Check ($pm[$pRook] -ceq '/Users/macuser/dev/rook' -and $pm[$pMkt] -ceq '/Users/macuser/dev/pathfinders' -and $pm[$pGone] -ceq '/Users/macuser/dev/gone-proj') 'pathMap: project roots'
  Check ($pm[$h1Dir] -ceq '/Users/macuser/.claude/projects/-Users-macuser-dev-rook' -and $pm[(Join-Path $projRoot $h4)] -ceq '/Users/macuser/.claude/projects/-Users-macuser-dev-wool--claude-worktrees-fix-1') 'pathMap: history folders (old folder under projectsRoot -> new folder under the target home)'
  Check (@($rows | Where-Object { ([string]$_.to) -match '\\' }).Count -eq 0) 'pathMap: no backslash in a "to"'

  # files
  $files = @($m.files)
  $staged = @(Get-FileNames $stage1 | ForEach-Object { $_.Replace('\', '/') } | Where-Object { $_ -ne 'manifest.json' })
  $listed = @($files | ForEach-Object { [string]$_.path })
  $a1 = Sort-Ordinal $staged
  $a2 = Sort-Ordinal $listed
  Check (($a1 -join "`n") -ceq ($a2 -join "`n")) "staging: the folder holds manifest.json and exactly the listed files, nothing else ($($staged.Count) files)"
  Check ($files.Count -eq 25) "manifest: 25 files (got $($files.Count))"
  $pathsOk = $true; $shaOk = $true; $sizeOk = $true; $kindOk = $true; $projOk = $true
  foreach ($f in $files) {
    $fp = [string]$f.path
    if ($fp.StartsWith('/') -or $fp.Contains('\') -or $fp.Contains(':') -or (('/' + $fp + '/').Contains('/../'))) { $pathsOk = $false }
    if (@('transcript', 'subagent', 'sidecar', 'memory', 'desktop', 'env') -notcontains [string]$f.kind) { $kindOk = $false }
    if (-not $byName.ContainsKey([string]$f.project)) { $projOk = $false }
    $sp = Join-Path $stage1 ($fp.Replace('/', '\'))
    if (-not (Test-Path -LiteralPath ('\\?\' + $sp))) { $shaOk = $false; continue }
    if ([string]$f.sha256 -cnotmatch '^[0-9a-f]{64}$' -or (Sha $sp) -cne [string]$f.sha256) { $shaOk = $false }
    if ((Get-Item -LiteralPath ('\\?\' + $sp)).Length -ne [int64]$f.bytes) { $sizeOk = $false }
  }
  Check $pathsOk 'manifest: every path is relative, uses "/", has no "..", no drive, no leading "/"'
  Check $shaOk 'manifest: every SHA-256 is right (lower-case hex, equal to the staged file)'
  Check $sizeOk 'manifest: every size is right'
  Check ($kindOk -and $projOk) 'manifest: every file has a known kind and a project of the list'
  # staged copy == source, for every file
  $srcOk = $true
  foreach ($f in $files) {
    $fp = [string]$f.path
    $source = ''
    if ($fp.StartsWith('projects/')) { $source = Join-Path $projRoot ($fp.Substring(9).Replace('/', '\')) }
    elseif ($fp.StartsWith('desktop/')) { $source = Join-Path $deskSessions ($fp.Substring(8).Replace('/', '\')) }
    elseif ($fp.StartsWith('env/')) { $source = Join-Path $src ($fp.Substring(4).Replace('/', '\')) }
    if (-not $source -or -not (Test-Path -LiteralPath ('\\?\' + $source)) -or (Sha $source) -cne [string]$f.sha256) { $srcOk = $false }
  }
  Check $srcOk 'staging: every file is a byte-for-byte copy of its source (SHA-256), at the place the layout says'
  function Kind([string]$path) { return [string](@($files | Where-Object { $_.path -ceq $path })[0].kind) }
  $pre1 = 'projects/' + $h1 + '/'
  Check ((Kind ($pre1 + (Sid 1) + '.jsonl')) -eq 'transcript' -and (Kind ($pre1 + (Sid 1) + '/subagents/agent-a1.jsonl')) -eq 'subagent' -and (Kind ($pre1 + (Sid 1) + '/subagents/agent-a1.meta.json')) -eq 'subagent') 'kinds: transcript, subagent'
  Check ((Kind ($pre1 + (Sid 1) + '/tool-results/' + $oddFile)) -eq 'sidecar' -and (Kind ($pre1 + (Sid 1) + '/note.json')) -eq 'sidecar' -and (Kind ($pre1 + 'memory/MEMORY.md')) -eq 'memory') 'kinds: sidecar, memory'
  Check ($listed -ccontains ($pre1 + (Sid 1) + '/tool-results/' + $greekFile) -and $listed -ccontains ($pre1 + 'memory/' + $greek + ' note.md')) 'a file name with Greek letters is packed and listed as it is'
  Check ($listed -ccontains ($pre1 + (Sid 1) + '/tool-results/' + $oddFile)) 'a file name with spaces and brackets is packed'
  $kinds = @{}
  foreach ($f in $files) { $kinds[[string]$f.kind] = 1 + [int]$kinds[[string]$f.kind] }
  Check ($kinds['transcript'] -eq 10 -and $kinds['subagent'] -eq 2 -and $kinds['memory'] -eq 2 -and $kinds['sidecar'] -eq 5 -and $kinds['desktop'] -eq 3 -and $kinds['env'] -eq 4) 'kinds: 10 transcripts, 2 subagent files, 2 memory, 5 sidecar, 3 desktop, 4 env'

  # .env
  $envPaths = @($files | Where-Object { $_.kind -eq 'env' } | ForEach-Object { [string]$_.path })
  $envPaths = Sort-Ordinal $envPaths
  Check (($envPaths -join '|') -ceq 'env/Rook/.env|env/Rook/docs/.env.local|env/notes-app/sub dir/.env.staging|env/wool/.claude/.env.test') '.env files: the 4 real ones, under env/<Windows project name>/<relative path>'
  Check (@($listed | Where-Object { $_ -match '\.env\.example$' }).Count -eq 0) '.env.example is left out'
  Check (@($listed | Where-Object { $_ -match 'node_modules|/build/|worktrees/fix-1/\.env' }).Count -eq 0) '.env files in node_modules, build and .claude/worktrees are left out'
  Check ((@($rook.env) -join '|') -ceq '.env|docs/.env.local' -and @($mkt.env).Count -eq 0 -and (@($notes.env) -join '|') -ceq 'sub dir/.env.staging') 'projects[].env lists the relative paths'

  # Desktop records
  $deskPaths = @($files | Where-Object { $_.kind -eq 'desktop' } | ForEach-Object { [string]$_.path })
  $deskPaths = Sort-Ordinal $deskPaths
  $dpre = 'desktop/' + $acc + '/' + $org + '/'
  Check (($deskPaths -join '|') -ceq ($dpre + (Did 1) + '.json|' + $dpre + (Did 2) + '.json|' + $dpre + (Did 4) + '.json')) 'Desktop records: only the ones inside a project of the source root, under desktop/<account>/<org>/'
  Check ($rook.desktopRecords -eq 1 -and $wool.desktopRecords -eq 1 -and $mkt.desktopRecords -eq 1 -and $notes.desktopRecords -eq 0) 'Desktop records: owner from originCwd, or from cwd when originCwd is empty (the top-level one, not a nested "cwd")'
  Check (@($listed | Where-Object { $_ -match 'archived-sessions|scheduled-tasks' }).Count -eq 0) 'Desktop: other files of the organisation folder are not packed'

  # totals
  $sumBytes = 0
  foreach ($f in $files) { $sumBytes += [int64]$f.bytes }
  Check ($m.totals.projects -eq 5 -and $m.totals.historyFolders -eq 8 -and $m.totals.sessions -eq 10 -and $m.totals.files -eq 26 -and [int64]$m.totals.bytes -eq $sumBytes -and $m.totals.desktopRecords -eq 3 -and $m.totals.envFiles -eq 4) 'manifest: totals'
  Check (@($m.warnings).Count -ge 3 -and @($m.warnings | Where-Object { $_ -isnot [string] }).Count -eq 0) 'manifest: warnings are plain sentences'
  Check ($manText -notmatch $secret) 'manifest: holds no .env contents'
}
Check (-not (Test-Path -LiteralPath (Join-Path $stage1 '.synedria-staging'))) 'staging only: the folder is exactly the package (no marker file left in it)'

# ---------- 4. -Only, -MapFile, bad input ----------
Write-Host ''
Write-Host 'Options and bad input:'
$mapFile = Join-Path $Work 'map.json'
New-File $mapFile '{ "wool": "timber" }'
$stage3 = Join-Path $Work 'stage3'
$r = Invoke-Exporter ($base + @('-Execute', '-StagingOnly', '-StagingDir', $stage3, '-Only', 'wool,rook', '-MapFile', $mapFile))
$allOutput.Add($r.text)
$m3 = $null
try { $m3 = (Read-Utf8 (Join-Path $stage3 'manifest.json')) | ConvertFrom-Json } catch { $m3 = $null }
Check ($r.code -eq 0 -and $null -ne $m3 -and (@($m3.projects | ForEach-Object { $_.name }) -join ',') -ceq 'Rook,wool') '-Only: only the named projects are packed (names compared without case)'
if ($null -ne $m3) {
  $w3 = @($m3.projects | Where-Object { $_.name -eq 'wool' })[0]
  Check ($w3.targetName -ceq 'timber' -and $w3.targetPath -ceq '/Users/macuser/dev/timber' -and (@($w3.historyFolders | ForEach-Object { $_.targetName }) -join '|') -match '-Users-macuser-dev-timber--claude-worktrees-fix-1') '-MapFile: the name from the file wins over the origin, also in the history folder names'
  Check (@($m3.files | Where-Object { $_.project -ne 'Rook' -and $_.project -ne 'wool' }).Count -eq 0 -and $m3.totals.desktopRecords -eq 2) '-Only: no file of another project'
}
# -KeepNames -NoEnv: a cloud drive folder (the Server page, second source). The target folder keeps the
# name of this computer, and no .env is read or packed.
$stageKeep = Join-Path $Work 'stage-keep'
$r = Invoke-Exporter ($base + @('-Execute', '-StagingOnly', '-StagingDir', $stageKeep, '-Only', 'rook,magazines', '-KeepNames', '-NoEnv'))
$allOutput.Add($r.text)
$mk = $null
try { $mk = (Read-Utf8 (Join-Path $stageKeep 'manifest.json')) | ConvertFrom-Json } catch { $mk = $null }
Check ($r.code -eq 0 -and $null -ne $mk) "-KeepNames -NoEnv: the staging run ends with exit code 0 (got $($r.code))"
if ($null -ne $mk) {
  $kr = @($mk.projects | Where-Object { $_.name -eq 'Rook' })[0]
  $km = @($mk.projects | Where-Object { $_.name -eq 'magazines' })[0]
  Check ($kr.targetName -ceq 'Rook' -and $kr.targetPath -ceq '/Users/macuser/dev/Rook' -and $km.targetName -ceq 'magazines') '-KeepNames: the target folder keeps the name of this computer (not the repository name)'
  Check ((@($kr.historyFolders | ForEach-Object { $_.targetName }) -join '|') -cmatch '-Users-macuser-dev-Rook') '-KeepNames: the history folder names follow the kept name'
  Check (@($mk.files | Where-Object { $_.kind -eq 'env' }).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $stageKeep 'env'))) '-NoEnv: no .env is packed'
  Check ($r.text -notmatch [regex]::Escape($secret)) '-NoEnv: no secret in the output'
}
$stageBadIn = Join-Path $Work 'stage-bad-input'
$before = Get-Listing $Work
$r = Invoke-Exporter (@('-SourceRoot', (Join-Path $Work 'no-such-root'), '-ProjectsRoot', $projRoot, '-DesktopDir', $deskSessions, '-OutDir', $outDir))
$allOutput.Add($r.text)
Check ($r.code -eq 1) "bad input: a source root that does not exist gives exit code 1 (got $($r.code))"
$r = Invoke-Exporter ($base + @('-Only', 'no-such-project'))
$allOutput.Add($r.text)
Check ($r.code -eq 1) "bad input: -Only with an unknown project gives exit code 1 (got $($r.code))"
$r = Invoke-Exporter ($base + @('-Execute', '-StagingOnly', '-StagingDir', $stage1))
$allOutput.Add($r.text)
Check ($r.code -eq 1) "bad input: a staging folder that is not empty gives exit code 1 (got $($r.code))"
$mapClash = Join-Path $tools 'map-clash.json'
New-File $mapClash '{ "wool": "rook" }'
$before = Get-Listing $Work
$r = Invoke-Exporter ($base + @('-Execute', '-StagingOnly', '-StagingDir', $stageBadIn, '-MapFile', $mapClash))
$allOutput.Add($r.text)
Check ($r.code -eq 1 -and -not (Test-Path -LiteralPath $stageBadIn)) "bad input: two projects with the same target folder give exit code 1 before anything is copied (got $($r.code))"
$r = Invoke-Exporter ($base + @('-Execute', '-StagingOnly', '-StagingDir', (Join-Path $pRook '_stage')))
$allOutput.Add($r.text)
Check ($r.code -eq 1) "bad input: a staging folder inside the source root gives exit code 1 (got $($r.code))"
Check ($before -eq (Get-Listing $Work)) 'bad input: nothing was written by these runs'

# ---------- 5. 7-Zip ----------
Write-Host ''
Write-Host '7-Zip (no real 7-Zip is used and no archive is made):'
$stageNo7z = Join-Path $Work 'stage-no7z'
$env:SYNEDRIA_7Z_PATH = Join-Path $tools 'no-such-7z.exe'
$before = Get-Listing $Work
$r = Invoke-Exporter ($base + @('-Execute', '-StagingDir', $stageNo7z))
$allOutput.Add($r.text)
Check ($r.code -eq 3) "-Execute without 7-Zip: exit code 3 (got $($r.code))"
Check ($r.text -match 'winget install --id 7zip\.7zip -e') '-Execute without 7-Zip: one clear line says how to install it'
Check (($before -eq (Get-Listing $Work)) -and -not (Test-Path -LiteralPath $stageNo7z) -and -not (Test-Path -LiteralPath $outDir)) '-Execute without 7-Zip: it stops BEFORE anything is copied or created'

# A stand-in for 7z.exe: it writes down its arguments and its working folder, and puts a small
# text file where the archive would be. It is not 7-Zip and the file is not an archive.
$fake7z = Join-Path $tools 'fake7z.cmd'
$fakeLog = Join-Path $tools 'fake7z-args.txt'
$stub = @(
  '@echo off',
  '> "%~dp0fake7z-args.txt" echo ARGS=%*',
  '>> "%~dp0fake7z-args.txt" echo CWD=%CD%',
  ':next',
  'if "%~1"=="" goto end',
  'if /i "%~x1"==".7z" echo not an archive, a placeholder made by the tests> "%~1"',
  'shift',
  'goto next',
  ':end',
  'exit /b 0'
) -join "`r`n"
New-File $fake7z ($stub + "`r`n")
$stage2 = Join-Path $Work 'stage2'
$env:SYNEDRIA_7Z_PATH = $fake7z
$r = Invoke-Exporter ($base + @('-Execute', '-StagingDir', $stage2))
$allOutput.Add($r.text)
Check ($r.code -eq 0) "-Execute with the stand-in for 7-Zip: exit code 0 (got $($r.code))"
$log = ''
if (Test-Path -LiteralPath $fakeLog) { $log = Read-Utf8 $fakeLog }
$am = [regex]::Match($log, '(?m)^ARGS=a -t7z -mhe=on -mx=1 -p "?(.+?\\claude-export-\d{8}-\d{6}\.7z)"? manifest\.json projects desktop env\s*$')
Check $am.Success '7-Zip is called with: a -t7z -mhe=on -mx=1 -p <archive> manifest.json projects desktop env ("-p" has no value)'
Check ($log -match ('(?mi)^CWD=' + [regex]::Escape($stage2) + '\s*$')) '7-Zip runs with the staging folder as working directory'
$placeholder = ''
if ($am.Success) { $placeholder = $am.Groups[1].Value }
Check ($placeholder -and (Split-Path -Parent $placeholder) -ieq $outDir -and (Test-Path -LiteralPath $placeholder)) 'the archive name is <OutDir>\claude-export-<yyyyMMdd-HHmmss>.7z'
Check (-not (Test-Path -LiteralPath $stage2)) 'after 7-Zip ends with code 0 the script removes its own staging folder'
Check ($r.text -notmatch '(?i)password[^.\r\n]*[:=]\s*\S') 'the output shows no password'

# 7-Zip ends with an error: the staging folder stays.
$fail7z = Join-Path $tools 'fail7z.cmd'
New-File $fail7z ("@echo off`r`nexit /b 2`r`n")
$stage4 = Join-Path $Work 'stage4'
$env:SYNEDRIA_7Z_PATH = $fail7z
$r = Invoke-Exporter ($base + @('-Execute', '-StagingDir', $stage4))
$allOutput.Add($r.text)
Check ($r.code -eq 4 -and (Test-Path -LiteralPath (Join-Path $stage4 'manifest.json'))) "7-Zip ends with an error: exit code 4 and the staging folder is left in place (got $($r.code))"

# The staging folder is removed only when it is the script's own: here its marker file is gone
# (the stand-in deletes it), so the folder must stay.
$baseNoOut = @($base[0..($base.Count - 3)])
$noMark7z = Join-Path $tools 'fake7z-nomarker.cmd'
New-File $noMark7z ((@('@echo off', 'del "%CD%\.synedria-staging"', ':next', 'if "%~1"=="" goto end', 'if /i "%~x1"==".7z" echo not an archive, a placeholder made by the tests> "%~1"', 'shift', 'goto next', ':end', 'exit /b 0') -join "`r`n") + "`r`n")
$stage5 = Join-Path $Work 'stage5'
$env:SYNEDRIA_7Z_PATH = $noMark7z
$r = Invoke-Exporter ($baseNoOut + @('-OutDir', (Join-Path $Work 'out2'), '-Execute', '-StagingDir', $stage5))
$allOutput.Add($r.text)
Check ($r.code -eq 0 -and (Test-Path -LiteralPath (Join-Path $stage5 'manifest.json')) -and $r.text -match 'was NOT removed') "a staging folder without the marker file is not removed, and the report says where it is (got $($r.code))"

# Here the staging folder existed before the run and is not under TEMP (TEMP of the child process
# points to another folder of the fake tree), so the folder must stay.
$stage6 = Join-Path $Work 'stage6'
$otherTemp = Join-Path $Work 'other-temp'
New-Item -ItemType Directory -Force -Path $stage6, $otherTemp | Out-Null
$env:SYNEDRIA_7Z_PATH = $fake7z
$realTemp = $env:TEMP
$env:TEMP = $otherTemp
try { $r = Invoke-Exporter ($baseNoOut + @('-OutDir', (Join-Path $Work 'out3'), '-Execute', '-StagingDir', $stage6)) } finally { $env:TEMP = $realTemp }
$allOutput.Add($r.text)
Check ($r.code -eq 0 -and (Test-Path -LiteralPath (Join-Path $stage6 'manifest.json')) -and $r.text -match 'was NOT removed') "a staging folder that the script did not create and that is not under TEMP is not removed (got $($r.code))"
$env:SYNEDRIA_7Z_PATH = Join-Path $tools 'no-such-7z.exe'

# ---------- 6. long paths ----------
Write-Host ''
Write-Host 'Long paths:'
$longWork = Join-Path $Work 'long'
$src2 = Join-Path $longWork 'src'
$proj2 = Join-Path $longWork 'winhome\.claude\projects'
$pDeep = Join-Path $src2 'Deep'
New-File (Join-Path $pDeep 'readme.txt') "deep`n"
$hDeep = Enc $pDeep
New-File (Join-Path $proj2 ($hDeep + '\' + (Sid 21) + '.jsonl')) (Transcript (Sid 21) $pDeep '')
$deepRel = (Sid 21) + '\tool-results'
for ($i = 0; $i -lt 5; $i++) { $deepRel += '\' + ('d' * 40) }
$deepRel += '\long name [x].txt'
$deepFile = Join-Path $proj2 ($hDeep + '\' + $deepRel)
New-File $deepFile 'a file with a very long path'
$stageLong = Join-Path $longWork 'stage'
$r = Invoke-Exporter (@('-SourceRoot', $src2, '-ProjectsRoot', $proj2, '-DesktopDir', (Join-Path $longWork 'no-desktop'), '-SourceHome', (Join-Path $longWork 'winhome'), '-OutDir', $outDir, '-Execute', '-StagingOnly', '-StagingDir', $stageLong))
$allOutput.Add($r.text)
$stagedDeep = Join-Path $stageLong ('projects\' + $hDeep + '\' + $deepRel)
Check ($deepFile.Length -gt 260 -and $stagedDeep.Length -gt 260) "the test file has a path longer than 260 characters ($($deepFile.Length) in the source, $($stagedDeep.Length) in the staging folder)"
Check ($r.code -eq 0 -and (Test-Path -LiteralPath ('\\?\' + $stagedDeep)) -and (Sha $stagedDeep) -ceq (Sha $deepFile)) 'a file with a long path is copied and equal to its source'
Check ($r.text -match 'no folder found') 'no Claude Desktop data folder: the run still works and says so'

# ---------- 6a. git: no secret of the origin URL, work on other branches, a repository that git refuses ----------
Write-Host ''
Write-Host 'Git origin and work that is only on this computer:'
$g2 = Join-Path $Work 'git2'
$src3 = Join-Path $g2 'src'
$home3 = Join-Path $g2 'winhome'
$proj3 = Join-Path $home3 '.claude\projects'
$tokA = 'FAKETOKEN-DO-NOT-USE-aaaa1111'            # obviously fake; it must never be printed or packed
$tokB = 'FAKETOKEN-DO-NOT-USE-bbbb2222'
$pTok = Join-Path $src3 'tok-app'                 # origin https://user:token@host/...
$pPat = Join-Path $src3 'pat-app'                 # origin https://token@host/...
$pSsh = Join-Path $src3 'ssh-app'                 # origin ssh://git@host/... : the user name is no secret and stays
$pBr = Join-Path $src3 'branchy'                  # pushed branch, plus work on another branch, in a worktree and in a stash
$pRen = Join-Path $src3 'renamed'                 # the repository has another name than the folder
$n3 = 30
foreach ($pp in @($pTok, $pPat, $pSsh, $pBr, $pRen)) {
  $n3++
  New-File (Join-Path $pp 'main.txt') "one`n"
  New-File (Join-Path $pp '.gitignore') ".claude/`n"
  New-File (Join-Path $proj3 ((Enc $pp) + '\' + (Sid $n3) + '.jsonl')) (Transcript (Sid $n3) $pp '')
  Invoke-Git $pp @('init', '-q')
  Invoke-Git $pp @('symbolic-ref', 'HEAD', 'refs/heads/trunk')
}
Invoke-Git $pTok @('remote', 'add', 'origin', ('https://fakeuser:' + $tokA + '@github.com/example/tok-repo.git'))
Invoke-Git $pPat @('remote', 'add', 'origin', ('https://' + $tokB + '@github.com/example/pat-repo.git'))
Invoke-Git $pSsh @('remote', 'add', 'origin', 'ssh://git@github.com/example/ssh-repo.git')
Invoke-Git $pRen @('remote', 'add', 'origin', 'https://github.com/example/other-repo.git')
Invoke-Git $pRen @('add', '-A')
Invoke-Git $pRen ($idArgs + @('commit', '-q', '-m', 'first, not pushed'))
# branchy: the branch that is checked out is pushed and follows origin/trunk ...
Invoke-Git $pBr @('remote', 'add', 'origin', 'https://github.com/example/branchy.git')
Invoke-Git $pBr @('add', '-A')
Invoke-Git $pBr ($idArgs + @('commit', '-q', '-m', 'first'))
Invoke-Git $pBr @('update-ref', 'refs/remotes/origin/trunk', 'HEAD')
Invoke-Git $pBr @('config', 'branch.trunk.remote', 'origin')
Invoke-Git $pBr @('config', 'branch.trunk.merge', 'refs/heads/trunk')
# ... a second local branch holds one commit that is on no remote ...
Invoke-Git $pBr @('checkout', '-q', '-b', 'feature-local')
New-File (Join-Path $pBr 'feature.txt') "local only`n"
Invoke-Git $pBr @('add', '-A')
Invoke-Git $pBr ($idArgs + @('commit', '-q', '-m', 'local only'))
Invoke-Git $pBr @('checkout', '-q', 'trunk')
# ... a worktree (as Claude Desktop makes them) holds one more such commit and two changed files ...
Invoke-Git $pBr @('worktree', 'add', '-q', '-b', 'wt-branch', '.claude/worktrees/wt1')
$wtBr = Join-Path $pBr '.claude\worktrees\wt1'
New-File (Join-Path $wtBr 'wt-commit.txt') "worktree only`n"
Invoke-Git $wtBr @('add', '-A')
Invoke-Git $wtBr ($idArgs + @('commit', '-q', '-m', 'worktree only'))
New-File (Join-Path $wtBr 'new-a.txt') "not committed`n"
New-File (Join-Path $wtBr 'new-b.txt') "not committed`n"
# ... and one stash.
New-File (Join-Path $pBr 'main.txt') "changed, then stashed`n"
Invoke-Git $pBr ($idArgs + @('stash', '-q'))

$base3 = @('-SourceRoot', $src3, '-ProjectsRoot', $proj3, '-DesktopDir', (Join-Path $g2 'no-desktop'), '-SourceHome', $home3, '-SourceUser', 'tester', '-SourceComputer', 'FAKE-PC',
  '-TargetUser', 'macuser', '-TargetHome', '/Users/macuser', '-TargetRoot', '/Users/macuser/dev', '-OutDir', $outDir)
$g2Before = Get-HashListing $g2
$report3 = Join-Path $Work 'report3.md'
$r = Invoke-Exporter ($base3 + @('-ReportPath', $report3))
$allOutput.Add($r.text)
$rep3 = ''
if (Test-Path -LiteralPath $report3) { $rep3 = Read-Utf8 $report3; Remove-Item -LiteralPath $report3 -Force }
Check ($r.code -eq 0 -and $rep3) "dry run on the second fake tree: exit code 0 and a report file (got $($r.code))"
Check ($r.text -notmatch 'FAKETOKEN' -and $r.text -notmatch 'fakeuser') 'origin with user:token@ : the dry run prints neither the token nor the user name'
Check ($rep3 -notmatch 'FAKETOKEN' -and $rep3 -notmatch 'fakeuser') 'origin with user:token@ : the report file holds neither the token nor the user name'
Check ($r.text -match '(?m)^\| tok-app \|.*\| https://github\.com/example/tok-repo\.git \|.*\| `/Users/macuser/dev/tok-repo` \|\s*$') 'origin with user:token@ : the row shows the address without the user part, the target name is still the repository name'
Check ($r.text -match '(?m)^\| pat-app \|.*\| https://github\.com/example/pat-repo\.git \|.*\| `/Users/macuser/dev/pat-repo` \|\s*$') 'origin with token@ : the row shows the address without the token'
Check ($r.text -match '(?m)^\| ssh-app \|.*\| ssh://git@github\.com/example/ssh-repo\.git \|.*\| `/Users/macuser/dev/ssh-repo` \|\s*$') 'origin ssh://git@host/... : the user name of ssh is kept'
Check ($r.text -match '(?m)^\| branchy \| 1 \| 0 \|.*\| https://github\.com/example/branchy\.git \| 2 \| 2 \| 0 \| `/Users/macuser/dev/branchy` \|\s*$') 'row of branchy: 2 commits not pushed (a local branch and a worktree branch), 2 changed files (in the worktree folder)'
Check ($r.text -match '(?m)^- branchy: 2 commits not pushed, 2 changed files \(2 of them in worktree folders\), 1 stashes\s*$') 'list of work that is only on this computer: branchy with its other branches, its worktree files and its stash'

$stage7 = Join-Path $Work 'stage7'
$r = Invoke-Exporter ($base3 + @('-Execute', '-StagingOnly', '-StagingDir', $stage7))
$allOutput.Add($r.text)
$man7 = ''
$m7 = $null
try { $man7 = Read-Utf8 (Join-Path $stage7 'manifest.json'); $m7 = $man7 | ConvertFrom-Json } catch { $m7 = $null }
Check ($r.code -eq 0 -and $null -ne $m7) "staging of the second fake tree: exit code 0 and a manifest (got $($r.code))"
Check ($r.text -notmatch 'FAKETOKEN' -and $man7 -and $man7 -notmatch 'FAKETOKEN' -and $man7 -notmatch 'fakeuser') 'origin with user:token@ : manifest.json holds neither the token nor the user name'
if ($null -ne $m7) {
  $by7 = @{}
  foreach ($p in @($m7.projects)) { $by7[[string]$p.name] = $p }
  Check ($by7['tok-app'].origin -ceq 'https://github.com/example/tok-repo.git' -and $by7['pat-app'].origin -ceq 'https://github.com/example/pat-repo.git' -and $by7['ssh-app'].origin -ceq 'ssh://git@github.com/example/ssh-repo.git') 'manifest: origin without the user part (https), with the user name (ssh)'
  Check ($by7['tok-app'].targetName -ceq 'tok-repo' -and $by7['pat-app'].targetName -ceq 'pat-repo') 'manifest: targetName still comes from the cleaned origin'
  Check ($by7['branchy'].ahead -eq 2 -and $by7['branchy'].dirty -eq 2) 'manifest: branchy has ahead = 2 and dirty = 2'
  Check (@($m7.warnings | Where-Object { $_ -match 'branchy has work that is only on this computer: 2 commits not pushed, 2 changed files' }).Count -eq 1) 'manifest: a warning names the work of branchy that is only on this computer'
  Check ($by7['renamed'].ahead -eq 1 -and $by7['renamed'].targetName -ceq 'other-repo') 'manifest: renamed has 1 commit not pushed and the target name of its repository'
}

# git is not on PATH: the origin is read from .git\config, and it is cleaned in the same way.
$oldPath = $env:PATH
$env:PATH = (Join-Path $env:SystemRoot 'System32') + ';' + $env:SystemRoot + ';' + (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0')
try {
  if (Get-Command git -CommandType Application -ErrorAction SilentlyContinue) { Skip 'git not on PATH: git is in a Windows folder here, the case cannot be made' }
  else {
    $r = Invoke-Exporter $base3
    $allOutput.Add($r.text)
    Check ($r.code -eq 0 -and $r.text -notmatch 'FAKETOKEN' -and $r.text -notmatch 'fakeuser') "git not on PATH: the origin from .git\config is printed without token and user name (got $($r.code))"
    Check ($r.text -match '(?m)^\| tok-app \|.*\| https://github\.com/example/tok-repo\.git \| \? \| \? \|.*\| `/Users/macuser/dev/tok-repo` \|\s*$') 'git not on PATH: the cleaned origin still gives the target name'
  }
} finally { $env:PATH = $oldPath }

# git refuses every repository (git's own test switch for "the folder belongs to another account").
$emptyCfg = Join-Path $tools 'empty-gitconfig'
New-File $emptyCfg ''
$oldG1 = $env:GIT_TEST_ASSUME_DIFFERENT_OWNER; $oldG2 = $env:GIT_CONFIG_GLOBAL; $oldG3 = $env:GIT_CONFIG_NOSYSTEM
$env:GIT_TEST_ASSUME_DIFFERENT_OWNER = '1'; $env:GIT_CONFIG_GLOBAL = $emptyCfg; $env:GIT_CONFIG_NOSYSTEM = '1'
try {
  $probe = Invoke-Tool $git.Source @('-C', $pRen, 'status', '--porcelain')
  if ($probe.code -eq 0) { Skip 'git refuses the repository: this git does not know the test switch, the case cannot be made' }
  else {
    $r = Invoke-Exporter $base3
    $allOutput.Add($r.text)
    Check ($r.code -eq 0 -and $r.text -match '(?m)^\| renamed \| 1 \| 0 \|.*\| https://github\.com/example/other-repo\.git \| \? \| \? \| 0 \| `/Users/macuser/dev/other-repo` \|\s*$') "git refuses the repository: origin from .git\config, target name of the repository, '?' for commits and files (got $($r.code))"
    Check ($r.text -notmatch 'renamed: git folder with no origin' -and $r.text -notmatch 'Project renamed has no git origin') 'git refuses the repository: the project is not reported as "no git origin"'
    Check ($r.text -match '(?m)^- renamed: not known \(git could not read this repository\)\s*$') 'git refuses the repository: the work that is only here is "not known", never 0'
    Check ($r.text -notmatch 'FAKETOKEN') 'git refuses the repository: the origin from .git\config is cleaned too'
  }
} finally { $env:GIT_TEST_ASSUME_DIFFERENT_OWNER = $oldG1; $env:GIT_CONFIG_GLOBAL = $oldG2; $env:GIT_CONFIG_NOSYSTEM = $oldG3 }
Check ($g2Before -ceq (Get-HashListing $g2)) 'the second fake tree did not change (names and SHA-256, with .git, the worktree and the stash)'

# ---------- 6b. the output folder and the staging folder ----------
Write-Host ''
Write-Host 'Output folder inside the staging folder:'
$env:SYNEDRIA_7Z_PATH = $fake7z
$stageX = Join-Path $Work 'stage-x'
$before = Get-Listing $Work
$r = Invoke-Exporter ($baseNoOut + @('-OutDir', $stageX, '-Execute', '-StagingDir', $stageX))
$allOutput.Add($r.text)
Check ($r.code -eq 1 -and $r.text -match 'must not be the staging folder or inside it') "-OutDir equal to -StagingDir: exit code 1 with a clear line (got $($r.code))"
$r = Invoke-Exporter ($baseNoOut + @('-OutDir', (Join-Path $stageX 'out'), '-Execute', '-StagingDir', $stageX))
$allOutput.Add($r.text)
Check ($r.code -eq 1 -and $r.text -match 'must not be the staging folder or inside it') "-OutDir inside -StagingDir: exit code 1 with a clear line (got $($r.code))"
Check (($before -eq (Get-Listing $Work)) -and -not (Test-Path -LiteralPath $stageX)) '-OutDir inside -StagingDir: nothing was copied or created, 7-Zip was not started'
# The same folder under another spelling: the staging folder is a link (junction) to a folder that
# holds the output folder. Only a look at the disk itself can see that.
$linkReal = Join-Path $Work 'link-real'
$linkStage = Join-Path $linkReal 'stage'
$linkJ = Join-Path $Work 'link-j'
New-Item -ItemType Directory -Force -Path $linkStage | Out-Null
$mk = Invoke-Tool 'cmd.exe' @('/c', 'mklink', '/J', $linkJ, $linkStage)
$linkOk = $false
if ($mk.code -eq 0 -and (Test-Path -LiteralPath $linkJ)) {
  try {
    [System.IO.File]::WriteAllText((Join-Path $linkJ 'probe.txt'), 'probe')
    $linkOk = (Test-Path -LiteralPath (Join-Path $linkStage 'probe.txt'))
    [System.IO.File]::Delete((Join-Path $linkStage 'probe.txt'))
  } catch { $linkOk = $false }
}
if (-not $linkOk) { Skip 'output folder inside the staging folder through a link: a working link could not be made here' }
else {
  $r = Invoke-Exporter ($baseNoOut + @('-OutDir', (Join-Path $linkStage 'out'), '-Execute', '-StagingDir', $linkJ))
  $allOutput.Add($r.text)
  Check ($r.code -eq 1 -and $r.text -match 'is inside the staging folder') "-OutDir inside -StagingDir through a link: exit code 1 before anything is copied (got $($r.code))"
  Check (@(Get-FileNames $linkReal).Count -eq 0 -and (Test-Path -LiteralPath $linkJ)) '-OutDir inside -StagingDir through a link: no file is left, and the folder that was given is not removed'
}
if (Test-Path -LiteralPath $linkJ) { try { [System.IO.Directory]::Delete($linkJ) } catch { } }

# ---------- 6c. no archive was made: the copies in clear form do not stay behind unseen ----------
Write-Host ''
Write-Host 'Staging folder when no archive was made:'
function Get-StagingLeft([string]$tempDir) {
  if (-not (Test-Path -LiteralPath $tempDir)) { return @() }
  return @(Get-ChildItem -LiteralPath $tempDir -Directory -Force | Where-Object { $_.Name -like 'synedria-export-*' })
}
function Invoke-WithTemp([string]$tempDir, [string[]]$argList) {
  $keepTemp = $env:TEMP
  $env:TEMP = $tempDir
  try { return (Invoke-Exporter $argList) } finally { $env:TEMP = $keepTemp }
}
# 7-Zip ends with an error, staging folder at the default place (a new folder under TEMP), two runs.
$tempA = Join-Path $Work 'fake-temp-a'
New-Item -ItemType Directory -Force -Path $tempA | Out-Null
$env:SYNEDRIA_7Z_PATH = $fail7z
$r = Invoke-WithTemp $tempA ($baseNoOut + @('-OutDir', (Join-Path $Work 'out4'), '-Execute'))
$allOutput.Add($r.text)
$r2 = Invoke-WithTemp $tempA ($baseNoOut + @('-OutDir', (Join-Path $Work 'out4'), '-Execute'))
$allOutput.Add($r2.text)
Check ($r.code -eq 4 -and $r2.code -eq 4) "7-Zip ends with an error, default staging folder, two runs: exit code 4 both times (got $($r.code), $($r2.code))"
Check (@(Get-StagingLeft $tempA).Count -eq 0 -and @(Get-FileNames $tempA | Where-Object { $_ -match '\.env|\.jsonl$' }).Count -eq 0) '7-Zip ends with an error: no staging folder and no copy of a conversation or .env stays in TEMP'
Check ($r.text -match 'The staging folder was removed' -and $r.text -match 'No archive was made') '7-Zip ends with an error: the report says that no archive was made and that the staging folder was removed'
# 7-Zip ends with an error, staging folder given with -StagingDir: it stays for a look, without the .env copies.
$stage8 = Join-Path $Work 'stage8'
$r = Invoke-Exporter ($baseNoOut + @('-OutDir', (Join-Path $Work 'out4'), '-Execute', '-StagingDir', $stage8))
$allOutput.Add($r.text)
Check ($r.code -eq 4 -and (Test-Path -LiteralPath (Join-Path $stage8 'manifest.json')) -and (Test-Path -LiteralPath (Join-Path $stage8 'projects'))) "7-Zip ends with an error, -StagingDir given: exit code 4, the folder stays (got $($r.code))"
Check (-not (Test-Path -LiteralPath (Join-Path $stage8 'env')) -and @(Get-FileNames $stage8 | Where-Object { $_ -match '(^|\\)\.env' }).Count -eq 0) '7-Zip ends with an error, -StagingDir given: the copies of the .env files are taken out of the folder'
Check ($r.text -match 'WITHOUT the copies of the \.env files' -and $r.text -match 'in clear form: remove it yourself') '7-Zip ends with an error, -StagingDir given: the output names the folder and says that it holds copies in clear form'
# A copy fails (a source file is held open by another program): exit code 2, nothing stays in TEMP.
$tempB = Join-Path $Work 'fake-temp-b'
New-Item -ItemType Directory -Force -Path $tempB | Out-Null
$env:SYNEDRIA_7Z_PATH = $fake7z
$lockFile = Join-Path $projRoot ($h4 + '\' + (Sid 5) + '\tool-results\r.txt')
$lock = [System.IO.File]::Open('\\?\' + $lockFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::None)
try { $r = Invoke-WithTemp $tempB ($baseNoOut + @('-OutDir', (Join-Path $Work 'out5'), '-Execute')) } finally { $lock.Close() }
$allOutput.Add($r.text)
Check ($r.code -eq 2 -and $r.text -match 'copy failed') "a copy fails: exit code 2 (got $($r.code))"
Check (@(Get-StagingLeft $tempB).Count -eq 0 -and $r.text -match 'The staging folder was removed' -and -not (Test-Path -LiteralPath (Join-Path $Work 'out5'))) 'a copy fails: the staging folder under TEMP is removed, the output says so, no archive is started'
# A staging folder that an earlier run left in TEMP (the window was closed) is named in the report.
$tempC = Join-Path $Work 'fake-temp-c'
$oldLeft = Join-Path $tempC 'synedria-export-20260101-000000-abcdef12'
New-File (Join-Path $oldLeft '.synedria-staging') 'synedria-staging 00000000000000000000000000000000 2026-01-01T00:00:00Z'
New-File (Join-Path $oldLeft 'env\Rook\.env') "API_KEY=$secret-old`n"
New-File (Join-Path $tempC 'synedria-export-not-a-staging-folder\readme.txt') "no marker file here`n"
$before = Get-Listing $Work
$r = Invoke-WithTemp $tempC $base
$allOutput.Add($r.text)
Check ($r.code -eq 0 -and $r.text -match '(?s)## Staging folders of earlier runs that did not end.*abcdef12.*in clear form') "dry run: a staging folder that an earlier run left in TEMP is named, with the note that it holds copies in clear form (got $($r.code))"
Check ($r.text -notmatch 'not-a-staging-folder' -and $before -eq (Get-Listing $Work)) 'dry run: a folder without the marker file is not named, and nothing was changed or removed'

# Ctrl+C at the 7-Zip password prompt. The exporter runs in its own hidden console; a stand-in
# for 7-Zip waits there, and a helper sends Ctrl+C to that console only.
# A program that starts this test can have Ctrl+C switched off for all its children (Git Bash and
# other tools do). So a small starter switches Ctrl+C on again, starts the exporter with
# "powershell -File", ignores Ctrl+C itself and hands on the exit code of the exporter.
$tempD = Join-Path $Work 'fake-temp-d'
New-Item -ItemType Directory -Force -Path $tempD | Out-Null
$wait7z = Join-Path $tools 'wait7z.cmd'
$waitFlag = Join-Path $tools 'wait7z-flag.txt'
New-File $wait7z ((@('@echo off', 'echo waiting> "%~dp0wait7z-flag.txt"', 'powershell.exe -NoProfile -Command "Start-Sleep -Seconds 90"', 'exit /b 255') -join "`r`n") + "`r`n")
$sender = Join-Path $tools 'send-ctrl-c.ps1'
New-File $sender ((@(
      'param([int]$TargetPid)',
      'Add-Type -Namespace SynTest -Name Con -MemberDefinition ''',
      '[DllImport("kernel32.dll")] public static extern bool FreeConsole();',
      '[DllImport("kernel32.dll")] public static extern bool AttachConsole(uint pid);',
      '[DllImport("kernel32.dll")] public static extern bool SetConsoleCtrlHandler(IntPtr h, bool add);',
      '[DllImport("kernel32.dll")] public static extern bool GenerateConsoleCtrlEvent(uint ev, uint grp);''',
      '[void][SynTest.Con]::FreeConsole()',
      'if (-not [SynTest.Con]::AttachConsole([uint32]$TargetPid)) { exit 3 }',
      '[void][SynTest.Con]::SetConsoleCtrlHandler([IntPtr]::Zero, $true)',
      'if (-not [SynTest.Con]::GenerateConsoleCtrlEvent(0, 0)) { exit 4 }',
      'Start-Sleep -Milliseconds 300',
      'exit 0') -join "`r`n") + "`r`n")
$starter = Join-Path $tools 'start-with-ctrl-c.ps1'
New-File $starter ((@(
      'param([string]$ArgFile)',
      'Add-Type -Namespace SynTest -Name Con2 -MemberDefinition ''[DllImport("kernel32.dll")] public static extern bool SetConsoleCtrlHandler(IntPtr h, bool add);''',
      '[void][SynTest.Con2]::SetConsoleCtrlHandler([IntPtr]::Zero, $false)',
      '$psi = New-Object System.Diagnostics.ProcessStartInfo',
      '$psi.FileName = ''powershell.exe''',
      '$psi.Arguments = [System.IO.File]::ReadAllText($ArgFile, [System.Text.Encoding]::UTF8)',
      '$psi.UseShellExecute = $false',
      '$p = [System.Diagnostics.Process]::Start($psi)',
      '[void][SynTest.Con2]::SetConsoleCtrlHandler([IntPtr]::Zero, $true)',
      '$p.WaitForExit()',
      'exit $p.ExitCode') -join "`r`n") + "`r`n")
function Join-Args([string[]]$argList) { return ((@($argList) | ForEach-Object { '"' + $_ + '"' }) -join ' ') }
$ccOut = Join-Path $tools 'ctrl-c-out.txt'
$ccErr = Join-Path $tools 'ctrl-c-err.txt'
$ccArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $exporter) + $baseNoOut + @('-OutDir', (Join-Path $Work 'out6'), '-Execute')
$ccArgFile = Join-Path $tools 'ctrl-c-args.txt'
New-File $ccArgFile (Join-Args $ccArgs)
# The stand-in is a batch file: after Ctrl+C cmd.exe asks "Terminate batch job (Y/N)?". With an
# empty file as input it gets no answer and ends at once, as 7-Zip does by itself.
$ccIn = Join-Path $tools 'ctrl-c-in.txt'
New-File $ccIn ''
$env:SYNEDRIA_7Z_PATH = $wait7z
$keepTemp = $env:TEMP
$env:TEMP = $tempD
$ccProc = $null
try { $ccProc = Start-Process -FilePath 'powershell.exe' -ArgumentList (Join-Args @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $starter, '-ArgFile', $ccArgFile)) -WindowStyle Hidden -RedirectStandardInput $ccIn -RedirectStandardOutput $ccOut -RedirectStandardError $ccErr -PassThru }
catch { $ccProc = $null }
finally { $env:TEMP = $keepTemp; $env:SYNEDRIA_7Z_PATH = $fake7z }
if ($null -eq $ccProc) { Skip 'Ctrl+C at the password prompt: a hidden console could not be started here' }
else {
  $null = $ccProc.Handle
  $polls = 0
  while (-not (Test-Path -LiteralPath $waitFlag) -and -not $ccProc.HasExited -and $polls -lt 600) { Start-Sleep -Milliseconds 200; $polls++ }
  $reached = (Test-Path -LiteralPath $waitFlag)
  $stagedThen = @(Get-StagingLeft $tempD).Count
  $sent = -1
  if ($reached) {
    Start-Sleep -Milliseconds 500
    try { $sp = Start-Process -FilePath 'powershell.exe' -ArgumentList (Join-Args @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $sender, '-TargetPid', [string]$ccProc.Id)) -WindowStyle Hidden -PassThru -Wait; $sent = $sp.ExitCode } catch { $sent = -1 }
  }
  $ended = $false
  if ($sent -eq 0) { $ended = $ccProc.WaitForExit(45000) }
  if (-not $ended) {
    # No Ctrl+C arrived, or the run did not end: stop the hidden console with everything in it.
    [void](Invoke-Tool 'taskkill.exe' @('/PID', [string]$ccProc.Id, '/T', '/F'))
    [void]$ccProc.WaitForExit(10000)
  }
  $ccText = ''
  foreach ($f in @($ccOut, $ccErr)) { if (Test-Path -LiteralPath $f) { $ccText += (Read-Utf8 $f) + "`n" } }
  $allOutput.Add($ccText)
  if (-not $reached) { Check $false 'Ctrl+C at the password prompt: the run reached the 7-Zip step' }
  elseif ($sent -ne 0) { Skip "Ctrl+C at the password prompt: Ctrl+C could not be sent to the hidden console here (helper code $sent)" }
  else {
    Check ($stagedThen -eq 1) 'Ctrl+C at the password prompt: while 7-Zip waits, the staging folder is under TEMP'
    Check ($ended -and $ccProc.ExitCode -eq 4) "Ctrl+C at the password prompt: the run ends, and not with exit code 0 (got $($ccProc.ExitCode), expected 4)"
    Check ($ccText -match 'the run was stopped before it ended' -and $ccText -match 'No archive was made') 'Ctrl+C at the password prompt: a line says that the run was stopped and that no archive was made'
    Check (@(Get-StagingLeft $tempD).Count -eq 0 -and $ccText -match 'The staging folder was removed') 'Ctrl+C at the password prompt: the staging folder with the copies in clear form is removed, and the output says so'
    Check (@(Get-FileNames (Join-Path $Work 'out6')).Count -eq 0) 'Ctrl+C at the password prompt: there is no archive'
  }
}
$env:SYNEDRIA_7Z_PATH = Join-Path $tools 'no-such-7z.exe'

# ---------- 6d. relative paths count from the PowerShell location ----------
Write-Host ''
Write-Host 'Relative paths:'
$relA = Join-Path $Work 'rel-process-folder'      # the folder of the process (where the window was opened)
$relB = Join-Path $Work 'rel-location'            # the PowerShell location (after "cd")
New-Item -ItemType Directory -Force -Path $relA, $relB | Out-Null
New-File (Join-Path $relB 'map.json') '{ "magazines": "promo2" }'
$oldCd = [System.Environment]::CurrentDirectory
[System.Environment]::CurrentDirectory = $relA
Push-Location -LiteralPath $relB
$txtRel = ''; $codeRel = -1; $txtRel2 = ''; $codeRel2 = -1
try {
  $p = @{ SourceRoot = $src; ProjectsRoot = $projRoot; DesktopDir = $deskSessions; SourceHome = $winHome; OutDir = $outDir; TargetUser = 'macuser'; MapFile = 'map.json'; ReportPath = 'rel-report.md' }
  $txtRel = (@(& $exporter @p *>&1 | ForEach-Object { [string]$_ }) -join "`n")
  $codeRel = $LASTEXITCODE
  $p = @{ SourceRoot = $src; ProjectsRoot = $projRoot; DesktopDir = $deskSessions; SourceHome = $winHome; OutDir = $outDir; TargetUser = 'macuser'; Execute = $true; StagingOnly = $true; StagingDir = 'rel-stage' }
  $txtRel2 = (@(& $exporter @p *>&1 | ForEach-Object { [string]$_ }) -join "`n")
  $codeRel2 = $LASTEXITCODE
} finally { Pop-Location; [System.Environment]::CurrentDirectory = $oldCd }
$allOutput.Add($txtRel)
$allOutput.Add($txtRel2)
Check ($codeRel -eq 0 -and $txtRel -match '`/Users/macuser/dev/promo2`') "relative -MapFile: read from the PowerShell location (got $codeRel)"
Check ((Test-Path -LiteralPath (Join-Path $relB 'rel-report.md')) -and -not (Test-Path -LiteralPath (Join-Path $relA 'rel-report.md'))) 'relative -ReportPath: written in the PowerShell location, not in the folder of the process'
Check ($codeRel2 -eq 0 -and (Test-Path -LiteralPath (Join-Path $relB 'rel-stage\manifest.json')) -and -not (Test-Path -LiteralPath (Join-Path $relA 'rel-stage'))) "relative -StagingDir: built in the PowerShell location, not in the folder of the process (got $codeRel2)"

# ---------- 7. the source did not change ----------
Write-Host ''
Write-Host 'The source:'
$sourceAfter = (Get-HashListing $src) + "`n---`n" + (Get-HashListing $winHome) + "`n---`n" + (Get-HashListing $deskData)
Check ($sourceBefore -ceq $sourceAfter) 'nothing in the fake source changed in all these runs (names and SHA-256 of every file: projects with their .git, history, Desktop data)'
$joined = ($allOutput -join "`n")
Check ($joined -notmatch $secret) 'no run printed the contents of a .env'
Check ($joined -notmatch 'put-your-key-here|change-me') 'no run printed the contents of a .env.example'

# =====================================================================
# END TO END: fake tree -> exporter staging -> importer into a fake home
# (written from the contract of scripts\mac\import-from-windows.py, not from its code)
# =====================================================================
Write-Host ''
Write-Host 'END TO END (exporter staging -> scripts\mac\import-from-windows.py -> fake home):'
$py = $null
foreach ($cand in @('python', 'python3')) {
  $c = Get-Command $cand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $c) { continue }
  $v = Invoke-Tool $c.Source @('--version')
  if ($v.code -eq 0 -and $v.text -match 'Python 3\.(\d+)' -and [int]$Matches[1] -ge 8) { $py = $c.Source; break }
}
if (-not $py) { Skip 'END TO END: python 3.8 or newer is not on PATH' }
elseif (-not (Test-Path -LiteralPath $importer)) { Skip 'END TO END: scripts\mac\import-from-windows.py does not exist yet' }
elseif ($null -eq $m) { Check $false 'END TO END: needs the staging folder of section 3' }
else {
  $oldEnc = $env:PYTHONIOENCODING
  $oldU8 = $env:PYTHONUTF8
  $env:PYTHONIOENCODING = 'utf-8'
  $env:PYTHONUTF8 = '1'
  try {
    # The fake Mac: a home, a dev root with two of the projects, a Desktop data folder with one account and organisation.
    $macHome = Join-Path $Work 'machome'
    $macDev = Join-Path $macHome 'dev'
    $macProjects = Join-Path $macHome '.claude\projects'
    $macDesk = Join-Path $Work 'macdesk\claude-code-sessions'
    $macAcc = '33333333-cccc-4ccc-8ccc-333333333333'
    $macOrg = '44444444-dddd-4ddd-8ddd-444444444444'
    $macOrgDir = Join-Path $macDesk ($macAcc + '\' + $macOrg)
    New-Item -ItemType Directory -Force -Path $macOrgDir | Out-Null
    New-File (Join-Path $macDev 'rook\README.md') "# rook on the fake Mac`n"
    New-Item -ItemType Directory -Force -Path (Join-Path $macDev 'rook\docs') | Out-Null
    Invoke-Git (Join-Path $macDev 'rook') @('init', '-q')
    Invoke-Git (Join-Path $macDev 'rook') @('remote', 'add', 'origin', 'git@github.com:example/rook.git')
    $keepEnv = Join-Path $macDev 'wool\.claude\.env.test'
    New-File $keepEnv "ALREADY=here`n"
    $keepEnvSha = Sha $keepEnv
    $imBase = @($importer, $stage1, '--home', $macHome, '--dev-root', $macDev, '--desktop-dir', $macDesk)
    $imOut = New-Object System.Collections.Generic.List[string]
    $stageBefore = Get-HashListing $stage1

    # dry run
    $before = (Get-Listing $macHome) + "`n---`n" + (Get-Listing (Join-Path $Work 'macdesk')) + "`n---`n" + (Get-Listing $stage1)
    $r = Invoke-Tool $py $imBase
    $imOut.Add($r.text)
    Check ($r.code -eq 0) "importer dry run: exit code 0 (got $($r.code))"
    Check ($before -ceq ((Get-Listing $macHome) + "`n---`n" + (Get-Listing (Join-Path $Work 'macdesk')) + "`n---`n" + (Get-Listing $stage1))) 'importer dry run: no change in the fake home, the fake Desktop folder and the package'
    if ($r.code -ne 0) { Write-Host ($r.text -split "`n" | Select-Object -Last 15 | Out-String) }

    # real run into the fake home
    $r = Invoke-Tool $py ($imBase + @('--execute', '--backup', 'none'))
    $imOut.Add($r.text)
    Check ($r.code -eq 0) "importer --execute: exit code 0 (got $($r.code))"
    if ($r.code -ne 0) { Write-Host ($r.text -split "`n" | Select-Object -Last 15 | Out-String) }
    function Find-Imported([string]$leaf) {
      if (-not (Test-Path -LiteralPath $macProjects)) { return @() }
      return @(Get-ChildItem -LiteralPath $macProjects -Recurse -Force | Where-Object { -not $_.PSIsContainer -and $_.Name -ceq $leaf })
    }
    $allIn = $true
    foreach ($n in (@(1..9) + 12)) { if (@(Find-Imported ((Sid $n) + '.jsonl')).Count -ne 1) { $allIn = $false } }
    Check $allIn 'every packed conversation is in <home>/.claude/projects, one time'
    Check (@(Find-Imported ((Sid 10) + '.jsonl')).Count -eq 0 -and @(Find-Imported ((Sid 11) + '.jsonl')).Count -eq 0) 'conversations that were not packed are not there'

    $f1 = @(Find-Imported ((Sid 1) + '.jsonl'))
    if ($f1.Count -eq 1) {
      $dir1 = $f1[0].Directory
      $lines = Read-Jsonl $f1[0].FullName
      $srcLines = @((Read-Utf8 (Join-Path $h1Dir ((Sid 1) + '.jsonl'))) -split "`n" | Where-Object { $_ })
      $newLines = @((Read-Utf8 $f1[0].FullName) -split "`n" | Where-Object { $_ })
      $newCwd = [string]$lines[1].cwd
      Check ($lines.Count -eq 6 -and $newLines.Count -eq $srcLines.Count) 'transcript: same number of lines'
      Check ($newCwd -and $newCwd -notmatch [regex]::Escape($pRook) -and $newCwd -match '[\\/]rook$') 'transcript: top-level cwd is the new project path (repository name "rook")'
      Check ($dir1.Name -ceq (Enc $newCwd)) 'transcript: its folder name is the folder name rule applied to the NEW cwd'
      Check ($newLines[0] -ceq $srcLines[0]) 'transcript: a line with nothing to change is the same byte for byte (Greek title kept)'
      Check ([string]$lines[1].message.content -ceq ("first $greek")) 'transcript: Greek text of a changed line is kept'
      $ctx = $lines[2].serverClassifierContext.context
      Check ([string]$ctx.live_cwd -ceq $newCwd -and [string]$ctx.git_state.cwd -ceq $newCwd -and [string]$ctx.git_state.root -ceq $newCwd) 'level 2: the Git Bash forms in serverClassifierContext are mapped to the same new path'
      Check ([string]$lines[2].wireIngestContext.toolu_01.cwd -ceq $newCwd) 'level 2: wireIngestContext.<id>.cwd is mapped'
      Check ([string]$lines[2].message.content[0].text -ceq ('open ' + (Esc $pRook) + '\\file.txt now')) 'level 2: the text of the conversation is not changed'
      Check ([string]$lines[3].relocatedCwd -ceq $newCwd) 'relocatedCwd is mapped'
      $rpd = [string]$lines[4].snapshot.trackedFileBackups.'a.txt'.realParentDir
      Check ($rpd -notmatch [regex]::Escape($h1) -and $rpd.Replace('\', '/').EndsWith('/.claude/projects/' + $dir1.Name)) 'level 2: realParentDir (old history folder) is mapped to the new history folder'
      Check ([string]$lines[5].cwd -ceq 'Q:\outside\place') 'a cwd with no row in the path map is left alone'
      $sub = Join-Path $dir1.FullName ((Sid 1) + '\subagents\agent-a1.jsonl')
      Check ((Test-Path -LiteralPath $sub) -and [string]((Read-Jsonl $sub)[0].cwd) -ceq $newCwd) 'subagent transcript: copied next to its conversation and its cwd is mapped'
      $g = Join-Path $dir1.FullName ((Sid 1) + '\tool-results\' + $greekFile)
      $o = Join-Path $dir1.FullName ((Sid 1) + '\tool-results\' + $oddFile)
      Check ((Test-Path -LiteralPath $g) -and (Sha $g) -ceq (Sha (Join-Path $h1Dir ((Sid 1) + '\tool-results\' + $greekFile)))) 'sidecar with a Greek file name: copied byte for byte'
      Check ((Test-Path -LiteralPath $o) -and (Sha $o) -ceq (Sha (Join-Path $h1Dir ((Sid 1) + '\tool-results\' + $oddFile)))) 'sidecar with spaces and brackets in its name: copied byte for byte'
      Check ((Test-Path -LiteralPath (Join-Path $dir1.FullName 'memory\MEMORY.md')) -and (Sha (Join-Path $dir1.FullName 'memory\MEMORY.md')) -ceq (Sha (Join-Path $h1Dir 'memory\MEMORY.md'))) 'memory files: copied byte for byte'
    } else { Check $false 'transcript of Rook: found one time (the checks of its contents are skipped)' }

    $f3 = @(Find-Imported ((Sid 3) + '.jsonl'))
    $f4 = @(Find-Imported ((Sid 4) + '.jsonl'))
    $f5 = @(Find-Imported ((Sid 5) + '.jsonl'))
    $f7 = @(Find-Imported ((Sid 7) + '.jsonl'))
    $f9 = @(Find-Imported ((Sid 9) + '.jsonl'))
    if ($f3.Count -eq 1) {
      $c3 = [string](Read-Jsonl $f3[0].FullName)[1].cwd
      Check ($c3 -match '[\\/]rook/docs$' -and $f3[0].Directory.Name -ceq (Enc $c3)) 'sub folder of a project: cwd and folder name are mapped (.../rook/docs)'
    } else { Check $false 'sub folder of a project: its conversation is found one time' }
    $woolCwd = ''
    if ($f4.Count -eq 1) {
      $woolCwd = [string](Read-Jsonl $f4[0].FullName)[1].cwd
      Check ($woolCwd -match '[\\/]wool$' -and $f4[0].Directory.Name -ceq (Enc $woolCwd)) 'Windows source paths are compared without case (lower-case drive letter is mapped)'
    } else { Check $false 'project wool: its conversation is found one time' }
    if ($f5.Count -eq 1) {
      $c5 = [string](Read-Jsonl $f5[0].FullName)[1].cwd
      Check ($c5 -match '[\\/]wool/\.claude/worktrees/fix-1$' -and $f5[0].Directory.Name -ceq (Enc $c5)) 'worktree conversation: mapped path, every backslash of the rest became "/"'
    } else { Check $false 'worktree conversation: found one time' }
    if ($f7.Count -eq 1) {
      $c7 = [string](Read-Jsonl $f7[0].FullName)[1].cwd
      Check ($c7 -match '[\\/]pathfinders$') 'project with another repository name: magazines -> pathfinders (its folder does not have to exist)'
    } else { Check $false 'project magazines: its conversation is found one time' }
    if ($f9.Count -eq 1 -and $woolCwd) {
      Check ($f9[0].Directory.Name -ceq ((Enc $woolCwd) + '-mystery-sub')) 'history folder with no cwd: new project folder name + the rest of the old name'
    } else { Check $false 'history folder with no cwd: its conversation is found one time' }

    # .env
    $e1 = Join-Path $macDev 'rook\.env'
    $e2 = Join-Path $macDev 'rook\docs\.env.local'
    Check ((Test-Path -LiteralPath $e1) -and (Sha $e1) -ceq (Sha (Join-Path $pRook '.env'))) '.env: placed in the project folder that exists (rook)'
    Check ((Test-Path -LiteralPath $e2) -and (Sha $e2) -ceq (Sha (Join-Path $rookDocs '.env.local'))) '.env: placed at its relative path (rook/docs/.env.local)'
    Check ((Sha $keepEnv) -ceq $keepEnvSha) '.env: a file that exists already is not written over'
    Check (-not (Test-Path -LiteralPath (Join-Path $macDev 'notes-app'))) '.env: nothing is created for a project that has no folder here'
    Check (@(Get-FileNames $macHome | Where-Object { $_ -match '\.env\.example$' }).Count -eq 0) '.env.example is nowhere in the fake home'
    Check (@(Get-FileNames $macOrgDir).Count -eq 0) 'no Desktop record is written without --test-desktop'

    # second run: nothing is written over
    $before = Get-HashListing $macHome
    $r = Invoke-Tool $py ($imBase + @('--execute', '--backup', 'none'))
    $imOut.Add($r.text)
    Check ($r.code -eq 0 -and $before -ceq (Get-HashListing $macHome)) 'second --execute run: exit code 0 and not one file of the fake home changed'

    # --test-desktop: the records of ONE project.
    # On Windows the importer refuses to write a record while claude.exe runs (the Desktop app, or the
    # Claude Code that runs these tests). With claude.exe running, the plain command must refuse;
    # then the check is replaced in the importer's own process, the way tests\test_import_from_windows.py does it.
    if (Get-Process -Name 'claude' -ErrorAction SilentlyContinue) {
      $r = Invoke-Tool $py ($imBase + @('--execute', '--backup', 'none', '--test-desktop', 'rook'))
      $imOut.Add($r.text)
      Check ($r.code -eq 0 -and $r.text -match 'STOPPED, no record was written: the Claude app is running' -and @(Get-FileNames $macOrgDir).Count -eq 0) "--test-desktop while claude.exe runs: refused, no record written (got $($r.code))"
    } else { Skip '--test-desktop while claude.exe runs: claude.exe is not running now' }
    $launcher = Join-Path $Work 'importer-app-closed.py'
    New-File $launcher ("import importlib.util, sys`n" +
      "spec = importlib.util.spec_from_file_location('synedria_importer_under_test', sys.argv[1])`n" +
      "m = importlib.util.module_from_spec(spec)`n" +
      "spec.loader.exec_module(m)`n" +
      "m.claude_app_running = lambda: False`n" +
      "sys.exit(m.main(sys.argv[2:]))`n")
    $r = Invoke-Tool $py (@($launcher) + $imBase + @('--execute', '--backup', 'none', '--test-desktop', 'rook'))
    $imOut.Add($r.text)
    Check ($r.code -eq 0) "importer --test-desktop rook: exit code 0 (got $($r.code))"
    $recs = @(Get-FileNames $macOrgDir)
    Check ($recs.Count -eq 1 -and $recs[0] -ceq ((Did 1) + '.json')) '--test-desktop: only the record of that one project, in the account and organisation folder that exists, same file name'
    if ($recs.Count -ge 1 -and (Test-Path -LiteralPath (Join-Path $macOrgDir ((Did 1) + '.json')))) {
      $recText = Read-Utf8 (Join-Path $macOrgDir ((Did 1) + '.json'))
      $rec = $recText | ConvertFrom-Json
      Check (($recText.TrimEnd("`r", "`n")) -notmatch "`n" -and $recText -notmatch '": ') 'Desktop record: one compact line'
      Check (@($rec.bridgeSessionIds).Count -eq 0 -and $recText -match '"bridgeSessionIds":\[\]') 'Desktop record: bridgeSessionIds is []'
      Check ([string]$rec.cwd -match '[\\/]rook$' -and [string]$rec.originCwd -ceq [string]$rec.cwd -and [string]@($rec.shellFolders)[0] -ceq [string]$rec.cwd -and $recText -notmatch [regex]::Escape((Esc $pRook))) 'Desktop record: every whole-path value is mapped'
      Check ([string]$rec.folderPlace.cwd -ceq 'Q:\wrong\nested' -and [string]$rec.title -ceq $greek) 'Desktop record: a path with no mapping and the Greek title are kept'
    } else { Check $false 'Desktop record: written (the checks of its contents are skipped)' }
    Check (@(Get-ChildItem -LiteralPath $macDesk -Directory).Count -eq 1 -and @(Get-ChildItem -LiteralPath (Join-Path $macDesk $macAcc) -Directory).Count -eq 1) '--test-desktop: no account or organisation folder was created'

    # a damaged package is refused, nothing is written
    $bad1 = Join-Path $Work 'stage-damaged'
    Copy-Tree $stage1 $bad1
    $victim = Join-Path $bad1 ('projects\' + $h5 + '\' + (Sid 7) + '.jsonl')
    $vb = [System.IO.File]::ReadAllBytes($victim)
    $vb[10] = $vb[10] -bxor 1
    [System.IO.File]::WriteAllBytes($victim, $vb)
    $macHome2 = Join-Path $Work 'machome2'
    New-Item -ItemType Directory -Force -Path $macHome2 | Out-Null
    $r = Invoke-Tool $py @($importer, $bad1, '--home', $macHome2, '--dev-root', (Join-Path $macHome2 'dev'), '--desktop-dir', $macDesk, '--execute', '--backup', 'none')
    $imOut.Add($r.text)
    Check ($r.code -eq 2 -and @(Get-FileNames $macHome2).Count -eq 0) "a package with one changed byte: exit code 2, nothing written (got $($r.code))"
    $bad2 = Join-Path $Work 'stage-extra'
    Copy-Tree $stage1 $bad2
    New-File (Join-Path $bad2 'projects\not-in-the-manifest.txt') 'extra'
    $r = Invoke-Tool $py @($importer, $bad2, '--home', $macHome2, '--dev-root', (Join-Path $macHome2 'dev'), '--desktop-dir', $macDesk, '--execute', '--backup', 'none')
    $imOut.Add($r.text)
    Check ($r.code -eq 2 -and @(Get-FileNames $macHome2).Count -eq 0) "a package with a file that the manifest does not list: exit code 2, nothing written (got $($r.code))"

    $imJoined = ($imOut -join "`n")
    Check ($imJoined -notmatch $secret) 'the importer never printed the contents of a .env'
    Check ($imJoined -notmatch ('first ' + $greek) -and $imJoined -notmatch 'sub agent') 'the importer never printed conversation text'
    Check ($stageBefore -ceq (Get-HashListing $stage1)) 'the package folder was not changed by the importer'
    $sourceEnd = (Get-HashListing $src) + "`n---`n" + (Get-HashListing $winHome) + "`n---`n" + (Get-HashListing $deskData)
    Check ($sourceBefore -ceq $sourceEnd) 'the fake Windows source is still unchanged after the import'
  } catch {
    Check $false ("END TO END stopped: " + $_.Exception.Message)
  } finally {
    $env:PYTHONIOENCODING = $oldEnc
    $env:PYTHONUTF8 = $oldU8
  }
}

# ---------- end ----------
$env:SYNEDRIA_7Z_PATH = $null
if (-not $Keep) { try { Remove-Tree $Work } catch { Write-Host ("  (the fake tree could not be removed: $Work)") } }
else { Write-Host ("The fake tree is left in: $Work") }
Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}  Skipped: {2}" -f $script:pass, $script:fail, $script:skip) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
