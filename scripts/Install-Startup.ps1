#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true)]
param([switch]$NoPause)

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $PSScriptRoot
$guardPath = Join-Path $scriptDir 'claude-guard.ps1'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName = 'ClaudeGuard'

if (-not (Test-Path -LiteralPath $guardPath)) {
    Write-Host "找不到 claude-guard.ps1：$guardPath" -ForegroundColor Red
    if (-not $NoPause) { Read-Host '按回车退出' | Out-Null }
    exit 1
}

$command = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Delay 25' -f $guardPath

Write-Host ''
Write-Host 'Claude Guard 开机自启' -ForegroundColor Cyan
Write-Host ("启动命令：{0}" -f $command) -ForegroundColor DarkGray
Write-Host ''

if ($PSCmdlet.ShouldProcess('HKCU Run', "设置 $runName 开机自启")) {
    if (-not (Test-Path $runKey)) { New-Item -Path $runKey -Force | Out-Null }
    New-ItemProperty -Path $runKey -Name $runName -Value $command -PropertyType String -Force | Out-Null
    Write-Host '[OK] 已设置开机自启。下次登录 Windows 后约 25 秒出现监控窗口。' -ForegroundColor Green
} else {
    Write-Host '[WhatIf] 未写入注册表。' -ForegroundColor Yellow
}

Write-Host ''
Write-Host '取消方法：双击 Disable-Autostart.bat，或运行 scripts\Uninstall-Startup.ps1。' -ForegroundColor DarkGray
Write-Host ''
if (-not $NoPause) { Read-Host '按回车退出' | Out-Null }
