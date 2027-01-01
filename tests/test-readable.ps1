# test-readable.ps1 - "Save a readable copy" (app\lib\readable.ps1) and "Possible keys and passwords"
# (app\lib\secrets.ps1) on FAKE conversations under -Work: hostile text, Greek, emoji, broken and huge lines,
# and that no secret value leaves the search. Never touches your real ~/.claude or Downloads.
# ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-readable.ps1

param([string]$Work = (Join-Path $env:TEMP 'synedria-test-readable'))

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
$env:SYNEDRIA_HOME = Join-Path $Work 'home'
$env:SYNEDRIA_PROJECTS_ROOT = Join-Path $Work 'projects'
$env:SYNEDRIA_DESKTOP_DIR = Join-Path $Work 'desktop'
$env:SYNEDRIA_DOWNLOADS_DIR = Join-Path $Work 'Downloads'
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $repo 'app\lib') -Filter '*.ps1' | Sort-Object Name) { . $f.FullName }
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$locales = Join-Path $repo 'locales'

function New-File([string]$p, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
  [System.IO.File]::WriteAllText($p, $text, $utf8)
}
# A line as Claude Code writes it (PowerShell 5.1 escapes < > & and ', Claude Code does not).
function J($o) { return (ConvertTo-Json -InputObject $o -Compress -Depth 8).Replace('\u003c', '<').Replace('\u003e', '>').Replace('\u0026', '&').Replace('\u0027', "'") + "`n" }
function Msg([string]$type, $content, [string]$uuid, [string]$ts, $more) {
  $o = [ordered]@{ type = $type; uuid = $uuid; cwd = $cwd; timestamp = $ts; message = [ordered]@{ role = $type; content = $content } }
  if ($more) { foreach ($k in $more.Keys) { $o[$k] = $more[$k] } }
  return (J $o)
}
function Snap {
  $h = @{}
  foreach ($d in $env:SYNEDRIA_PROJECTS_ROOT, $env:SYNEDRIA_DESKTOP_DIR) {
    foreach ($x in @(Get-ChildItem -LiteralPath $d -Recurse -File -Force)) { $h[$x.FullName] = (Get-FileHash -LiteralPath $x.FullName -Algorithm SHA256).Hash }
  }
  return (($h.Keys | Sort-Object | ForEach-Object { $_ + '=' + $h[$_] }) -join "`n")
}

$cwd = Join-Path $Work 'code\demo'
New-Item -ItemType Directory -Force -Path $cwd | Out-Null
$folder = Get-ClaudeFolderName $cwd
$proj = Join-Path $env:SYNEDRIA_PROJECTS_ROOT $folder
$id = 'dddddddd-0000-4000-8000-000000000001'
$prior = 'dddddddd-0000-4000-8000-000000000009'
$greek = -join [char[]](0x0394, 0x03bf, 0x03ba, 0x03b9, 0x03bc, 0x03ae)
$rocket = [char]::ConvertFromUtf32(0x1F680)
$u2028 = [string][char]0x2028
$title = "$rocket $greek </title><script>alert(0)</script>"
$hostile = '<script>alert(1)</script></div></main><img src=x onerror=alert(2)> <a href="javascript:alert(3)">x</a> </style> http://example.invalid/a?b=1&c=2 ' + $greek + $u2028 + 'after'

