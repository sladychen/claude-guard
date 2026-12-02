#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true)]
param([switch]$NoPause)

$ErrorActionPreference = 'Continue'

$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName = 'ClaudeGuard'

Write-Host ''
Write-Host '取消 Claude Guard 开机自启' -ForegroundColor Cyan
Write-Host ''

if (Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue) {
    if ($PSCmdlet.ShouldProcess('HKCU Run', "删除 $runName")) {
        Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
        Write-Host '[OK] 已取消开机自启。' -ForegroundColor Green
    } else {
        Write-Host '[WhatIf] 未修改注册表。' -ForegroundColor Yellow
    }
} else {
    Write-Host '本来就没有设置 Claude Guard 开机自启。' -ForegroundColor Yellow
}

Write-Host ''
if (-not $NoPause) { Read-Host '按回车退出' | Out-Null }
