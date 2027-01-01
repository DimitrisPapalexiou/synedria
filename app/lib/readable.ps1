# readable.ps1 - "Save a readable copy": ONE conversation as one HTML page in Downloads, for reading.
# The conversation is only read. The text of a conversation is not trusted: every piece of it is HTML
# encoded, the page has no script and no link, and a Content Security Policy forbids any request.
# ASCII only. Target: Windows PowerShell 5.1.

$script:SynReadableLimits = @{
  bytes   = 512MB       # all transcripts of the conversation
  line    = 20000000    # characters of one line
  seconds = 240
}

function ConvertTo-SynHtml([string]$s) {
  # Control characters, and the characters that change the direction of the text (they can hide what is written).
  $s = [regex]::Replace($s, '[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u202a-\u202e\u2066-\u2069]', '')
  return [System.Net.WebUtility]::HtmlEncode($s)
}

# The texts of the page in the language of the caller; English where a text is missing.
function Get-SynReadableTexts([string]$Lang, [string]$LocalesDir) {
  $t = @{}
  $codes = @('en')
  if ((Test-SynLanguageCode $Lang) -and $Lang -ne 'en') { $codes += $Lang }
  foreach ($c in $codes) {
    $o = $null
    try { $o = Read-SynJson (Join-Path $LocalesDir ($c + '.json')) } catch { }
    if ($o) { foreach ($p in $o.PSObject.Properties) { if ($p.Value -is [string]) { $t[$p.Name] = $p.Value } } }
  }
  return $t
}

# What Claude Code adds to a message of the person. Only these known blocks go away: a message that starts
# with "<" for another reason stays.
function Remove-SynMetaText([string]$s) {
  while ($true) {
    $a = $s.IndexOf('<system-reminder>', [System.StringComparison]::Ordinal)
    if ($a -lt 0) { break }
    $b = $s.IndexOf('</system-reminder>', $a, [System.StringComparison]::Ordinal)
    if ($b -lt 0) { break }
    $s = $s.Remove($a, $b + 18 - $a)
  }
  $s = $s.Trim()
  while ($s -cmatch '^<(command-name|command-message|command-args|local-command-caveat|local-command-stdout|local-command-stderr|task-notification|bash-input|bash-stdout|bash-stderr|ide_opened_file|ide_selection)>') {
    $end = '</' + $Matches[1] + '>'
    $b = $s.IndexOf($end, [System.StringComparison]::Ordinal)
    if ($b -lt 0) { break }
    $s = $s.Substring($b + $end.Length).Trim()
  }
  if ($s.StartsWith('[Request interrupted', [System.StringComparison]::Ordinal)) { return '' }
  return $s
}

function Get-SynToolDetail($toolInput) {
  if ($null -eq $toolInput) { return '' }
  foreach ($k in 'description', 'file_path', 'path', 'command', 'pattern', 'url', 'query', 'prompt') {
    $v = Get-SynProp $toolInput $k ''
    if ($v -is [string] -and $v.Trim()) { return (Get-SynShort $v 200) }
  }
  return ''
}

function Format-SynReadableTime($iso) {
  $d = [DateTimeOffset]::MinValue
  if ($iso -is [datetime]) { return $iso.ToLocalTime().ToString('yyyy-MM-dd HH:mm', $script:Inv) }
  if (-not [DateTimeOffset]::TryParse([string]$iso, $script:Inv, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$d)) { return '' }
  return $d.ToLocalTime().ToString('yyyy-MM-dd HH:mm', $script:Inv)
}

# The first time stamp of a transcript: older parts of a conversation come first.
function Get-SynFirstStamp([string]$path) {
  $sr = New-Object System.IO.StreamReader((Open-SynSharedRead $path), [System.Text.Encoding]::UTF8)
  try {
    for ($i = 0; $i -lt 50; $i++) {
      $line = $sr.ReadLine()
      if ($null -eq $line) { break }
      $m = $script:RxTs.Match($line)
      if ($m.Success) { return $m.Groups[1].Value }
    }
  } finally { $sr.Close() }
  return ''
}

