# test-checks.ps1 - the two read-only checks: "Check for a new version" with a fake answer of GitHub, and
# Claude Code on the server with a fake answer of ssh. No network. ASCII only.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$tmp = Join-Path $env:TEMP ('syn-newver-' + [guid]::NewGuid().ToString('N'))
$env:SYNEDRIA_HOME = Join-Path $tmp 'home'
. (Join-Path $repo 'app\lib\common.ps1')
. (Join-Path $repo 'app\lib\newversion.ps1')

$script:fails = 0
function Check([bool]$ok, [string]$what) {
  if ($ok) { Write-Host ('  PASS  ' + $what) -ForegroundColor Green } else { Write-Host ('  FAIL  ' + $what) -ForegroundColor Red; $script:fails++ }
}
$script:answer = ''
$script:asked = 0
function Get-SynReleaseAnswer { $script:asked++; if ($script:answer -eq 'THROW') { throw 'no network' }; return $script:answer }
function Ask([string]$have, [string]$json) {
  $script:SynVersion = $have
  $script:answer = $json
  return (Get-SynNewVersion $tmp)
}
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

$r = Ask '0.9.3' '{"tag_name":"v0.9.3","html_url":"https://evil.example/x"}'
Check ($r.state -eq 'latest' -and $r.url -eq 'https://github.com/DimitrisPapalexiou/synedria/releases/tag/v0.9.3' -and -not $r.git) 'the same version: latest, the link is our own'
$r = Ask '0.9.3' '{"tag_name":"v0.9.10","html_url":"javascript:alert(1)","assets":[{"browser_download_url":"https://evil.example/a.zip"}]}'
Check ($r.state -eq 'newer' -and $r.latest -eq '0.9.10' -and $r.url -eq 'https://github.com/DimitrisPapalexiou/synedria/releases/tag/v0.9.10') '0.9.10 is newer than 0.9.3 (numbers, not text)'
Check ((ConvertTo-Json $r) -notmatch 'evil|javascript') 'no address of the answer comes through'
Check ((Ask '0.10.0' '{"tag_name":"v0.9.9"}').state -eq 'latest') 'a newer local version is not told to go back'
Check ((Ask '0.9.3-dev' '{"tag_name":"v0.9.3"}').state -eq 'newer') '0.9.3-dev is older than 0.9.3'
Check ((Ask '0.9.4-dev' '{"tag_name":"v0.9.3"}').state -eq 'latest') '0.9.4-dev is newer than 0.9.3'

$bad = @(
  '{"tag_name":"v1.2.3\n"}', '{"tag_name":"v1.2.3/../../evil"}', '{"tag_name":"v1.2.3?x=1"}', '{"tag_name":"1.2.3"}', '{"tag_name":"V1.2.3"}',
  '{"tag_name":"v1.2"}', '{"tag_name":"v1.2.3-rc1"}', '{"tag_name":"v99999999999.0.0"}', '{"tag_name":"v\u0661.2.3"}', '{"tag_name":"<img src=x>"}',
  '{"tag_name":["v9.9.9"]}', '{"tag_name":9}', '{"message":"Not Found"}', '[]', '', '<html>rate limit</html>', 'THROW')
foreach ($b in $bad) {
  $r = Ask '0.9.3' $b
  Check ($r.state -eq 'failed' -and $r.url -eq '' -and $r.tag -eq '') ('could not ask: ' + $b)
}
New-Item -ItemType Directory -Force -Path (Join-Path $tmp '.git') | Out-Null
Check ((Ask '0.9.3' '{"tag_name":"v0.9.3"}').git) 'a git copy is named'

# Only the click asks: nothing else in the program calls it, and the route is a POST (a page of another site cannot start it).
$server = [System.IO.File]::ReadAllText((Join-Path $repo 'app\server.ps1'))
Check ($server.Contains('$Routes[''POST /api/version/check'']') -and ([regex]::Matches($server, 'Get-SynNewVersion')).Count -eq 1) 'one route, POST'

# ---------- Claude Code on the server ----------
. (Join-Path $repo 'app\lib\servermove.ps1')
function Get-SynSshExe([string]$name) { return 'fake' }
$script:lines = @()
$script:sent = ''
function Invoke-SynSsh([string]$hostName, [string]$script, [int]$timeoutSec = 0) { $script:sent = $script; return [pscustomobject]@{ code = 0; lines = $script:lines; text = '' } }
function Server([string]$os, [string]$path, [string]$version, [string]$auth) {
  $script:lines = @('home=/Users/d', ('os=' + $os), ('claude=' + $path), ('claudeVer=' + $version), ('claudeAuth=' + $auth), 'root=/Users/d/dev', 'rootExists=1')
  return (Test-SynServer 'tango' '' -Claude).claude
}
$c = Server 'Darwin' '/Users/d/.local/bin/claude' '2.1.358' 'yes'
Check ($c.found -and $c.version -eq '2.1.358' -and $c.signedIn -eq 'yes') 'found and signed in'
Check ($script:sent.Contains('"auth", "status", "--json"') -and $script:sent.IndexOf('claudeAuth=') -lt $script:sent.IndexOf('root=$R')) 'the probe asks, before the lines that decide its exit code'
Check ((Server 'Darwin' '/x/claude' '2.1.358' 'no').signedIn -eq 'unknown') 'a Mac over SSH: "no" is not certain'
Check ((Server 'Linux' '/x/claude' '2.1.358' 'no').signedIn -eq 'no') 'another system: not signed in'
Check ((Server '' '/x/claude' '2.1.358' 'no').signedIn -eq 'unknown') 'unknown system: unknown'
Check ((Server 'Linux' '/x/claude' '<b>' 'maybe').signedIn -eq 'unknown' -and (Server 'Linux' '/x/claude' '<b>' 'yes').version -eq '') 'other words are not taken'
$c = Server 'Darwin' '' '' ''
Check (-not $c.found -and $c.signedIn -eq 'unknown') 'not found'
$x = Test-SynServer 'tango' ''
Check (-not $x.Contains('claude') -and -not $script:sent.Contains('claude=')) 'without -Claude nothing is asked (second folder, the job)'

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($script:fails) { Write-Host "$script:fails FAILED" -ForegroundColor Red; exit 1 }
Write-Host 'All tests of the new version check passed.'
exit 0
