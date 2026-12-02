#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$DryRun,
    [switch]$NoPause,
    [switch]$Elevated
)

$ErrorActionPreference = 'Continue'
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
$prefix = $config.FirewallRulePrefix
if (-not $prefix) {
    Write-Host 'FirewallRulePrefix 为空，无法定位规则。' -ForegroundColor Red
    Wait-Exit
    exit 1
}

$isAdmin = Test-IsAdmin
$isPreview = $DryRun -or [bool]$WhatIfPreference

if (-not $isAdmin -and -not $isPreview) {
    if ($Elevated) {
        Write-Host '需要管理员权限才能删除 Windows 防火墙规则。' -ForegroundColor Red
        Wait-Exit
        exit 1
    }

    Write-Host '正在请求管理员权限（只用于删除防火墙规则）…' -ForegroundColor Yellow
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
Write-Host 'Claude Guard - 卸载防火墙规则' -ForegroundColor Cyan
Write-Host ''

$rules = @(Get-NetFirewallRule -DisplayName "$prefix*" -ErrorAction SilentlyContinue)
if ($rules.Count -eq 0) {
    Write-Host '没有找到 Claude Guard 防火墙规则。' -ForegroundColor Yellow
    Wait-Exit
    exit 0
}

if ($DryRun -or [bool]$WhatIfPreference) {
    Write-Host "[预览] 将删除 $($rules.Count) 条规则：" -ForegroundColor Yellow
    $rules | ForEach-Object { Write-Host "  $($_.DisplayName)" -ForegroundColor Gray }
    Wait-Exit
    exit 0
}

if (-not $PSCmdlet.ShouldProcess("$($rules.Count) 条规则", '删除 Claude Guard 防火墙规则')) {
    Wait-Exit
    exit 0
}

$removed = 0
foreach ($rule in $rules) {
    try {
        Remove-NetFirewallRule -Name $rule.Name -ErrorAction Stop
        $removed++
    } catch {
        Write-Host "删除失败：$($rule.DisplayName) - $($_.Exception.Message)" -ForegroundColor Red
    }
}

Write-Host "已删除 $removed / $($rules.Count) 条规则。" -ForegroundColor Green
Write-Host ''
Wait-Exit
