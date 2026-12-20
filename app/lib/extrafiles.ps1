# extrafiles.ps1 - "files outside git": the files of a project folder that git does not carry
# (untracked, ignored, changed or staged and not committed), for the copy to the server (app\tools\server-job.ps1,
# scripts/mac/receive-files.py on the server).
# Left out: .git, node_modules and the other folders that a tool makes again, cache folders (with a
# CACHEDIR.TAG file), .claude/worktrees (worktrees move as git branches), nested repositories (listed
# apart, never copied), links, and .env files (they move with the conversations).
# It only reads the project folders. ASCII only. Target: Windows PowerShell 5.1.

$script:SynXSkip = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
foreach ($n in @('.git', 'node_modules', '.venv', 'venv', '__pycache__', '.pytest_cache', '.mypy_cache', '.next', '.nuxt', '.cache', '.parcel-cache', '.turbo')) { [void]$script:SynXSkip.Add($n) }

function Get-SynXLongPath([string]$p) {
  if (-not $p -or $p.StartsWith('\\?\')) { return $p }
  if ($p.StartsWith('\\')) { return '\\?\UNC\' + $p.Substring(2) }
  return '\\?\' + $p
}

# ".env" or ".env.<something>" (not the template ".env.example"): the same rule as the exporter.
function Test-SynXEnvName([string]$name) {
  $n = ([string]$name).ToLowerInvariant()
  if ($n -eq '.env') { return $true }
  return ($n.StartsWith('.env.') -and $n.Length -gt 5 -and $n -ne '.env.example')
}

# One argument of a Windows command line (the rules that programs use to split it again).
function Format-SynXArg([string]$a) {
  if ($a -and $a -notmatch '[\s"]') { return $a }
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append('"')
  $bs = 0
  foreach ($ch in $a.ToCharArray()) {
    if ([int]$ch -eq 92) { $bs++; continue }
    if ([int]$ch -eq 34) { [void]$sb.Append([char]92, (2 * $bs + 1)); $bs = 0; [void]$sb.Append([char]34); continue }
    if ($bs -gt 0) { [void]$sb.Append([char]92, $bs); $bs = 0 }
    [void]$sb.Append($ch)
  }
  if ($bs -gt 0) { [void]$sb.Append([char]92, (2 * $bs)) }
  [void]$sb.Append('"')
  return $sb.ToString()
}

# git with its output read as UTF-8 (file names in Greek and other scripts stay right).
function Invoke-SynXGit([string]$repo, [string[]]$argList) {
  $cmd = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
  if (-not $cmd.Count) { return [pscustomobject]@{ code = -2; text = '' } }
  $all = @('-C', $repo, '--no-optional-locks', '-c', 'core.quotepath=off') + $argList
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = [string]$cmd[0].Source
  $psi.Arguments = (@($all | ForEach-Object { Format-SynXArg ([string]$_) }) -join ' ')
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
  $p = $null
  try {
    $p = [System.Diagnostics.Process]::Start($psi)
    $errTask = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    [void]$errTask.Wait(5000)
    return [pscustomobject]@{ code = $p.ExitCode; text = $out }
  } catch {
    return [pscustomobject]@{ code = -1; text = '' }
  } finally {
    if ($p) { $p.Dispose() }
  }
}

# Every file under $root (relative paths with "/"), without the folders of $script:SynXSkip and without
# following links. Adds to $rels; counts the folders that could not be read in $r.unreadable.
function Add-SynXWalk([string]$root, $rels, $r) {
  $stack = New-Object System.Collections.Generic.Stack[object]
  $stack.Push(@($root, ''))
  while ($stack.Count -gt 0) {
    $cur = $stack.Pop()
    $items = $null
    try { $items = (New-Object System.IO.DirectoryInfo((Get-SynXLongPath ([string]$cur[0])))).GetFileSystemInfos() }
    catch { $r.unreadable++; continue }
    foreach ($it in $items) {
      $name = [string]$it.Name
      $rel = $name
      if ($cur[1]) { $rel = [string]$cur[1] + '/' + $name }
      if (($it.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
        if (($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { $r.links++; continue }
        if ($script:SynXSkip.Contains($name)) { continue }
        $stack.Push(@((([string]$cur[0]).TrimEnd('\') + '\' + $name), $rel))
      } else {
        $rels.Add($rel)
      }
    }
  }
}

# True when one part of the relative path is a skipped folder, or the path is in .claude/worktrees.
function Test-SynXSkipped([string]$rel) {
  $parts = $rel.Split('/')
  for ($i = 0; $i -lt $parts.Length - 1; $i++) { if ($script:SynXSkip.Contains($parts[$i])) { return $true } }
  return $rel.StartsWith('.claude/worktrees/', [System.StringComparison]::OrdinalIgnoreCase)
}

# The files outside git of one project folder.
# Returns git (the list came from git), files (rel, full, bytes, mtime in Unix seconds), nested
# (nested repositories, "path/"), envLeftOut, links, unreadable.
function Get-SynExtraFiles([string]$path) {
  $r = [pscustomobject]@{ git = $false; files = (New-Object System.Collections.Generic.List[object]); nested = (New-Object System.Collections.Generic.List[string]); envLeftOut = 0; links = 0; unreadable = 0 }
  if (-not $path -or -not [System.IO.Directory]::Exists((Get-SynXLongPath $path))) { return $r }
  $rels = New-Object System.Collections.Generic.List[string]
  $listed = $false
  if ([System.IO.Directory]::Exists((Get-SynXLongPath ($path.TrimEnd('\') + '\.git'))) -or [System.IO.File]::Exists((Get-SynXLongPath ($path.TrimEnd('\') + '\.git')))) {
    # -o: untracked and ignored files (a nested repository comes as one "path/" line); -m: changed files.
    $xs = @()
    foreach ($n in $script:SynXSkip) { if ($n -ne '.git') { $xs += @('-x', ($n + '/')) } }
    $g = Invoke-SynXGit $path (@('ls-files', '-z', '-o', '-m') + $xs)
    if ($g.code -eq 0) {
      $r.git = $true
      $listed = $true
      $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
      foreach ($e in ([string]$g.text).Split([char]0)) {
        if (-not $e) { continue }
        if ($e.EndsWith('/')) {
          # Worktrees of Claude Code are nested repositories too; they move as git branches.
          if (-not $e.StartsWith('.claude/worktrees/', [System.StringComparison]::OrdinalIgnoreCase)) { $r.nested.Add($e) }
          continue
        }
        if ($seen.Add($e)) { $rels.Add($e) }
      }
      # Staged and not committed (after "git add"): every file that differs from the last commit.
      # A repository with no commit yet: every file in the index.
      $d = Invoke-SynXGit $path @('diff', '--name-only', '-z', '--no-renames', 'HEAD')
      if ($d.code -ne 0) { $d = Invoke-SynXGit $path @('ls-files', '-z', '-c') }
      if ($d.code -eq 0) {
        foreach ($e in ([string]$d.text).Split([char]0)) { if ($e -and $seen.Add($e)) { $rels.Add($e) } }
      }
    }
  }
  # No git (or git did not answer): every file of the folder.
  if (-not $listed) { Add-SynXWalk $path $rels $r }

  # Cache folders: a folder that holds a CACHEDIR.TAG file (Rust "target", and others).
  $caches = New-Object System.Collections.Generic.List[string]
  foreach ($rel in $rels) {
    if ($rel.EndsWith('/CACHEDIR.TAG', [System.StringComparison]::OrdinalIgnoreCase)) { $caches.Add($rel.Substring(0, $rel.Length - 'CACHEDIR.TAG'.Length)) }
  }
  $epoch = New-Object System.DateTime(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
  foreach ($rel in $rels) {
    if (Test-SynXSkipped $rel) { continue }
    $inCache = $false
    foreach ($c in $caches) { if ($rel.StartsWith($c, [System.StringComparison]::OrdinalIgnoreCase)) { $inCache = $true; break } }
    if ($inCache) { continue }
    $leaf = $rel
    $k = $rel.LastIndexOf('/')
    if ($k -ge 0) { $leaf = $rel.Substring($k + 1) }
    if (Test-SynXEnvName $leaf) { $r.envLeftOut++; continue }
    $full = $path.TrimEnd('\') + '\' + $rel.Replace('/', '\')
    $fi = New-Object System.IO.FileInfo((Get-SynXLongPath $full))
    # A changed file that was deleted (git -m lists it too) is not there.
    if (-not $fi.Exists) { continue }
    if (($fi.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { $r.links++; continue }
    $mt = [int64][math]::Floor(($fi.LastWriteTimeUtc - $epoch).TotalSeconds)
    $r.files.Add([pscustomobject]@{ rel = $rel; full = $full; bytes = [int64]$fi.Length; mtime = $mt })
  }
  return $r
}

function Get-SynXSha256([string]$full) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $fs = New-Object System.IO.FileStream((Get-SynXLongPath $full), [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'ReadWrite, Delete'))
  try { return ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.Stream]$fs))).Replace('-', '').ToLowerInvariant() }
  finally { $fs.Close(); $sha.Dispose() }
}

# Copies one file (never over a file) with FileStream, as the exporter does: File.Copy is not used
# with \\?\ paths. The source may be open in another program (it is read with sharing). Returns SHA-256.
function Copy-SynXFile([string]$src, [string]$dst) {
  $sha = New-Object System.Security.Cryptography.SHA256CryptoServiceProvider
  $buf = New-Object byte[] 1048576
  $in = New-Object System.IO.FileStream((Get-SynXLongPath $src), [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'ReadWrite, Delete'))
  try {
    $out = New-Object System.IO.FileStream((Get-SynXLongPath $dst), [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
      while ($true) {
        $n = $in.Read($buf, 0, $buf.Length)
        if ($n -le 0) { break }
        $out.Write($buf, 0, $n)
        [void]$sha.TransformBlock($buf, 0, $n, $null, 0)
      }
      [void]$sha.TransformFinalBlock($buf, 0, 0)
    } finally { $out.Close() }
  } finally { $in.Close() }
  $hex = ([System.BitConverter]::ToString($sha.Hash)).Replace('-', '').ToLowerInvariant()
  $sha.Dispose()
  return $hex
}

# The list for the server (format "synedria-files" of scripts/mac/receive-files.py) as JSON text, plus
# the full path of each index. $projects: objects with name, path (this computer), target (server).
# Files that cannot be read (a program holds them) are counted in "unreadable" and left out.
function New-SynFilesList($projects, [string]$computer) {
  $full = New-Object System.Collections.Generic.List[string]
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append('{"format":"synedria-files","version":1,"computer":').Append((ConvertTo-SynJsonString $computer $true)).Append(',"projects":[')
  $idx = 0
  $files = 0
  $bytes = [int64]0
  $first = $true
  foreach ($p in @($projects)) {
    if (-not $p) { continue }
    $x = Get-SynExtraFiles ([string]$p.path)
    if (-not $first) { [void]$sb.Append(',') }
    $first = $false
    [void]$sb.Append('{"name":').Append((ConvertTo-SynJsonString ([string]$p.name) $true))
    [void]$sb.Append(',"target":').Append((ConvertTo-SynJsonString ([string]$p.target) $true))
    [void]$sb.Append(',"git":').Append($(if ($x.git) { 'true' } else { 'false' }))
    [void]$sb.Append(',"nested":[')
    $j = 0
    foreach ($n in $x.nested) {
      if ($j -gt 0) { [void]$sb.Append(',') }
      [void]$sb.Append((ConvertTo-SynJsonString $n $true))
      $j++
    }
    [void]$sb.Append('],"files":[')
    $j = 0
    foreach ($f in $x.files) {
      $h = ''
      try { $h = Get-SynXSha256 $f.full } catch { $x.unreadable++; continue }
      if ($j -gt 0) { [void]$sb.Append(',') }
      [void]$sb.Append('[').Append($idx.ToString([System.Globalization.CultureInfo]::InvariantCulture)).Append(',')
      [void]$sb.Append((ConvertTo-SynJsonString $f.rel $true)).Append(',')
      [void]$sb.Append($f.bytes.ToString([System.Globalization.CultureInfo]::InvariantCulture)).Append(',')
      [void]$sb.Append($f.mtime.ToString([System.Globalization.CultureInfo]::InvariantCulture)).Append(',"').Append($h).Append('"]')
      $full.Add($f.full)
      $idx++
      $j++
      $files++
      $bytes += $f.bytes
    }
    [void]$sb.Append('],"envLeftOut":').Append([string][int]$x.envLeftOut)
    [void]$sb.Append(',"links":').Append([string][int]$x.links)
    [void]$sb.Append(',"unreadable":').Append([string][int]$x.unreadable).Append('}')
  }
  [void]$sb.Append(']}')
  return [pscustomobject]@{ json = $sb.ToString(); full = $full; files = $files; bytes = $bytes }
}
