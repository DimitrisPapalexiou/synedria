# test-extrafiles.ps1 - app\lib\extrafiles.ps1: the list of the files outside git (Server page, step
# "files"). Builds a fake git project and a fake folder without git under -Work and checks what is
# listed and what is left out, and the JSON list for the server.
# Touches nothing outside -Work. Needs git on PATH (the git part is skipped without it).
# ASCII only. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-extrafiles.ps1 [-Work C:\temp\synedria-test-x]

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-extrafiles'))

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
$env:SYNEDRIA_HOME = Join-Path $Work 'home'
New-Item -ItemType Directory -Force -Path $env:SYNEDRIA_HOME | Out-Null
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'

$utf8 = New-Object System.Text.UTF8Encoding($false)
function New-File([string]$p, [string]$text) {
  [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $p))
  [System.IO.File]::WriteAllText($p, $text, $utf8)
}
# Not named "Git": PowerShell names ignore case, so a function "Git" would call itself instead of git.exe.
function Invoke-TestGit([string]$dir, [string[]]$a) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { $null = @(& git.exe -C $dir -c user.email=t@example.com -c user.name=t -c core.autocrlf=false @a 2>&1); return $LASTEXITCODE }
  finally { $ErrorActionPreference = $old }
}
$greek = -join [char[]](0x0395, 0x03bb, 0x03bb, 0x03ac, 0x03b4, 0x03b1)

