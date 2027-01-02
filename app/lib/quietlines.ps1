# quietlines.ps1 - the lines that Claude writes at the end of a conversation by itself, when it opens or closes it.
# Nobody wrote a message, but the file is longer. Without this check a conversation that came back from another
# computer looked as if it "continued on both computers", because Claude must be closed before an import.
# ASCII only. Target: Windows PowerShell 5.1. scripts/mac/move-to-server.py has the same rule.

# ---------- the outermost object of a JSON text ----------

# One member of the outermost object of a JSON text, from the position where the last one ended: "key" : value,
# A value that is an object or a list is one step, whatever is in it. The work is done by .NET: a record of
# several MB takes a moment, where a loop of PowerShell over its parts takes a minute.
$script:RxSynJsonStart = New-Object System.Text.RegularExpressions.Regex('\A[\s\uFEFF]*\{')
$script:RxSynJsonEnd = New-Object System.Text.RegularExpressions.Regex('\G\s*\}\s*\z')
$script:RxSynJsonMember = New-Object System.Text.RegularExpressions.Regex(('\G\s*"(?<k>(?>[^"\\]*(?:\\.[^"\\]*)*))"\s*:\s*(?<v>' +
    '"(?>[^"\\]*(?:\\.[^"\\]*)*)"' +
    '|[\{\[](?>(?:[^\{\}\[\]"]+|"(?>[^"\\]*(?:\\.[^"\\]*)*)"|(?<o>[\{\[])|(?<-o>[\}\]]))*)(?(o)(?!))[\}\]]' +
    '|[^\s\{\}\[\]:,"]+)\s*(?<e>,|(?=\}\s*\z))'), [System.Text.RegularExpressions.RegexOptions]::Singleline)

# The members of the outermost object: key -> @(start, length) of the value in the text. The last one counts when
# a key is there twice, as in Claude Desktop. The key '' holds where the object starts. Throws when the text
# is not one JSON object.
function Get-SynJsonTop([string]$text) {
  $spans = New-Object System.Collections.Hashtable ([System.StringComparer]::Ordinal)
  $m = $script:RxSynJsonStart.Match($text)
  if (-not $m.Success) { throw 'not one JSON object' }
  $spans[''] = @($m.Length, 0)
  $pos = $m.Length
  if ($script:RxSynJsonEnd.IsMatch($text, $pos)) { return $spans }
  while ($true) {
    $m = $script:RxSynJsonMember.Match($text, $pos)
    if (-not $m.Success) { throw 'not one JSON object' }
    if ($m.Groups['k'].Length) { $spans[$m.Groups['k'].Value] = @($m.Groups['v'].Index, $m.Groups['v'].Length) }
    $pos = $m.Index + $m.Length
    if (-not $m.Groups['e'].Length) { return $spans }
  }
}

# ---------- quiet lines ----------

# Kinds of lines without a message, seen at the end of transcripts of Claude Code 2.1.358. The format is
# undocumented. A kind that is not in this list counts as something new: Synedria then asks, as before.
$script:SynQuietKinds = @('last-prompt', 'data-flow-records', 'data-flow-incomplete', 'bridge-session', 'api-request-route',
  'cost-state', 'agent-name', 'custom-title', 'atis-latch', 'tools-used', 'mode', 'session-owner', 'relocated')
$script:SynQuietBytes = 4194304    # more than this at the end is not only what Claude writes when it closes

function Test-SynQuietLine([string]$text) {
  try { $top = Get-SynJsonTop $text } catch { return $false }
  if (-not $top.ContainsKey('type')) { return $false }
  foreach ($k in 'uuid', 'message', 'content') { if ($top.ContainsKey($k)) { return $false } }
  $kind = $text.Substring($top['type'][0], $top['type'][1]).Trim('"')
  if ($script:SynQuietKinds -cnotcontains $kind) { return $false }
  # The person went back to an earlier message: that is not a quiet line.
  if ($kind -ceq 'last-prompt') { foreach ($k in 'rewound', 'cutUuid', 'explicit') { if ($top.ContainsKey($k)) { return $false } } }
  return $true
}

# Fills the buffer with up to $count bytes. A zip stream gives fewer bytes than asked before its end.
function Read-SynFull($stream, [byte[]]$buf, [int]$count) {
  $got = 0
  while ($got -lt $count) {
    $n = $stream.Read($buf, $got, $count - $got)
    if ($n -le 0) { break }
    $got += $n
  }
  return $got
}

# True when everything from the position of the stream to its end is complete quiet lines.
function Test-SynQuietTail($stream) {
  $ms = New-Object System.IO.MemoryStream
  $buf = New-Object byte[] 65536
  $from = 0
  while ($true) {
    $n = Read-SynFull $stream $buf $buf.Length
    if ($n -gt 0) { $ms.Write($buf, 0, $n) }
    if ($ms.Length -gt $script:SynQuietBytes) { return $false }
    # The lines that are complete by now: a long rest of a conversation ends at its first message.
    $all = $ms.GetBuffer()
    while ($from -lt $ms.Length) {
      $nl = [Array]::IndexOf($all, [byte]10, $from, [int]$ms.Length - $from)
      if ($nl -lt 0) { break }
      $text = [System.Text.Encoding]::UTF8.GetString($all, $from, $nl - $from).Trim()
      if ($text -and -not (Test-SynQuietLine $text)) { return $false }
      $from = $nl + 1
    }
    if ($n -lt $buf.Length) { return ($from -eq $ms.Length) }
  }
}

# True when a file has only quiet lines after its first $count bytes, and a line starts there.
function Test-SynQuietFrom([string]$path, [int64]$count) {
  $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
  $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
  try {
    if ($count -lt 1 -or $fs.Length -lt $count) { return $false }
    [void]$fs.Seek($count - 1, [System.IO.SeekOrigin]::Begin)
    if ($fs.ReadByte() -ne 10) { return $false }
    return (Test-SynQuietTail $fs)
  } finally { $fs.Close() }
}
