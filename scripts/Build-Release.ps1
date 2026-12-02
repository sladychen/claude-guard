#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Version
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$modulePath = Join-Path $root 'lib\ClaudeGuard.Core.psm1'

Import-Module -Name $modulePath -Force
if (-not $Version) { $Version = Get-GuardVersion }

$dist = Join-Path $root 'dist'
$stage = Join-Path $dist "claude-guard-v$Version"
$zip = Join-Path $dist "claude-guard-v$Version.zip"

if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null

$files = @(
    'claude-guard.ps1',
    'config.example.ini',
    'README.md',
    'LICENSE',
    'CHANGELOG.md',
    'CONTRIBUTING.md',
    'SECURITY.md'
)
foreach ($file in $files) {
    $source = Join-Path $root $file
    if (-not (Test-Path -LiteralPath $source)) { throw "Missing release file: $file" }
    Copy-Item -LiteralPath $source -Destination $stage
}

$dirs = @('lib', 'scripts', 'docs')
foreach ($dir in $dirs) {
    $source = Join-Path $root $dir
    if (-not (Test-Path -LiteralPath $source)) { throw "Missing release directory: $dir" }
    Copy-Item -LiteralPath $source -Destination $stage -Recurse
}

# Keep source-only build tooling out of the release zip.
$buildScript = Join-Path $stage 'scripts\Build-Release.ps1'
if (Test-Path -LiteralPath $buildScript) { Remove-Item -LiteralPath $buildScript -Force }

$launchers = @(
    'Start-ClaudeGuard.bat',
    'Diagnose.bat',
    'Install-Firewall.bat',
    'Uninstall-Firewall.bat',
    'Enable-Autostart.bat',
    'Disable-Autostart.bat'
)
foreach ($launcher in $launchers) {
    $source = Join-Path $root $launcher
    if (-not (Test-Path -LiteralPath $source)) { throw "Missing launcher: $launcher" }
    Copy-Item -LiteralPath $source -Destination $stage
}

foreach ($forbidden in @('config.ini', 'state.ini')) {
    $path = Join-Path $stage $forbidden
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
}

if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal

$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
$hashFile = "$zip.sha256"
[System.IO.File]::WriteAllText($hashFile, ("{0}  {1}`r`n" -f $hash, (Split-Path -Leaf $zip)), (New-Object System.Text.UTF8Encoding($false)))

Write-Host ''
Write-Host "Release: $zip" -ForegroundColor Green
Write-Host ("Size: {0:N0} bytes" -f (Get-Item -LiteralPath $zip).Length) -ForegroundColor DarkGray
Write-Host "SHA256: $hash" -ForegroundColor DarkGray
Write-Host ''
