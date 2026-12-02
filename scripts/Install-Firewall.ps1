#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$DryRun,
    [switch]$NoPause,
    [switch]$Elevated
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $PSScriptRoot
$modulePath = Join-Path $scriptDir 'lib\ClaudeGuard.Core.psm1'

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Wait-Exit {
    if (-not $NoPause) { Read-Host '按回车退出' | Out-Null }
}

if (-not (Test-Path -LiteralPath $modulePath)) {
    Write-Host "找不到核心模块：$modulePath" -ForegroundColor Red
    Wait-Exit
    exit 1
}

Import-Module -Name $modulePath -Force
$config = Get-GuardConfig -ScriptDir $scriptDir

$isAdmin = Test-IsAdmin
$isPreview = $DryRun -or [bool]$WhatIfPreference

if (-not $isAdmin -and -not $isPreview) {
    if ($Elevated) {
        Write-Host '需要管理员权限才能修改 Windows 防火墙。' -ForegroundColor Red
        Wait-Exit
        exit 1
    }

    Write-Host '正在请求管理员权限（只用于创建防火墙规则）…' -ForegroundColor Yellow
    try {
        $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), '-Elevated')
        if ($NoPause) { $arguments += '-NoPause' }
        $process = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $arguments -WorkingDirectory $scriptDir -PassThru -Wait
        exit $process.ExitCode
    } catch {
        Write-Host ("没有获得管理员权限：{0}" -f $_.Exception.Message) -ForegroundColor Red
        Wait-Exit
        exit 1
    }
}

Write-Host ''
Write-Host '=============================================' -ForegroundColor Cyan
Write-Host '  Claude Guard - 安装防火墙规则' -ForegroundColor Cyan
Write-Host '=============================================' -ForegroundColor Cyan
Write-Host ''

$processNames = @($config.ClaudeProcessName, 'claude') | Select-Object -Unique
$candidates = New-Object System.Collections.Generic.List[string]

foreach ($process in @(Get-Process -Name $processNames -ErrorAction SilentlyContinue)) {
    if ($process.Path) { $candidates.Add($process.Path) }
}

$knownPaths = @(
    (Join-Path $env:APPDATA 'npm\node_modules\@anthropic-ai\claude-code\bin\claude.exe'),
    (Join-Path $env:APPDATA 'npm\node_modules\@anthropic-ai\claude-code\node_modules\@anthropic-ai\claude-code-win32-x64\claude.exe'),
    (Join-Path $env:APPDATA 'npm\claude.exe'),
    (Join-Path $env:USERPROFILE '.local\bin\claude.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\claude\claude.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Claude\claude.exe'),
    (Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe')
)
foreach ($path in $knownPaths) {
    if (Test-Path -LiteralPath $path) { $candidates.Add($path) }
}

$searchRoots = @(
    (Join-Path $env:APPDATA 'npm\node_modules\@anthropic-ai'),
    (Join-Path $env:USERPROFILE '.local'),
    (Join-Path $env:LOCALAPPDATA 'Programs\claude'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Claude')
)
foreach ($root in $searchRoots) {
    if (Test-Path -LiteralPath $root) {
        foreach ($file in @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'claude.exe' -Depth 5 -ErrorAction SilentlyContinue | Select-Object -First 10)) {
            $candidates.Add($file.FullName)
        }
    }
}

$executables = @($candidates |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) -and ([System.IO.Path]::GetExtension($_) -eq '.exe') } |
    Sort-Object -Unique)

if ($executables.Count -eq 0) {
    Write-Host '没有找到 claude.exe。' -ForegroundColor Yellow
    Write-Host '请先安装并至少运行一次 Claude Code，然后再执行本脚本。' -ForegroundColor Yellow
    Write-Host ''
    Wait-Exit
    exit 1
}

Write-Host "找到 $($executables.Count) 个 claude.exe：" -ForegroundColor Green
foreach ($exe in $executables) { Write-Host "  $exe" -ForegroundColor Gray }
Write-Host ''

$prefix = $config.FirewallRulePrefix
if (-not $prefix) {
    Write-Host 'FirewallRulePrefix 为空，无法命名规则。请检查 config.ini。' -ForegroundColor Red
    Wait-Exit
    exit 1
}

$oldRules = @(Get-NetFirewallRule -DisplayName "$prefix*" -ErrorAction SilentlyContinue)
if ($oldRules.Count -gt 0) {
    if ($DryRun -or [bool]$WhatIfPreference) {
        Write-Host "[预览] 将清理 $($oldRules.Count) 条旧规则。" -ForegroundColor Yellow
    } else {
        foreach ($rule in $oldRules) {
            Remove-NetFirewallRule -Name $rule.Name -ErrorAction SilentlyContinue
        }
        Write-Host "已清理 $($oldRules.Count) 条旧规则。" -ForegroundColor Gray
    }
}

$remoteRanges = Get-BlockRemoteRanges
$created = 0
$index = 1
foreach ($exe in $executables) {
    $name = "$prefix $index"
    if ($DryRun -or [bool]$WhatIfPreference) {
        Write-Host "[预览] 将创建：$name -> $exe" -ForegroundColor Yellow
        $created++
        $index++
        continue
    }

    if (-not $PSCmdlet.ShouldProcess($exe, "创建防火墙规则 $name")) { continue }

    try {
        New-NetFirewallRule -DisplayName $name `
            -Direction Outbound -Action Block `
            -Program $exe `
            -RemoteAddress $remoteRanges `
            -Profile Any -Enabled True `
            -Description 'Claude Guard: allow only the local proxy for this executable' `
            -ErrorAction Stop | Out-Null
        Write-Host "  [OK] $name" -ForegroundColor Green
        $created++
        $index++
    } catch {
        Write-Host "  [FAIL] $name：$($_.Exception.Message)" -ForegroundColor Red
    }
}

Write-Host ''
if ($created -gt 0) {
    $proxyHost = if ($config.ProxyHost -and $config.ProxyHost -ne '0.0.0.0') { $config.ProxyHost } else { '127.0.0.1' }
    $proxyUrl = 'http://{0}:{1}' -f $proxyHost, $config.ProxyPort
    Write-Host "完成：$created 条规则。" -ForegroundColor Green
    Write-Host ''
    Write-Host 'Claude Code 现在只能访问本机代理。请确认环境变量：' -ForegroundColor Yellow
    Write-Host "  HTTPS_PROXY=$proxyUrl" -ForegroundColor White
    Write-Host "  HTTP_PROXY=$proxyUrl" -ForegroundColor White
    Write-Host '设置后请重开 Claude Code 终端。' -ForegroundColor DarkGray
    if ($proxyHost -ne '127.0.0.1') {
        Write-Host '注意：规则只放行 IPv4 127.0.0.0/8；代理需要监听 127.0.0.1。' -ForegroundColor Yellow
    }
} else {
    Write-Host '没有创建规则。' -ForegroundColor Yellow
}

Write-Host ''
Write-Host '卸载规则：双击 Uninstall-Firewall.bat，或运行 scripts\Uninstall-Firewall.ps1。' -ForegroundColor DarkGray
Write-Host ''
Wait-Exit