Write-Host 'Command line arguments:'
Check ((Format-SynXArg 'abc') -ceq 'abc') 'a plain argument stays as it is'
Check ((Format-SynXArg 'a b') -ceq '"a b"') 'an argument with a space is quoted'
Check ((Format-SynXArg 'C:\a b\') -ceq '"C:\a b\\"') 'a trailing backslash is doubled inside quotes'
Check ((Format-SynXArg 'x"y') -ceq '"x\"y"') 'a quote is escaped'
Check ((Format-SynXArg '') -ceq '""') 'an empty argument is kept'

Write-Host ''
Write-Host 'Project with git:'
$hasGit = [bool](Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
if (-not $hasGit) {
  Write-Host '  SKIP  git is not on PATH' -ForegroundColor Yellow
} else {
  $p = Join-Path $Work 'proj'
  New-Item -ItemType Directory -Force -Path $p | Out-Null
  [void](Invoke-TestGit $p @('init', '-q'))
  New-File (Join-Path $p '.gitignore') "*.log`n.env`n"
  New-File (Join-Path $p 'a.txt') "one`n"
  New-File (Join-Path $p 'gone.txt') "gone`n"
  [void](Invoke-TestGit $p @('add', '.'))
  [void](Invoke-TestGit $p @('commit', '-q', '-m', 'first'))
  New-File (Join-Path $p 'a.txt') "one`ntwo`n"                         # changed, not committed
  Remove-Item -LiteralPath (Join-Path $p 'gone.txt') -Force              # deleted: not listed
  New-File (Join-Path $p 'new.txt') "new`n"                             # untracked
  New-File (Join-Path $p 'staged.txt') "staged`n"                       # staged ("git add"), not committed
  [void](Invoke-TestGit $p @('add', 'staged.txt'))
  New-File (Join-Path $p 'run.log') "log`n"                             # ignored, still listed
  New-File (Join-Path $p ('sub\' + $greek + '.txt')) "greek`n"           # a Greek file name
  New-File (Join-Path $p '.env') "SECRET=x`n"                           # left out
  New-File (Join-Path $p '.env.example') "SECRET=`n"                    # a template: listed
  New-File (Join-Path $p '.claude\settings.local.json') "{}`n"          # listed
  New-File (Join-Path $p 'node_modules\x\f.js') "x`n"                   # left out
  New-File (Join-Path $p 'deep\node_modules\y\g.js') "y`n"              # left out
  New-File (Join-Path $p '.venv\z.py') "z`n"                            # left out
  New-File (Join-Path $p 'target\CACHEDIR.TAG') "Signature: 8a477f597d28d172789f06886806bc55`n"
  New-File (Join-Path $p 'target\debug\big.bin') "big`n"                # cache folder: left out
  $nested = Join-Path $p 'nested'
  New-Item -ItemType Directory -Force -Path $nested | Out-Null
  [void](Invoke-TestGit $nested @('init', '-q'))
  New-File (Join-Path $nested 'n.txt') "n`n"                           # nested repository: listed apart
  $wtCode = Invoke-TestGit $p @('worktree', 'add', '-q', '.claude/worktrees/wt1', '-b', 'wt1')
  if ($wtCode -eq 0) { New-File (Join-Path $p '.claude\worktrees\wt1\in-wt.txt') "w`n" }

  $x = Get-SynExtraFiles $p
  $rels = @($x.files | ForEach-Object { $_.rel } | Sort-Object)
  $want = @('.claude/settings.local.json', '.env.example', 'a.txt', 'new.txt', 'run.log', 'staged.txt', ('sub/' + $greek + '.txt')) | Sort-Object
  Check ($x.git) 'the list comes from git'
  Check (($rels -join '|') -ceq ($want -join '|')) ('listed: changed, staged, untracked, ignored, a Greek name, the .env template (got: ' + ($rels -join ', ') + ')')
  Check ((@($x.nested) -join '|') -ceq 'nested/') 'a nested repository is listed apart (and a worktree is not)'
  Check ($x.envLeftOut -eq 1) '.env is left out and counted'
  $a = @($x.files | Where-Object { $_.rel -eq 'a.txt' })[0]
  Check ($a -and $a.bytes -eq 8 -and $a.full -eq (Join-Path $p 'a.txt') -and $a.mtime -gt 1600000000) 'a file has its size, full path and time'

  $L = New-SynFilesList @([pscustomobject]@{ name = 'proj'; path = $p; target = '/Users/d/dev/proj' }) 'FAKE-PC'
  $doc = $null
  try { $doc = ConvertFrom-Json -InputObject $L.json } catch { $doc = $null }
  Check ($null -ne $doc -and $doc.format -eq 'synedria-files' -and $doc.version -eq 1 -and $doc.computer -eq 'FAKE-PC') 'the list for the server is valid JSON (format, version, computer)'
  Check (-not ($L.json -match '[^\x00-\x7F]')) 'the list is ASCII (names are escaped)'
  if ($doc) {
    $pr = $doc.projects[0]
    Check ($pr.name -eq 'proj' -and $pr.target -eq '/Users/d/dev/proj' -and $pr.envLeftOut -eq 1 -and (@($pr.nested) -join '|') -eq 'nested/') 'project entry: name, target, .env count, nested'
    $rows = @($pr.files)
    $idx = @($rows | ForEach-Object { [int]$_[0] }) -join ','
    Check ($rows.Count -eq 7 -and $idx -eq '0,1,2,3,4,5,6' -and $L.full.Count -eq 7 -and $L.files -eq 7) 'seven files, indexes 0..6, one full path per index'
    $ra = @($rows | Where-Object { $_[1] -eq 'a.txt' })[0]
    $sha = (Get-FileHash -LiteralPath (Join-Path $p 'a.txt') -Algorithm SHA256).Hash.ToLowerInvariant()
    Check ($ra -and [string]$ra[4] -ceq $sha -and [int64]$ra[2] -eq 8) 'the SHA-256 and the size of a file are right'
    $rg = @($rows | Where-Object { $_[1] -eq ('sub/' + $greek + '.txt') })[0]
    Check ($null -ne $rg -and $L.full[[int]$rg[0]] -eq (Join-Path $p ('sub\' + $greek + '.txt'))) 'the Greek name survives the JSON and maps to its full path'
  }
}

Write-Host ''
Write-Host 'Copy of one file (the staging of the step "files"):'
$cs = Join-Path $Work ('copy-src\' + $greek + ' a.bin')
New-File $cs "abc`n"
$cd = Join-Path $Work 'copy-dst'
New-Item -ItemType Directory -Force -Path $cd | Out-Null
$h = ''
try { $h = Copy-SynXFile $cs (Join-Path $cd '0') } catch { $h = 'ERROR ' + $_.Exception.Message }
$want = (Get-FileHash -LiteralPath $cs -Algorithm SHA256).Hash.ToLowerInvariant()
Check ($h -ceq $want -and (Get-FileHash -LiteralPath (Join-Path $cd '0') -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $want) ('a file is copied byte for byte and its SHA-256 is returned (' + $h + ')')
$again = $false
try { [void](Copy-SynXFile $cs (Join-Path $cd '0')) } catch { $again = $true }
Check $again 'a copy never writes over a file'
$fs = New-Object System.IO.FileStream($cs, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
$h2 = ''
try { $h2 = Copy-SynXFile $cs (Join-Path $cd '1') } catch { $h2 = 'ERROR ' + $_.Exception.Message } finally { $fs.Close() }
Check ($h2 -ceq $want) 'a file that another program holds open is still copied'

Write-Host ''
Write-Host 'Folder without git:'
$q = Join-Path $Work 'plain'
New-File (Join-Path $q 'data\x.csv') "1,2`n"
New-File (Join-Path $q 'node_modules\m.js') "m`n"
New-File (Join-Path $q '.env.local') "K=v`n"
New-File (Join-Path $q '.claude\worktrees\w\f.txt') "w`n"
$outside = Join-Path $Work 'outside'
New-File (Join-Path $outside 'o.txt') "o`n"
$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$null = @(& cmd.exe /c mklink /J (Join-Path $q 'link') $outside 2>&1)
$ErrorActionPreference = $old
$y = Get-SynExtraFiles $q
$rels = @($y.files | ForEach-Object { $_.rel } | Sort-Object)
Check (-not $y.git) 'no git: every file of the folder is walked'
Check (($rels -join '|') -ceq 'data/x.csv') ('only data/x.csv is listed (got: ' + ($rels -join ', ') + ')')
Check ($y.envLeftOut -eq 1) '.env.local is left out and counted'
if (Test-Path -LiteralPath (Join-Path $q 'link')) { Check ($y.links -ge 1) 'a junction is not followed (counted as a link)' }
$z = Get-SynExtraFiles (Join-Path $Work 'no-such-folder')
Check ($z.files.Count -eq 0) 'a folder that is not there gives an empty list'

Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
