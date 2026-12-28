# Windows helper. Requests a new build on GitHub and downloads its unsigned IPA.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
$owner = 'generation144'
$name = 'burmalda.ai'
$repo = "$owner/$name"
$cache = Join-Path $env:LOCALAPPDATA 'BurmaldaBuild\gh-2.108.0'
$cli = Join-Path $cache 'bin\gh.exe'
$env:GH_HOST = 'github.com'
$env:GH_NO_UPDATE_NOTIFIER = '1'
$env:GH_PAGER = ''
if (!(Test-Path -LiteralPath $cli)) {
    Write-Host 'Downloading GitHub CLI from github.com/cli/cli ...'
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    $archive = Join-Path $cache 'gh.zip'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/cli/cli/releases/download/v2.108.0/gh_2.108.0_windows_amd64.zip' -OutFile $archive
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne 'fbf16c540c4c167fd0b55da15e52cd62ee47a36bdb54e3092583699eff301ef7') {
        throw 'GitHub CLI checksum mismatch.'
    }
    Expand-Archive -LiteralPath $archive -DestinationPath $cache -Force
}

function Invoke-ProjectGitHub {
    & $cli @args
    if ($LASTEXITCODE -ne 0) { throw 'GitHub CLI could not complete the command above.' }
}

& $cli auth status --hostname github.com
if ($LASTEXITCODE -ne 0) {
    Write-Host "Sign in to GitHub with an account that can run Actions in $repo."
    Invoke-ProjectGitHub auth login --hostname github.com --web --git-protocol https --skip-ssh-key
}
function Get-ProjectRun {
    Invoke-ProjectGitHub run list -R $repo --event workflow_dispatch --workflow ios.yml --branch main --limit 1 --json databaseId --jq '.[].databaseId'
}
$previous = Get-ProjectRun
Invoke-ProjectGitHub workflow run ios.yml -R $repo --ref main
Write-Host "https://github.com/$repo/actions"
$run = $null
for ($n = 0; $n -lt 24 -and !$run; $n++) {
    Start-Sleep -Seconds 5
    $candidate = Get-ProjectRun
    if ($candidate -and $candidate -ne $previous) { $run = $candidate }
}
if (!$run) { throw 'Build did not start. Check Actions on GitHub.' }
Invoke-ProjectGitHub run watch $run -R $repo --exit-status --interval 15
$destination = Join-Path $PSScriptRoot "dist\$run"
$file = Join-Path $destination 'burmalda.ai.ipa'
if (!(Test-Path -LiteralPath $file)) {
    Invoke-ProjectGitHub run download $run -R $repo --name burmalda-iphone --dir $destination
}
if (!(Test-Path -LiteralPath $file)) { throw 'IPA was not found in the artifact.' }
Write-Host "Unsigned IPA ready: $file" -ForegroundColor Green
Invoke-Item -LiteralPath $destination