$old = Msg 'user' 'the older part' 'u0' '2026-11-30T09:00:00.000Z' $null
$main = (Msg 'user' $hostile 'u1' '2026-12-01T10:00:00.000Z' $null) +
  (Msg 'user' 'the older part' 'u0' '2026-11-30T09:00:00.000Z' $null) +
  (Msg 'user' 'HIDDEN-META' 'u2' '2026-12-01T10:00:01.000Z' @{ isMeta = $true }) +
  (Msg 'user' '<system-reminder>HIDDEN-REMINDER</system-reminder>' 'u3' '2026-12-01T10:00:02.000Z' $null) +
  (Msg 'user' '<command-name>/x</command-name><command-args>HIDDEN-COMMAND</command-args>' 'u4' '2026-12-01T10:00:03.000Z' $null) +
  (Msg 'user' 'HIDDEN-SUMMARY' 'u5' '2026-12-01T10:00:04.000Z' @{ isCompactSummary = $true }) +
  (Msg 'assistant' @([ordered]@{ type = 'thinking'; thinking = 'HIDDEN-THINKING' }) 'a1' '2026-12-01T10:01:00.000Z' $null) +
  (Msg 'assistant' @([ordered]@{ type = 'text'; text = 'Claude answers <b>here</b>' }, [ordered]@{ type = 'tool_use'; id = 't1'; name = 'Bash'; input = [ordered]@{ description = 'List <files>'; command = 'dir' } }) 'a2' '2026-12-01T10:01:01.000Z' $null) +
  (Msg 'user' @([ordered]@{ type = 'tool_result'; tool_use_id = 't1'; content = 'HIDDEN-OUTPUT' }) 'u6' '2026-12-01T10:01:02.000Z' $null) +
  (Msg 'assistant' @([ordered]@{ type = 'text'; text = 'HIDDEN-SIDE' }) 'a3' '2026-12-01T10:01:03.000Z' @{ isSidechain = $true }) +
  "{`"type`":`"user`",`"broken`n" +
  "not json at all`n" +
  (Msg 'user' '<what> does this mean?' 'u7' '2026-12-01T10:02:00.000Z' $null)
New-File (Join-Path $proj "$id.jsonl") $main
New-File (Join-Path $proj "$prior.jsonl") $old
$desk = Join-Path $env:SYNEDRIA_DESKTOP_DIR 'claude-code-sessions\11111111-aaaa-4aaa-8aaa-111111111111\22222222-bbbb-4bbb-8bbb-222222222222'
New-File (Join-Path $desk 'local_eeeeeeee-0000-4000-8000-000000000001.json') (J ([ordered]@{ sessionId = 'local_eeeeeeee-0000-4000-8000-000000000001'; cliSessionId = $id; cwd = $cwd; originCwd = $cwd; lastActivityAt = 1796119500000; isArchived = $false; title = $title; priorCliSessionIds = @($prior) }))
New-Item -ItemType Directory -Force -Path $env:SYNEDRIA_DOWNLOADS_DIR | Out-Null
$before = Snap