# Reads one transcript line by line and writes the messages to $out. $st: what is known over all parts.
function Add-SynReadablePart([string]$path, $out, $st, $tx) {
  $sr = New-Object System.IO.StreamReader((Open-SynSharedRead $path), [System.Text.Encoding]::UTF8, $true, 65536)
  try {
    while ($null -ne ($line = $sr.ReadLine())) {
      if ($st.watch.Elapsed.TotalSeconds -gt $script:SynReadableLimits.seconds) { throw 'synedria-too-large' }
      if ($line.Length -gt $script:SynReadableLimits.line) { $st.long++; continue }
      if (-not $line.Trim()) { continue }
      $whole = $line.StartsWith('{') -and $line.TrimEnd().EndsWith('}')
      if (-not $whole) { $st.bad++; continue }
      # Only lines of a person or of Claude are parsed: parsing every line of a large file takes minutes.
      if (-not ($line.Contains('"type":"user"') -or $line.Contains('"type":"assistant"'))) { continue }
      if ($line.Contains('"type":"tool_result"') -and -not $line.Contains('"type":"text"')) { continue }
      $o = $null
      # The picture of a screenshot is not shown: without its data the line is small and quick to parse.
      if ($line.Length -gt 1000000) { $line = [regex]::Replace($line, '"data":"[A-Za-z0-9+/=]{1000,}"', '"data":""') }
      # The message of a parse error holds the text of the line: it is never written or answered.
      try { $o = ConvertFrom-Json -InputObject $line } catch { if ($line.Length -gt 2000000) { $st.long++ } else { $st.bad++ }; continue }
      $type = [string](Get-SynProp $o 'type' '')
      if ($type -ne 'user' -and $type -ne 'assistant') { continue }
      if ((Get-SynProp $o 'isMeta' $false) -or (Get-SynProp $o 'isSidechain' $false) -or (Get-SynProp $o 'isCompactSummary' $false) -or (Get-SynProp $o 'isVisibleInTranscriptOnly' $false)) { continue }
      $uuid = [string](Get-SynProp $o 'uuid' '')
      if ($uuid) { if ($st.seen.ContainsKey($uuid)) { continue }; $st.seen[$uuid] = 1 }
      $msg = Get-SynProp $o 'message' $null
      if ($null -eq $msg) { continue }
      $content = Get-SynProp $msg 'content' $null
      if ($null -eq $content) { continue }
      $parts = New-Object System.Collections.Generic.List[string]
      if ($content -is [string]) { $blocks = @([pscustomobject]@{ type = 'text'; text = $content }) } else { $blocks = @($content) }
      foreach ($b in $blocks) {
        $kind = [string](Get-SynProp $b 'type' '')
        if ($kind -eq 'text') {
          $text = [string](Get-SynProp $b 'text' '')
          if ($type -eq 'user') { $text = Remove-SynMetaText $text }
          if ($text.Trim()) { $parts.Add('<div class="text">' + (ConvertTo-SynHtml $text) + '</div>') }
        } elseif ($kind -eq 'tool_use') {
          $name = [string]$tx['file.readable.tool']
          $name = $name.Replace('{name}', (Get-SynShort ([string](Get-SynProp $b 'name' '')) 80))
          $parts.Add('<details><summary>' + (ConvertTo-SynHtml $name) + '</summary><div class="text">' + (ConvertTo-SynHtml (Get-SynToolDetail (Get-SynProp $b 'input' $null))) + '</div></details>')
        } elseif ($kind -eq 'image') {
          $parts.Add('<div class="muted">' + (ConvertTo-SynHtml ([string]$tx['file.readable.image'])) + '</div>')
        }
      }
      if ($parts.Count -eq 0) { continue }
      $time = Format-SynReadableTime (Get-SynProp $o 'timestamp' '')
      if ($time) { if (-not $st.first) { $st.first = $time }; $st.last = $time }
      if ($st.who -ne $type) {
        $who = [string]$tx['file.readable.claude']
        if ($type -eq 'user') { $who = [string]$tx['file.readable.person'] }
        if ($st.who) { $out.Write("</section>`n") }
        $out.Write('<section class="' + $type + '"><h2>' + (ConvertTo-SynHtml $who) + ' <time>' + $time + "</time></h2>`n")
        $st.who = $type
      } elseif ($time -ne $st.time) { $out.Write("<time>$time</time>`n") }
      $st.time = $time
      foreach ($p in $parts) { $out.Write($p + "`n") }
      $st.messages++
    }
  } finally { $sr.Close() }
}

