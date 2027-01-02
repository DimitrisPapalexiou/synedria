# test-quiet.ps1 - the lines that Claude writes by itself when it closes (app\lib\quietlines.ps1), and the comparison
# of two copies of a conversation. Made up data. Only files under -Work.
# ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-quiet.ps1

param([string]$Work = (Join-Path ([System.IO.Path]::GetTempPath()) 'synedria-test-quiet'))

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
$env:SYNEDRIA_PROJECTS_ROOT = Join-Path $Work 'projects'
$env:SYNEDRIA_DESKTOP_DIR = Join-Path $Work 'desktop'
foreach ($f in Get-ChildItem -LiteralPath (Join-Path (Join-Path $repo 'app') 'lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

$sid = 'aaaaaaaa-0000-4000-8000-000000000001'
function Msg([string]$text) { return '{"type":"user","uuid":"' + [guid]::NewGuid() + '","sessionId":"' + $sid + '","message":{"role":"user","content":"' + $text + '"}}' + "`n" }
# The five lines that Claude Desktop 20.12914.0 added when it was closed, with made up values.
$closing = '{"type":"last-prompt","lastPrompt":"remember \"this\" {","leafUuid":"u1","sessionId":"' + $sid + '"}' + "`n" +
  '{"type":"data-flow-records","v":1,"snapshot":true,"records":[{"uuid":"inside","message":"a","content":[1,{"a":"}"}]}],"sessionId":"' + $sid + '"}' + "`n" +
  '{"type":"bridge-session","sessionId":"' + $sid + '","bridgeSessionId":"session_x","lastSequenceNum":4,"ownerAccountUuid":"a","ownerOrganizationUuid":"o"}' + "`n" +
  '{"type":"api-request-route","provider":"p","credential":"c","sessionId":"' + $sid + '"}' + "`n" +
  '{"type":"cost-state","totalCostUSD":0.5,"modelUsage":{"m":{"inputTokens":1},"M":{"inputTokens":2}},"hasUnknownModelCost":false,"sessionId":"' + $sid + '"}' + "`n"
$opening = '{"type":"tools-used","tools":["a"],"sessionId":"' + $sid + '"}' + "`n" + '{"type":"data-flow-incomplete","v":1,"codes":[],"sessionId":"' + $sid + '"}' + "`n" +
  '{"type":"mode","mode":"default","sessionId":"' + $sid + '"}' + "`n" + '{"type":"custom-title","customTitle":"t","sessionId":"' + $sid + '"}' + "`n"
$waiting = '{"type":"queue-operation","operation":"enqueue","content":"not sent yet","sessionId":"' + $sid + '"}' + "`n"

# ---------- one line, one tail ----------
foreach ($ln in ($closing + $opening).TrimEnd("`n").Split("`n")) { Check (Test-SynQuietLine $ln) ('quiet: ' + $ln.Substring(0, [Math]::Min(40, $ln.Length))) }
foreach ($ln in (Msg 'x').Trim(), $waiting.Trim(), '{"type":"something-new","sessionId":"s"}', '{"type":"Mode"}', '{"type":["mode"]}', '{"type":"mode","uuid":"u"}', '{"type":"mode","message":{}}',
  '{"type":"last-prompt","rewound":true}', '{"type":"last-prompt","cutUuid":"u"}', '{"type":"last-prompt","explicit":true}', '{"type":"file-history-snapshot"}', '{"type":"mode"', '{"type":"mode"} x', 'mode', '{}', '[]') {
  Check (-not (Test-SynQuietLine $ln)) ('not quiet: ' + $ln.Substring(0, [Math]::Min(60, $ln.Length)))
}
function Tail([string]$text) { return (Test-SynQuietTail (New-Object System.IO.MemoryStream(, $utf8.GetBytes($text)))) }
Check ((Tail '') -and (Tail $closing) -and (Tail ($closing + "`n`r`n" + $opening))) 'tail: nothing, the lines of closing, empty lines between'
Check (-not (Tail $closing.TrimEnd("`n")) -and -not (Tail ($closing + '{"type":"mo')) -and -not (Tail ($closing + (Msg 'x') + $closing))) 'tail: a line that is not complete, a message in the middle'
$longRecord = '{"type":"data-flow-records","records":["' + ('x' * 200000) + '"],"sessionId":"s"}' + "`n"
Check ((Tail ($longRecord + $closing)) -and -not (Tail ($longRecord + (Msg 'x')))) 'tail: a line longer than one block'
$keep = $script:SynQuietBytes
$script:SynQuietBytes = 1000
Check (-not (Tail ($closing + $closing + $closing))) 'tail: more than the limit is never only quiet'
$script:SynQuietBytes = $keep

# ---------- two copies ----------
function Compare-Text([string]$here, [string]$there, [string]$kind = 'transcript') {
  $zipPath = Join-Path $Work 'c.zip'
  $file = Join-Path $Work 'here.jsonl'
  if (Test-Path -LiteralPath $zipPath) { [System.IO.File]::Delete($zipPath) }
  [System.IO.File]::WriteAllText($file, $here, $utf8)
  $z = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
  try { $st = $z.CreateEntry('e').Open(); $by = $utf8.GetBytes($there); $st.Write($by, 0, $by.Length); $st.Close() } finally { $z.Dispose() }
  $z = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
  try {
    $r = Compare-SynCopies @{ entries = @{ e = $z.GetEntry('e') } } @{ entry = 'e'; kind = $kind } $file
    return ('{0}|{1}|{2}' -f $r.here, $r.there, $r.half)
  } finally { $z.Dispose() }
}
function Is([string]$got, [string]$want, [string]$what) { Check ($got -eq $want) "$what ($got)" }
$base = (Msg 'one') + (Msg 'two')
$m3 = Msg 'three'
$m4 = Msg 'four'
Is (Compare-Text $base ($base + $m3)) '|new|False' 'the other one only added messages'
Is (Compare-Text ($base + $closing) ($base + $opening + $m3)) 'quiet|new|False' 'closed here, went on there: nothing here is new'
Is (Compare-Text ($base + $opening + $m3) ($base + $closing)) 'new|quiet|False' 'the same the other way round: the other one is older'
Is (Compare-Text ($base + $m3) $base) 'new||False' 'an older copy'
Is (Compare-Text ($base + $closing) $base) 'quiet||False' 'the file that was saved here before closing'
Is (Compare-Text ($base + $closing) ($base + $opening)) 'quiet|quiet|False' 'no message on either side'
Is (Compare-Text ($base + $closing + $m3) ($base + $m4)) 'new|new|False' 'a message after the quiet lines: both'
Is (Compare-Text ($base + $waiting) ($base + $m4)) 'new|new|False' 'a message that waits here: both'
Is (Compare-Text ($base + $closing.Substring(0, 50)) ($base + $m4)) 'new|new|False' 'half a line here: both'
Is (Compare-Text ($base + $m3.Substring(0, 30)) ($base + $m3)) '|new|True' 'a line that was cut here and is whole there'
Is (Compare-Text '' ($base)) '|new|False' 'an empty file here'
Is (Compare-Text $closing $base) 'quiet|new|False' 'only quiet lines here'
Is (Compare-Text ($base + $closing) ($base + $m3) 'sidecar') 'new|new|False' 'a file next to a conversation keeps the strict rule'
# The first difference far behind the first block, and inside a very long line.
$far = ''
for ($i = 0; $i -lt 900; $i++) { $far += '{"type":"assistant","uuid":"' + $i + '","message":{"content":"' + ('y' * 200) + '"}}' + "`n" }
Is (Compare-Text ($far + $closing) ($far + $m3)) 'quiet|new|False' 'the difference is in the fourth block'
$huge = '{"type":"user","uuid":"h","message":{"content":"' + ('z' * 300000)
Is (Compare-Text ($far + $huge + 'A"}}' + "`n") ($far + $huge + 'B"}}' + "`n")) 'new|new|False' 'the difference is at the end of a very long line'
foreach ($n in 65535, 65536, 65537, 131072) {
  $exact = '{"uuid":"1","message":"' + ('e' * ($n - 26)) + '"}' + "`n"
  Is (Compare-Text $exact ($exact + $m3)) '|new|False' "a copy of exactly $($exact.Length) bytes, longer there"
  Is (Compare-Text ($exact + $closing) ($exact + $m3)) 'quiet|new|False' "the same, with the lines of closing here"
}

# ---------- after an import, after the package for the server ----------
$file = Join-Path $Work 'after.jsonl'
[System.IO.File]::WriteAllText($file, $base + $closing, $utf8)
$n = $utf8.GetByteCount($base)
Check ((Test-SynQuietFrom $file $n) -and -not (Test-SynQuietFrom $file ($n - 3)) -and -not (Test-SynQuietFrom $file ($n + 3)) -and -not (Test-SynQuietFrom $file 999999)) 'quiet from a byte: only where a line starts'

# ---------- titles ----------
function TitleJson([string]$title, [string]$at, [string]$link) { return , $utf8.GetBytes('{"customTitle":"' + $title + '","by":"host","at":"' + $at + '","onServer":{"session":"' + $link + '","title":"' + $title + '"}}') }
$old = '2027-01-02T12:37:53.088Z'
$new = '2027-01-02T13:00:00.000Z'
Is (Get-SynTitleSide (TitleJson 'a' $old 'x') (TitleJson 'a' $new 'y')) 'same' 'the same title, another Remote Control link'
Is (Get-SynTitleSide (TitleJson 'b' $new 'x') (TitleJson 'a' $old 'x')) 'here' 'renamed here'
Is (Get-SynTitleSide (TitleJson 'a' $old 'x') (TitleJson 'b' $new 'x')) 'there' 'renamed there'
Is (Get-SynTitleSide (TitleJson 'a' 'yesterday' 'x') (TitleJson 'b' $new 'x')) '' 'no time: the files do not say it'
Is (Get-SynTitleSide ($utf8.GetBytes('not json')) (TitleJson 'b' $new 'x')) '' 'a file that cannot be read: the same'

Write-Host ''
Write-Host "test-quiet: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