Write-Host 'Readable copy:'
$r = Save-SynReadableFile $folder $id 'en' $locales
Check ($r.ok -and (Test-Path -LiteralPath $r.path) -and $r.file -like 'Synedria - *.html') "one HTML file in Downloads ($($r.message.key) $($r.message.vars.error))"
$page = [System.IO.File]::ReadAllText($r.path, [System.Text.Encoding]::UTF8)
$tags = @([regex]::Matches($page, '<(/?)([a-zA-Z!][a-zA-Z0-9]*)') | ForEach-Object { $_.Groups[2].Value.ToLower() } | Sort-Object -Unique)
$allowed = 'html head meta title style body main h1 h2 dl dt dd p section time div details summary !doctype'.Split(' ')
$extra = @($tags | Where-Object { $allowed -notcontains $_ })
Check ($extra.Count -eq 0) "only the tags of Synedria are in the page ($($extra -join ', '))"
Check ($page -notmatch '<script' -and $page -notmatch '<img' -and $page -notmatch '<a ' -and $page -notmatch '<[^>]*\s(on\w+|href|src)\s*=') 'no script, no picture, no link, no event handler'
Check ($page.Contains('&lt;script&gt;alert(1)&lt;/script&gt;&lt;/div&gt;&lt;/main&gt;&lt;img src=x onerror=alert(2)&gt;') -and $page.Contains('&lt;/style&gt;')) 'the hostile text is there, encoded'
Check ($page.Contains("default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'")) 'a Content Security Policy'
Check ($page.Contains($greek) -and $page.Contains('&lt;/title&gt;&lt;script&gt;alert(0)') -and ($page.Contains($rocket) -or $page.Contains('&#128640;')) -and $r.file.Contains($greek)) 'title with an emoji and Greek, also in the file name'
Check ($page.Contains('after') -and $page.Contains('http://example.invalid/a?b=1&amp;c=2')) 'U+2028 cuts nothing, a web address is text'
Check ($page -notmatch 'HIDDEN-') 'no meta line, reminder, command, summary, thinking, tool output or side conversation'
Check ($page.Contains('&lt;what&gt; does this mean?')) 'a message of the person that starts with < stays'
Check ($page.Contains('<details><summary>Tool: Bash</summary>') -and $page.Contains('List &lt;files&gt;')) 'a tool call is one folded line'
Check (([regex]::Matches($page, 'the older part')).Count -eq 1 -and $page.IndexOf('the older part') -lt $page.IndexOf('alert(1)')) 'the older part comes first, a repeated line once'
Check ($r.skipped -eq 2 -and $page.Contains('not in this copy: 2')) "broken lines are counted ($($r.skipped))"
Check ($page.Contains('cannot open it in Claude') -and $page.Contains('Save to a file') -and $page -notmatch '\{\w+\}') 'the page says that it is for reading, every {place} is filled'
Check ($page.Contains('demo') -and $page.Contains('2026-11-30')) 'project and dates'
$hash = (Get-FileHash -LiteralPath $r.path).Hash
$r2 = Save-SynReadableFile $folder $id 'el' $locales
Check ($r2.ok -and $r2.path -ne $r.path -and $r2.file.EndsWith(' (2).html') -and (Get-FileHash -LiteralPath $r.path).Hash -eq $hash) 'a second copy gets a new name, the first file is not replaced'
Check ([System.IO.File]::ReadAllText($r2.path, [System.Text.Encoding]::UTF8).Contains('<html lang="el">')) 'Greek page'
$script:SynReadableLimits.line = 150
$r3 = Save-SynReadableFile $folder $id 'en' $locales
Check ($r3.ok -and [System.IO.File]::ReadAllText($r3.path).Contains('too long')) 'a very long line is left out and counted'
$script:SynReadableLimits.line = 20000000
$script:SynReadableLimits.bytes = 100
$r4 = Save-SynReadableFile $folder $id 'en' $locales
Check (-not $r4.ok -and $r4.message.key -eq 'file.readable.tooLarge') 'over the size limit: a clear message'
$script:SynReadableLimits.bytes = 512MB
$r5 = Save-SynReadableFile $folder 'dddddddd-0000-4000-8000-0000000000ff' 'en' $locales
$r6 = Save-SynReadableFile '..' $id 'en' $locales
Check (-not $r5.ok -and -not $r6.ok -and $r5.message.key -eq 'transfer.err.noSession') 'a conversation that is not here, a bad folder name'
Check ((Snap) -ceq $before) 'the conversations and the records are as before'
Check (@(Get-ChildItem -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'tmp') -Force -ErrorAction SilentlyContinue).Count -eq 0) 'no temporary file left'

