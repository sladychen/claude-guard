#requires -Version 5.1
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$modulePath = Join-Path $root 'lib\ClaudeGuard.Core.psm1'
Import-Module -Name $modulePath -Force

$script:Failures = 0
$script:Checks = 0

function Assert-True {
    param([bool]$Condition, [string]$Message)
    $script:Checks++
    if (-not $Condition) {
        $script:Failures++
        Write-Host "FAIL: $Message" -ForegroundColor Red
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    $script:Checks++
    if ($Expected -ne $Actual) {
        $script:Failures++
        Write-Host "FAIL: $Message (expected '$Expected', got '$Actual')" -ForegroundColor Red
    }
}

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('claude-guard-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp -Force | Out-Null

try {
    Assert-True (Test-IPAddress '1.2.3.4') 'IPv4 should be valid'
    Assert-True (Test-IPAddress '2001:db8::1') 'IPv6 should be valid'
    Assert-True (-not (Test-IPAddress '999.1.1.1')) 'Invalid IPv4 should fail'
    Assert-True (-not (Test-IPAddress 'hello')) 'Text should fail'

    Assert-True (Test-IsLoopbackAddress '127.0.0.1') '127.0.0.1 should be loopback'
    Assert-True (Test-IsLoopbackAddress '127.10.20.30') '127/8 should be loopback'
    Assert-True (Test-IsLoopbackAddress '::1') '::1 should be loopback'
    Assert-True (Test-IsLoopbackAddress '0.0.0.0') '0.0.0.0 should be local'
    Assert-True (-not (Test-IsLoopbackAddress '8.8.8.8')) '8.8.8.8 should be external'

    Assert-True (ConvertTo-GuardBoolean '1' $false) '1 should be true'
    Assert-True (-not (ConvertTo-GuardBoolean '0' $true)) '0 should be false'
    Assert-True (ConvertTo-GuardBoolean 'yes' $false) 'yes should be true'
    Assert-True (-not (ConvertTo-GuardBoolean 'nonsense' $false)) 'invalid should use default'

    Assert-True (Test-FirewallRangeSet -RemoteAddress (Get-BlockRemoteRanges)) 'Expected firewall ranges should validate'
    Assert-True (-not (Test-FirewallRangeSet -RemoteAddress @('Any'))) 'Any should not validate'
    Assert-True (-not (Test-FirewallRangeSet -RemoteAddress @('0.0.0.1-126.255.255.255'))) 'Incomplete ranges should not validate'

    $iniPath = Join-Path $temp 'sample.ini'
    @'
; comment
[general]
ProxyPort = 7897
Name=hello world
'@ | Set-Content -LiteralPath $iniPath -Encoding UTF8
    $ini = Read-IniFile -Path $iniPath
    Assert-Equal '7897' $ini['ProxyPort'] 'INI should parse values'
    Assert-Equal 'hello world' $ini['Name'] 'INI should preserve spaces in values'

    $configDir = Join-Path $temp 'config-default'
    New-Item -ItemType Directory -Path $configDir -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'config.example.ini') -Destination (Join-Path $configDir 'config.example.ini')
    $config = Get-GuardConfig -ScriptDir $configDir
    Assert-True (Test-Path -LiteralPath (Join-Path $configDir 'config.ini')) 'config.ini should be created from example'
    Assert-Equal 7897 $config.ProxyPort 'Default proxy port should be 7897'
    Assert-Equal '127.0.0.1' $config.ProxyHost 'Default proxy host should be 127.0.0.1'
    Assert-True $config.CheckFirewall 'Firewall check should default on'
    Assert-Equal 0 $config.Warnings.Count 'Default config should have no warnings'

    $invalidDir = Join-Path $temp 'config-invalid'
    New-Item -ItemType Directory -Path $invalidDir -Force | Out-Null
    @'
ProxyPort=abc
RefreshSeconds=1
ExpectedIP=not-an-ip
IpServiceUrl=ftp://example.com/ip
CheckTun=0
'@ | Set-Content -LiteralPath (Join-Path $invalidDir 'config.ini') -Encoding UTF8
    $invalid = Get-GuardConfig -ScriptDir $invalidDir
    Assert-Equal 7897 $invalid.ProxyPort 'Invalid port should fall back'
    Assert-Equal 5 $invalid.RefreshSeconds 'Invalid refresh should fall back'
    Assert-Equal '' $invalid.ExpectedIP 'Invalid IP should be dropped'
    Assert-True ($invalid.Warnings.Count -ge 3) 'Invalid config should produce warnings'

    $statePath = Join-Path $temp 'state.ini'
    Write-IniValue -Path $statePath -Key 'ExpectedIP' -Value '203.0.113.7'
    Write-IniValue -Path $statePath -Key 'WindowX' -Value '100'
    $state = Read-IniFile -Path $statePath
    Assert-Equal '203.0.113.7' $state['ExpectedIP'] 'State should persist ExpectedIP'
    Assert-Equal '100' $state['WindowX'] 'State should preserve other keys'

    $missing = Get-ClaudeExternalConnections -ProcessName 'claude_guard_missing_test'
    Assert-True $missing.Ok 'Missing Claude process should be a successful check'
    Assert-Equal 0 $missing.ProcessCount 'Missing Claude process count should be zero'
    Assert-Equal 0 $missing.Connections.Count 'Missing Claude process should have no connections'

    $fakeChecks = [ordered]@{
        ok = [pscustomobject]@{ Severity = 'ok' }
        degrade = [pscustomobject]@{ Severity = 'degrade' }
        leak = [pscustomobject]@{ Severity = 'leak' }
    }
    Assert-Equal 'leak' (Get-OverallState -Checks $fakeChecks) 'Leak should take priority over degrade'

    $version = Get-GuardVersion
    Assert-True (-not [string]::IsNullOrWhiteSpace($version)) 'Version should not be empty'
}
finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
if ($script:Failures -gt 0) {
    Write-Host "$($script:Failures) of $($script:Checks) checks failed." -ForegroundColor Red
    exit 1
}

Write-Host "All $($script:Checks) checks passed." -ForegroundColor Green
exit 0