$script:SynReadableCss = @'
:root{color-scheme:light dark;--bg:#fff;--fg:#1a1a1a;--mu:#5f6368;--user:#eef3fb;--line:#d8dce0}
@media (prefers-color-scheme:dark){:root{--bg:#16181b;--fg:#e8e8e8;--mu:#a0a5ab;--user:#222b38;--line:#363a40}}
body{margin:0;background:var(--bg);color:var(--fg);font:15px/1.55 "Segoe UI",system-ui,sans-serif}
main{max-width:820px;margin:0 auto;padding:24px 16px 64px}
h1{font-size:22px;margin:0 0 4px;overflow-wrap:anywhere}
h2{font-size:13px;margin:0 0 6px}
time,.muted,dl,summary{color:var(--mu)}
time{font-weight:400;margin-left:8px}
section>time{display:block;margin:10px 0 2px;font-size:12px}
dl{display:grid;grid-template-columns:auto 1fr;gap:2px 12px;margin:0 0 12px}
dd{margin:0;overflow-wrap:anywhere}
.note{border:1px solid var(--line);border-radius:6px;padding:10px 12px}
section{margin:18px 0;padding:10px 12px;border-radius:6px}
section.user{background:var(--user)}
.text{white-space:pre-wrap;overflow-wrap:anywhere;margin:0 0 8px}
details{margin:2px 0;font-size:13px}
@media print{:root{--bg:#fff;--fg:#000;--mu:#444;--user:#f2f2f2;--line:#999}main{max-width:none;padding:0}h2{break-after:avoid}}
'@

# The answer of /api/file/readable.
function Save-SynReadableFile([string]$Project, [string]$Id, [string]$Lang, [string]$LocalesDir) {
  $r = [ordered]@{ ok = $false; message = $null; skipped = 0 }
  $dir = Join-Path (Get-SynSubDir 'tmp') ('save-' + (New-SynTempId))
  try {
    $tx = Get-SynReadableTexts $Lang $LocalesDir
    $index = Get-SynDesktopRecordIndex
    $source = Get-SynSessionSource $Project $Id $index
    if ($source -and $source.mainId -ne $Id) {
      $main = Get-SynSessionSource $Project $source.mainId $index
      if ($main) { $source = $main }
    }
    if (-not $source) { $r.message = @{ key = 'transfer.err.noSession' }; return $r }
    $files = @($source.todo | Where-Object { $_.kind -eq 'transcript' })
    $total = [int64]0
    foreach ($f in $files) { $total += (New-Object System.IO.FileInfo($f.src)).Length }
    $mb = [int]($script:SynReadableLimits.bytes / 1MB)
    if ($total -gt $script:SynReadableLimits.bytes) { $r.message = @{ key = 'file.readable.tooLarge'; vars = @{ mb = $mb } }; return $r }
    if (-not (Test-SynFreeSpace $dir (2 * $total))) { $r.message = @{ key = 'file.err.noSpace' }; return $r }
    Initialize-SynDir $dir | Out-Null

    # The messages go to a temporary file first: the top of the page needs what is known only at the end.
    $st = @{ seen = @{}; who = ''; time = ''; first = ''; last = ''; bad = 0; long = 0; messages = 0; watch = [System.Diagnostics.Stopwatch]::StartNew() }
    $bodyPath = Join-Path $dir 'body.tmp'
    $out = New-Object System.IO.StreamWriter($bodyPath, $false, $script:Utf8NoBom)
    try {
      foreach ($f in @($files | Sort-Object -Property @{ Expression = { Get-SynFirstStamp $_.src } })) { Add-SynReadablePart $f.src $out $st $tx }
      if ($st.who) { $out.Write("</section>`n") }
    } finally { $out.Close() }

    $title = [string]$source.title
    if (-not $title) { $title = [string]$tx['sessions.noTitle'] }
    $folderName = Split-Path -Leaf $source.cwd
    $code = 'en'
    if (Test-SynLanguageCode $Lang) { $code = $Lang }
    $head = New-Object System.Text.StringBuilder
    [void]$head.Append("<!DOCTYPE html>`n<html lang=""$code"">`n<head>`n<meta charset=""utf-8"">`n")
    [void]$head.Append("<meta http-equiv=""Content-Security-Policy"" content=""default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"">`n")
    [void]$head.Append("<meta name=""referrer"" content=""no-referrer"">`n<meta name=""viewport"" content=""width=device-width, initial-scale=1"">`n")
    [void]$head.Append('<title>' + (ConvertTo-SynHtml $title) + "</title>`n<style>`n" + $script:SynReadableCss + "`n</style>`n</head>`n<body>`n<main>`n")
    [void]$head.Append('<h1>' + (ConvertTo-SynHtml $title) + "</h1>`n<dl>")
    [void]$head.Append('<dt>' + (ConvertTo-SynHtml ([string]$tx['file.readable.project'])) + '</dt><dd>' + (ConvertTo-SynHtml $folderName) + '</dd>')
    if ($st.first) { [void]$head.Append('<dt>' + (ConvertTo-SynHtml ([string]$tx['file.readable.dates'])) + '</dt><dd>' + $st.first + ' - ' + $st.last + '</dd>') }
    [void]$head.Append("</dl>`n")
    $note = ([string]$tx['file.readable.note']).Replace('{button}', [string]$tx['file.btnSave'])
    [void]$head.Append('<p class="note">' + (ConvertTo-SynHtml $note) + "</p>`n")
    if ($st.bad) { [void]$head.Append('<p class="note">' + (ConvertTo-SynHtml (([string]$tx['file.readable.badLines']).Replace('{n}', [string]$st.bad))) + "</p>`n") }
    if ($st.long) { [void]$head.Append('<p class="note">' + (ConvertTo-SynHtml (([string]$tx['file.readable.longLines']).Replace('{n}', [string]$st.long))) + "</p>`n") }
    if (-not $st.messages) { [void]$head.Append('<p class="muted">' + (ConvertTo-SynHtml ([string]$tx['file.readable.empty'])) + "</p>`n") }

    $page = Join-Path $dir 'page.html'
    $fo = New-Object System.IO.FileStream($page, [System.IO.FileMode]::CreateNew)
    try {
      $b = $script:Utf8NoBom.GetBytes($head.ToString())
      $fo.Write($b, 0, $b.Length)
      $fi = [System.IO.File]::OpenRead($bodyPath)
      try { $fi.CopyTo($fo) } finally { $fi.Close() }
      $b = $script:Utf8NoBom.GetBytes("</main>`n</body>`n</html>`n")
      $fo.Write($b, 0, $b.Length)
    } finally { $fo.Close() }

    $target = Get-SynDownloadsDir
    Initialize-SynDir $target | Out-Null
    $name = Get-SynSaveName @(@{ title = [string]$source.title; projectName = $folderName })
    $final = Move-SynFileNew $page $target $name '.html'
    $script:SynSavedFile = $final
    $r.ok = $true
    $r.skipped = $st.bad + $st.long
    $r.path = $final
    $r.file = (Split-Path -Leaf $final)
    $r.dir = $target
    $r.message = @{ key = 'file.readable.saved'; vars = @{ file = $r.file; dir = $target } }
    Write-SynLog 'actions.log' ("readable copy: {0} messages, {1} lines left out, {2}" -f $st.messages, $r.skipped, $final)
    return $r
  } catch {
    if ($_.Exception.Message -eq 'synedria-too-large') {
      $r.message = @{ key = 'file.readable.tooLarge'; vars = @{ mb = [int]($script:SynReadableLimits.bytes / 1MB) } }
      return $r
    }
    $why = $_.Exception.GetType().Name
    Write-SynLog 'actions.log' ('readable copy FAILED: ' + $why)
    $r.message = @{ key = 'file.readable.err'; vars = @{ error = $why } }
    return $r
  } finally { Remove-SynStaging $dir }
}