# A message with a pasted screenshot, and two messages of the same person some minutes apart.
$shot = 'dddddddd-0000-4000-8000-000000000003'
New-File (Join-Path $proj "$shot.jsonl") (('{"type":"user","uuid":"s1","cwd":"' + $cwd.Replace('\', '\\') + '","timestamp":"2026-12-01T10:00:00.000Z","message":{"role":"user","content":[{"type":"text","text":"look at this screen"},{"type":"image","source":{"type":"base64","media_type":"image/png","data":"' + ('QUJD' * 750000) + '"}}]}}' + "`n") +
  (Msg 'user' 'and one more thing' 's2' '2026-12-01T10:07:00.000Z' $null))
$p = Save-SynReadableFile $folder $shot 'en' $locales
$h = [System.IO.File]::ReadAllText($p.path, [System.Text.Encoding]::UTF8)
Check ($p.ok -and $p.skipped -eq 0 -and $h.Contains('look at this screen') -and $h.Contains('(image)') -and $h.Length -lt 100000) "a message with a large screenshot: its text and (image) ($($p.skipped) left out)"
Check ($h.Contains('<time>' + (Format-SynReadableTime '2026-12-01T10:00:00.000Z') + '</time>') -and $h.Contains('<time>' + (Format-SynReadableTime '2026-12-01T10:07:00.000Z') + '</time>')) 'every message has its time'
$before = Snap

Write-Host ''
Write-Host 'Keys and passwords:'
# Fake values, put together here so that no scanner of the repository sees a key.
$a40 = 'Ab1' * 14
$keys = [ordered]@{
  privatekey = ('-----BEGIN RSA PRIVATE' + " KEY-----`nMIIEowIBAAKCAQEA" + $a40)
  aws        = ('AK' + 'IA' + 'Q7RST2UVW3XYZ4AB')
  github     = ('gh' + 'p_' + $a40.Substring(0, 36))
  anthropic  = ('sk-' + 'ant-api03-' + $a40)
  openai     = ('sk-' + 'proj-' + $a40)
  google     = ('AI' + 'za' + $a40.Substring(0, 35))
  slack      = ('xox' + 'b-1234567890-' + $a40.Substring(0, 20))
  stripe     = ('sk_' + 'live_' + $a40.Substring(0, 30))
  jwt        = ('ey' + 'J' + 'hbGciOiJIUzI1NiJ9.ey' + 'JzdWIiOiIxMjM0NSJ9.' + $a40)
  assignment = 'Zq9!pass-Word77'
}
$sid = 'ffffffff-0000-4000-8000-000000000001'
$text = (Msg 'user' ("one:`n" + $keys.aws + "`n" + $keys.github + "`ttab " + $keys.anthropic) 'k1' '2026-12-01T10:00:00.000Z' $null) +
  (Msg 'user' ('{"password": "' + $keys.assignment + '"} and again ' + $keys.aws) 'k2' '2026-12-01T10:00:01.000Z' $null) +
  (Msg 'assistant' @([ordered]@{ type = 'tool_use'; id = 't'; name = 'Bash'; input = [ordered]@{ command = ('export KEY=' + $keys.openai + ' ' + $keys.google) } }) 'k3' '2026-12-01T10:00:02.000Z' $null) +
  (Msg 'user' @([ordered]@{ type = 'tool_result'; tool_use_id = 't'; content = ($keys.privatekey + "`n" + $keys.slack) }) 'k4' '2026-12-01T10:00:03.000Z' $null) +
  '{"type":"user","broken ' + $keys.stripe + "`n"
New-File (Join-Path $proj "$sid.jsonl") $text
New-File (Join-Path $proj "$sid\tool-results\out.txt") ('token in a side file: ' + $keys.jwt)
$clean = 'ffffffff-0000-4000-8000-000000000002'
New-File (Join-Path $proj "$clean.jsonl") ((Msg 'user' 'password=changeme1234 api_key=process.env.KEY2 token: $TOKEN_1 password: string; secret=your-secret-1 PWD=/home/u2 api_key=sk-xxxxxxxxxxxx1 client_secret=<paste-1-here>' 'c1' '2026-12-01T10:00:00.000Z' $null))
$before = Snap
function Pick([string]$i) { return [pscustomobject]@{ project = $folder; id = $i } }
function Test-NoValue([string]$where) {
  foreach ($v in $keys.Values) {
    foreach ($line in $v.Split("`n")) {
      # Also not a part of it.
      for ($i = 0; $i + 10 -le $line.Length; $i += 5) { $p = $line.Substring($i, 10); if ($p -notmatch 'PRIVATE|BEGIN|-----' -and $where.Contains($p)) { return $false } }
    }
  }
  return $true
}
function Get-Logs { return ((Get-ChildItem -LiteralPath (Join-Path $env:SYNEDRIA_HOME 'logs') -File | ForEach-Object { [System.IO.File]::ReadAllText($_.FullName) }) -join "`n") }
$s = Find-SynSecrets @(Pick $sid)
$got = @{}
foreach ($x in $s.found) { $got[$x.kind] = $x.n }
foreach ($k in $keys.Keys) { Check ($got[$k] -eq 1) "found, counted once: $k ($($got[$k]))" }
Check ($s.ok -and $s.complete) 'everything was checked'
Check (Test-NoValue (ConvertTo-SynJson $s -Compress)) 'no value and no part of it in the answer'
$rr = Save-SynReadableFile $folder $sid 'en' $locales
Check ($rr.ok -and $rr.skipped -eq 1 -and (Test-NoValue (ConvertTo-SynJson $rr -Compress))) 'a broken line with a key: no value in the answer of the readable copy'
$sv = Save-SynSessionsFile @(Pick $sid)
Check ($sv.ok -and (Test-NoValue (ConvertTo-SynJson $sv -Compress))) "Save to a file: the title holds a key, the file name does not ($($sv.file.Length))"
Check (Test-NoValue (Get-Logs)) 'no value in the logs'
$c = Find-SynSecrets @(Pick $clean)
Check ($c.ok -and $c.complete -and @($c.found).Count -eq 0) "placeholders, variables and paths are not counted ($(@($c.found | ForEach-Object { $_.kind + ':' + $_.n }) -join ' '))"
# Small blocks: every key stands across a border somewhere.
$script:SynSecretLimits.block = 700
$script:SynSecretLimits.overlap = 300
$b = Find-SynSecrets @(Pick $sid)
Check ((@($b.found | ForEach-Object { $_.kind + ':' + $_.n }) -join ' ') -eq (@($s.found | ForEach-Object { $_.kind + ':' + $_.n }) -join ' ')) "the same counts when the file is read in small parts ($(@($b.found | ForEach-Object { $_.kind + ':' + $_.n }) -join ' '))"
$script:SynSecretLimits.block = 1048576
$script:SynSecretLimits.overlap = 8192
$script:SynSecretLimits.seconds = 0
$t = Find-SynSecrets @(Pick $sid)
Check ($t.ok -and -not $t.complete) 'no time left: says that it did not check the rest'
$script:SynSecretLimits.seconds = 20
$u = Find-SynSecrets @((Pick $sid), (Pick 'ffffffff-0000-4000-8000-0000000000ff'))
Check ($u.ok -and -not $u.complete) 'a conversation that cannot be read: not complete'
Check ((Snap) -ceq $before) 'the search changed nothing'

# More formats, and what looks like them but is not a secret. Put together here, as above.
$v40 = 'wJalr7UtnFEMI/K7MDENG/bPxRfiCY' + 'Q4kTz9LmNp'
$more = [ordered]@{
  aws    = ('AWS_SECRET_' + 'ACCESS_KEY=' + $v40)
  enc    = ('DATA_ENCRYPTION_' + 'KEY=' + $a40)
  priv   = ('WALLET_PRIVATE_' + 'KEY="' + $a40 + 'q"')
  access = ('MINIO_ACCESS_' + 'KEY=' + $a40 + 'z')
  paren  = ('pass' + 'word=(Q7!zz)Kite9vb')
  dollar = ('pass' + 'word=$Pa55!word#z')
  bearer = ('Authorization: ' + 'Bearer tok_' + $a40)
  url    = ('postgres://admin:' + 'S3cr3t-Pa55@db.example.invalid:5432/x')
  redis  = ('redis://:' + 'hunter2hunter@10.0.0.1:6379')
  supa   = ('sb_' + 'secret_' + $a40)
}
$want = @{ assignment = 6; bearer = 1; url = 2; supabase = 1 }
$mid = 'ffffffff-0000-4000-8000-000000000005'
New-File (Join-Path $proj "$mid.jsonl") (Msg 'user' (@($more.Values) -join "`n") 'm1' '2026-12-01T10:00:00.000Z' $null)
$m = Find-SynSecrets @(Pick $mid)
$got = @{}
foreach ($x in $m.found) { $got[$x.kind] = $x.n }
Check (@($m.found).Count -eq $want.Count -and @($want.Keys | Where-Object { $got[$_] -ne $want[$_] }).Count -eq 0) "other formats: $(@($m.found | ForEach-Object { $_.kind + ':' + $_.n }) -join ' ')"
$flat = ConvertTo-SynJson $m -Compress
Check (-not ($flat.Contains('S3cr3t') -or $flat.Contains('hunter2') -or $flat.Contains('Kite9') -or $flat.Contains('Pa55') -or $flat.Contains($a40.Substring(0, 10)))) 'no value of them in the answer'
foreach ($k in $more.Keys) { Check (Test-SynHasSecret ('fix ' + $more[$k])) "a title with it never becomes a file name: $k" }
$not = @('password=$env:DBPASS1', 'password=${DB_PASS1}', 'password=$(cat /run/secret1)', 'password=$DB_PASSWORD1', 'password=$config.password2', 'password=(process.env.PASS1)',
  'password=(Get-Secret1 x)', 'password=process.env.PASS1', 'password=getpass(1)abc2', 'Authorization: Bearer $TOKEN_1', 'Authorization: Bearer ${API_TOKEN1}', 'Authorization: Bearer <your-token-here-1>',
  'postgres://user:password@localhost/db', 'postgres://user:${DB_PASS}@host/db', 'postgres://user:$PASS@host', 'postgres://user:<password>@host', 'https://example.invalid:8080/a@b', 'git@github.com:org/repo.git',
  'AWS_SECRET_ACCESS_KEY=$AWS_KEY1', 'PRIVATE_KEY=/home/u2/id_rsa1', 'PRIVATE_KEY=certs/server1.pem', 'ENCRYPTION_KEY=process.env.ENC_KEY1', 'sb_secret_xxxxxxxxxxxxxxxxxxxx', 'the sort_key=name and primary_key: id')
$fp = 'ffffffff-0000-4000-8000-000000000006'
New-File (Join-Path $proj "$fp.jsonl") (Msg 'user' ($not -join "`n") 'n1' '2026-12-01T10:00:00.000Z' $null)
$f = Find-SynSecrets @(Pick $fp)
Check (@($f.found).Count -eq 0) "no false alarm ($(@($f.found | ForEach-Object { $_.kind + ':' + $_.n }) -join ' '))"
$wrong = @($not | Where-Object { Test-SynHasSecret $_ })
Check ($wrong.Count -eq 0) "none of them takes the title out of a file name ($($wrong -join ' | '))"
# A title with a password in a web address: not in the file name, not in the log.
$tid = 'ffffffff-0000-4000-8000-000000000007'
New-File (Join-Path $proj "$tid.jsonl") (Msg 'user' $more.url 't1' '2026-12-01T10:00:00.000Z' $null)
$a = Save-SynSessionsFile @(Pick $tid)
$h = Save-SynReadableFile $folder $tid 'en' $locales
Check ($a.ok -and $h.ok -and -not ($a.file + $h.file).Contains('S3cr3t') -and -not (Get-Logs).Contains('S3cr3t')) "a title with a password: not in the file names, not in actions.log"

# Text that makes a careless regular expression run for minutes.
$bad = 'ffffffff-0000-4000-8000-000000000003'
New-File (Join-Path $proj "$bad.jsonl") (Msg 'user' (('-----BEGIN ' + ('A ' * 200000)) + ('eyJ' + ('a' * 1000000)) + (' password=' * 50000) + (' sk-' * 100000) + (' a://b:' * 100000) + (' Authorization: Bearer ' * 30000)) 'r1' '2026-12-01T10:00:00.000Z' $null)
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$v = Find-SynSecrets @(Pick $bad)
Check ($v.ok -and $sw.Elapsed.TotalSeconds -lt 30) "hostile text: $([math]::Round($sw.Elapsed.TotalSeconds, 1)) s"

Write-Host ''
Write-Host 'A large conversation:'
$big = 'ffffffff-0000-4000-8000-000000000004'
$w = New-Object System.IO.StreamWriter((Join-Path $proj "$big.jsonl"), $false, $utf8)
try {
  $output = Msg 'user' @([ordered]@{ type = 'tool_result'; tool_use_id = 't'; content = ('output line ' * 85000) }) 'o' '2026-12-01T10:00:00.000Z' $null
  $talk = ('a sentence of the conversation. ' * 100)
  for ($i = 0; $i -lt 100; $i++) {
    $w.Write($output)
    for ($j = 0; $j -lt 30; $j++) { $w.Write('{"type":"assistant","uuid":"b' + $i + '-' + $j + '","cwd":"' + $cwd.Replace('\', '\\') + '","timestamp":"2026-12-01T10:00:00.000Z","message":{"role":"assistant","content":[{"type":"text","text":"' + $talk + '"}]}}' + "`n") }
  }
} finally { $w.Close() }
$mb = [math]::Round((Get-Item -LiteralPath (Join-Path $proj "$big.jsonl")).Length / 1MB)
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$x = Save-SynReadableFile $folder $big 'en' $locales
$t1 = [math]::Round($sw.Elapsed.TotalSeconds, 1)
Check ($x.ok -and $t1 -lt 180) "readable copy of $mb MB: $t1 s"
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$y = Find-SynSecrets @(Pick $big)
$t2 = [math]::Round($sw.Elapsed.TotalSeconds, 1)
Check ($y.ok -and $t2 -lt 30) "search in $mb MB: $t2 s, complete: $($y.complete)"

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
