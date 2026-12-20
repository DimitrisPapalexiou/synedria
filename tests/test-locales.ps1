# test-locales.ps1 - every locale has the same keys as en.json, valid JSON, no em dash,
# same {placeholders}, and every key used in app.js exists in en.json.
# ASCII only. Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-locales.ps1

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$script:fail = 0
$script:pass = 0
function Check([bool]$cond, [string]$what) {
  if ($cond) { $script:pass++; Write-Host "  PASS  $what" -ForegroundColor Green }
  else { $script:fail++; Write-Host "  FAIL  $what" -ForegroundColor Red }
}
function Read-Locale([string]$lang) {
  return (ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText((Join-Path $repo "locales\$lang.json"), [System.Text.Encoding]::UTF8)))
}
function Get-Placeholders($v) {
  $s = (@($v) -join "`n")
  return (@([regex]::Matches($s, '\{(\w+)\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique) -join ',')
}

$en = Read-Locale 'en'
$enKeys = @($en.PSObject.Properties | ForEach-Object { $_.Name })
$emDash = [string][char]0x2014
# Every file in locales/ is a language (a new language needs no change here).
$codes = @(Get-ChildItem -LiteralPath (Join-Path $repo 'locales') -Filter '*.json' -File | ForEach-Object { $_.BaseName } | Sort-Object)
foreach ($lang in @($codes | Where-Object { $_ -ne 'en' })) {
  $o = Read-Locale $lang
  Check ([string]$o.'meta.language' -ne '') "$lang has meta.language (the name of the language in that language)"
  $keys = @($o.PSObject.Properties | ForEach-Object { $_.Name } | Where-Object { $_ -ne 'meta.machineTranslated' })
  $missing = @($enKeys | Where-Object { $keys -notcontains $_ })
  $extra = @($keys | Where-Object { $enKeys -notcontains $_ })
  Check ($missing.Count -eq 0) "$lang has every key of en ($($missing -join ', '))"
  Check ($extra.Count -eq 0) "$lang has no extra keys ($($extra -join ', '))"
  $bad = @()
  foreach ($k in $enKeys) {
    if ($keys -notcontains $k) { continue }
    if ((Get-Placeholders $en.$k) -ne (Get-Placeholders $o.$k)) { $bad += $k }
  }
  Check ($bad.Count -eq 0) "$lang keeps the same {placeholders} ($($bad -join ', '))"
}
foreach ($lang in $codes) {
  $raw = [System.IO.File]::ReadAllText((Join-Path $repo "locales\$lang.json"), [System.Text.Encoding]::UTF8)
  Check (-not $raw.Contains($emDash)) "$lang has no em dash"
}
$el = [System.IO.File]::ReadAllText((Join-Path $repo 'locales\el.json'), [System.Text.Encoding]::UTF8)
# Hedging words the owner does not want: "mallon", "isos", "mporei" (Greek), and "chreiazetai".
$hedges = @(
  (-join [char[]](0x03bc, 0x03ac, 0x03bb, 0x03bb, 0x03bf, 0x03bd)),
  (-join [char[]](0x03af, 0x03c3, 0x03c9, 0x03c2)),
  (-join [char[]](0x03bc, 0x03c0, 0x03bf, 0x03c1, 0x03b5, 0x03af, 0x0020)),
  (-join [char[]](0x03c7, 0x03c1, 0x03b5, 0x03b9, 0x03ac, 0x03b6, 0x03b5, 0x03c4, 0x03b1, 0x03b9))
)
foreach ($h in $hedges) { Check (-not $el.ToLower().Contains($h)) 'el.json has no hedging word' }

# Keys used in app.js and index.html must exist in en.json.
$js = [System.IO.File]::ReadAllText((Join-Path $repo 'app\web\app.js'))
$html = [System.IO.File]::ReadAllText((Join-Path $repo 'app\web\index.html'))
$used = @()
$used += @([regex]::Matches($js, "\b(?:t|th|tl)\('([a-zA-Z0-9_]+\.[a-zA-Z0-9_.]*[a-zA-Z0-9_])'\s*[,)]") | ForEach-Object { $_.Groups[1].Value })
$used += @([regex]::Matches($html, 'data-i18n="([a-zA-Z0-9_.]+)"') | ForEach-Object { $_.Groups[1].Value })
$used = @($used | Sort-Object -Unique)
$notFound = @($used | Where-Object { $enKeys -notcontains $_ })
Check ($notFound.Count -eq 0) "every literal key used in app.js/index.html is in en.json ($($notFound -join ', '))"
Write-Host ("  ({0} literal keys checked; keys built at run time, like status.lid.N, are not)" -f $used.Count)

Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:pass, $script:fail) -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
exit 0
