# secrets.ps1 - "Possible keys and passwords": looks for well known formats of secrets in conversations
# that the person is about to put in a file. Read only. The answer has only the number per kind: a value,
# or a part of it, never leaves this file (not to the page, not to a log, not in an error).
# ASCII only. Target: Windows PowerShell 5.1.

$script:SynSecretLimits = @{
  seconds = 20        # for one request, all conversations
  bytes   = 512MB
  block   = 1048576   # characters read at a time
  overlap = 8192      # longer than the longest match
}

function New-SynSecretRx([string]$pattern, [switch]$AnyCase) {
  $opt = [System.Text.RegularExpressions.RegexOptions]'Compiled, CultureInvariant'
  if ($AnyCase) { $opt = $opt -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase }
  return (New-Object System.Text.RegularExpressions.Regex($pattern, $opt, [TimeSpan]::FromSeconds(2)))
}

# hint: a text that every match holds (a cheap check before the regular expression). No pattern has a
# repeat inside a repeat without a fixed character between them.
$script:SynSecretKinds = @(
  @{ kind = 'privatekey'; hints = @('PRIVATE KEY'); rx = (New-SynSecretRx '-----BEGIN [A-Z0-9 ]{0,30}PRIVATE KEY(?: BLOCK)?-----[\s\\]{0,12}[A-Za-z0-9+/=:,\- ]{30,80}') },
  @{ kind = 'aws'; hints = @('AKIA'); rx = (New-SynSecretRx '(?<![A-Za-z0-9+/])AKIA[0-9A-Z]{16}(?![A-Za-z0-9+/])') },
  @{ kind = 'github'; hints = @('ghp_', 'gho_', 'ghu_', 'ghs_', 'ghr_', 'github_pat_'); rx = (New-SynSecretRx '(?<![A-Za-z0-9_])(?:gh[pousr]_[A-Za-z0-9]{36,255}|github_pat_[A-Za-z0-9_]{50,255})') },
  @{ kind = 'anthropic'; hints = @('sk-ant-'); rx = (New-SynSecretRx '(?<![A-Za-z0-9_-])sk-ant-[A-Za-z0-9_-]{20,200}') },
  @{ kind = 'openai'; hints = @('sk-'); rx = (New-SynSecretRx '(?<![A-Za-z0-9_-])sk-(?!ant-)(?=[A-Za-z_-]{0,60}[0-9])[A-Za-z0-9_-]{32,200}') },
  @{ kind = 'google'; hints = @('AIza'); rx = (New-SynSecretRx '(?<![A-Za-z0-9+/_-])AIza[0-9A-Za-z_-]{35}(?![0-9A-Za-z+/_-])') },
  @{ kind = 'slack'; hints = @('xox'); rx = (New-SynSecretRx '(?<![A-Za-z0-9])xox[baprs]-(?=[A-Za-z-]{0,60}[0-9])[0-9A-Za-z-]{10,200}') },
  @{ kind = 'stripe'; hints = @('k_live_'); rx = (New-SynSecretRx '(?<![A-Za-z0-9_])[sr]k_live_[0-9A-Za-z]{16,200}') },
  @{ kind = 'jwt'; hints = @('eyJ'); rx = (New-SynSecretRx '(?<![A-Za-z0-9_+/-])eyJ[A-Za-z0-9_-]{8,2000}\.eyJ[A-Za-z0-9_-]{4,4000}\.[A-Za-z0-9_-]{10,1000}') },
  @{ kind = 'assignment'; hints = @('pass', 'pwd', 'secret', 'key', 'token'); anyCase = $true; rx = (New-SynSecretRx '(?<![A-Za-z0-9])(?:password|passwd|pwd|secret[_-]?key|client[_-]?secret|secret|api[_-]?key|access[_-]?token|auth[_-]?token)\\{0,3}["'']?\s{0,3}[:=]\s{0,3}\\{0,3}["'']?([^\s"''`\\<>;,&|]{8,200})' -AnyCase) }
)

# Is the value of "password=..." a real looking one, and not a placeholder, a variable or code?
function Test-SynSecretValue([string]$v) {
  if ($v -notmatch '[A-Za-z]' -or $v -notmatch '[0-9]') { return $false }
  if ($v -match '^([$%/.~{(\[*#-]|[A-Za-z]:/|https?:)') { return $false }
  if ($v -match '[(\[{]') { return $false }
  if ($v -match '^(your|my[_-]|example|change|replace|placeholder|dummy|sample|insert|enter)') { return $false }
  if ($v -match '^[A-Za-z_]\w*(\.[A-Za-z_]\w*)+$') { return $false }          # process.env.X, body.password2
  if ($v -cmatch '^[A-Z0-9]*_[A-Z0-9_]*$') { return $false }                  # the NAME of a variable
  # Already counted as its own kind.
  if ($v -cmatch '^(sk-|gh[pousr]_|github_pat_|AIza|AKIA|xox|eyJ|[sr]k_live_)') { return $false }
  return $true
}

