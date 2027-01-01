# newversion.ps1 - the button "Check for a new version" (tab Status). ASCII only. Windows PowerShell 5.1.
#
# Only when the person clicks, it asks GitHub for the tag of the latest release and compares it with this
# version. It downloads and installs nothing. The request carries the User-Agent "Synedria", no token and
# nothing about the person or the computer. Of the answer only tag_name is used, and only when it has the
# exact form vN.N.N: the link to the release page is built here, never taken from the answer.

$script:SynReleaseApi = 'https://api.github.com/repos/DimitrisPapalexiou/synedria/releases/latest'
$script:SynReleasePage = 'https://github.com/DimitrisPapalexiou/synedria/releases/tag/'

# The only network call (the tests put a fake in its place).
function Get-SynReleaseAnswer {
  $ProgressPreference = 'SilentlyContinue'
  [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
  $r = Invoke-WebRequest -Uri $script:SynReleaseApi -UseBasicParsing -TimeoutSec 8 -UserAgent 'Synedria' -Headers @{ Accept = 'application/vnd.github+json' }
  return [string]$r.Content
}

# -1, 0, 1: the version $have against the released $latest (both N.N.N). "0.9.3-dev" is older than "0.9.3".
function Compare-SynVersion([string]$have, [string]$latest) {
  $m = [regex]::Match($have, '\A([0-9]{1,6})\.([0-9]{1,6})\.([0-9]{1,6})(-[A-Za-z0-9.]+)?\z')
  $n = [regex]::Match($latest, '\A([0-9]{1,6})\.([0-9]{1,6})\.([0-9]{1,6})\z')
  if (-not $m.Success -or -not $n.Success) { return $null }
  for ($i = 1; $i -le 3; $i++) {
    $a = [int]$m.Groups[$i].Value; $b = [int]$n.Groups[$i].Value
    if ($a -lt $b) { return -1 }
    if ($a -gt $b) { return 1 }
  }
  if ($m.Groups[4].Success) { return -1 }
  return 0
}

# state: latest | newer | failed. git: this folder is a git copy (app\tools\self-update.ps1 can update it).
function Get-SynNewVersion([string]$repoDir) {
  $out = [ordered]@{ ok = $true; state = 'failed'; current = $script:SynVersion; latest = ''; tag = ''; url = ''; git = [bool](Test-Path -LiteralPath (Join-Path $repoDir '.git')) }
  try {
    $answer = ConvertFrom-Json -InputObject (Get-SynReleaseAnswer)
    $tag = $answer.tag_name
    if ($tag -isnot [string] -or $tag -cnotmatch '\Av[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}\z') { return $out }
    $cmp = Compare-SynVersion $script:SynVersion $tag.Substring(1)
    if ($null -eq $cmp) { return $out }
    $out.tag = $tag
    $out.latest = $tag.Substring(1)
    $out.url = $script:SynReleasePage + $tag
    if ($cmp -lt 0) { $out.state = 'newer' } else { $out.state = 'latest' }
  } catch {
    Write-SynLog 'server.log' ('new version check failed: ' + $_.Exception.Message)
  }
  return $out
}