# Does a short text (a title) hold a secret? A title often is the first message, and it goes into the name
# of a file and into the log.
function Test-SynHasSecret([string]$text) {
  if ($text -cmatch 'eyJ[A-Za-z0-9_-]{20,}|PRIVATE KEY') { return $true }
  foreach ($k in $script:SynSecretKinds) {
    foreach ($m in $k.rx.Matches($text)) {
      if ($k.kind -ne 'assignment' -or (Test-SynSecretValue $m.Groups[1].Value)) { return $true }
    }
  }
  return $false
}

# One file in blocks, so that a huge line costs no memory. $found: kind -> HashSet of the values seen.
function Search-SynSecretFile([string]$path, $found, $state) {
  $lim = $script:SynSecretLimits
  $fs = Open-SynSharedRead $path
  $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true, 65536)
  try {
    $buf = New-Object char[] $lim.block
    $carry = ''
    while ($true) {
      if ($state.watch.Elapsed.TotalSeconds -ge $lim.seconds -or $state.bytes -ge $lim.bytes) { $state.complete = $false; return }
      $n = $sr.ReadBlock($buf, 0, $buf.Length)
      if ($n -le 0 -and -not $carry) { return }
      $state.bytes += $n
      $end = $n -lt $buf.Length
      # JSON writes a new line as two characters: "\nAKIA..." must be read as a new line and the key.
      $chunk = (New-Object string($buf, 0, $n)).Replace('\n', ' ').Replace('\r', ' ').Replace('\t', ' ').Replace('\"', '"')
      $text = $carry + $chunk
      # A match that starts in the last part is taken with the next block, where it is complete.
      $stop = $text.Length
      if (-not $end) { $stop = $text.Length - $lim.overlap }
      $from = 0
      if ($carry) { $from = 16 }
      foreach ($k in $script:SynSecretKinds) {
        $how = [System.StringComparison]::Ordinal
        if ($k.anyCase) { $how = [System.StringComparison]::OrdinalIgnoreCase }
        $maybeHere = $false
        foreach ($h in $k.hints) { if ($text.IndexOf($h, $how) -ge 0) { $maybeHere = $true; break } }
        if (-not $maybeHere) { continue }
        try {
          foreach ($m in $k.rx.Matches($text)) {
            if ($m.Index -lt $from -or $m.Index -ge $stop) { continue }
            $v = $m.Value
            if ($k.kind -eq 'assignment') { $v = $m.Groups[1].Value; if (-not (Test-SynSecretValue $v)) { continue } }
            if ($v -match 'x{8}|\*{4}|\.\.\.') { continue }
            if ($found[$k.kind].Count -lt 1000) { [void]$found[$k.kind].Add($v) }
          }
        } catch [System.Text.RegularExpressions.RegexMatchTimeoutException] { $state.complete = $false }
      }
      if ($end) { return }
      $carry = $text.Substring($stop - 16)
    }
  } finally { $sr.Close() }
}

# The answer of /api/file/check: { ok, found: [{kind, n}], complete }. $Sessions: {project, id}.
# It looks at every file of a conversation that "Save to a file" and "Send" pack.
function Find-SynSecrets($Sessions) {
  $r = [ordered]@{ ok = $false; found = @(); complete = $false }
  try {
    $found = @{}
    foreach ($k in $script:SynSecretKinds) { $found[$k.kind] = New-Object 'System.Collections.Generic.HashSet[string]' }
    $state = @{ watch = [System.Diagnostics.Stopwatch]::StartNew(); bytes = [int64]0; complete = $true }
    $want = @($Sessions | Where-Object { $null -ne $_ })
    if ($want.Count -gt $script:SynLimits.conversations) { $r.ok = $true; return $r }
    $index = Get-SynDesktopRecordIndex
    $done = @{}
    foreach ($s in $want) {
      if ($state.watch.Elapsed.TotalSeconds -ge $script:SynSecretLimits.seconds) { $state.complete = $false; break }
      try {
        $project = [string](Get-SynProp $s 'project' '')
        $source = Get-SynSessionSource $project ([string](Get-SynProp $s 'id' '')) $index
        if ($source -and $source.mainId -ne [string](Get-SynProp $s 'id' '')) {
          $main = Get-SynSessionSource $project $source.mainId $index
          if ($main) { $source = $main }
        }
        if (-not $source) { $state.complete = $false; continue }
        foreach ($f in $source.todo) {
          if ($done.ContainsKey($f.src)) { continue }
          $done[$f.src] = 1
          Search-SynSecretFile $f.src $found $state
        }
      } catch { $state.complete = $false }
    }
    $list = New-Object System.Collections.Generic.List[object]
    $all = 0
    foreach ($k in $script:SynSecretKinds) {
      $n = $found[$k.kind].Count
      if ($n) { $list.Add([ordered]@{ kind = $k.kind; n = $n }); $all += $n }
    }
    $r.ok = $true
    $r.found = $list.ToArray()
    $r.complete = $state.complete
    Write-SynLog 'actions.log' ("secret check: {0} conversations, {1} found, complete {2}" -f $want.Count, $all, $state.complete)
    return $r
  } catch {
    Write-SynLog 'actions.log' ('secret check FAILED: ' + $_.Exception.GetType().Name)
    return $r
  }
}
