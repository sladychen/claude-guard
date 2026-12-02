#requires -Version 5.1
<#
.SYNOPSIS
    Claude Guard - a small Windows tray widget that watches Claude Code's
    outbound TCP connections and the health of a local proxy.

.DESCRIPTION
    Read-only by default. The optional firewall installer adds Windows Firewall
    rules; it never changes proxy, DNS, or network settings.

.PARAMETER Diagnose
    Run checks in the console without opening the widget. Does not write state.

.PARAMETER Json
    With -Diagnose, emit JSON instead of text.

.PARAMETER Force
    With -Diagnose, bypass the short-lived check cache.

.PARAMETER ConfigPath
    Use a specific config.ini instead of the one next to this script.
#>
[CmdletBinding()]
param(
    [int]$Delay = 0,
    [switch]$Diagnose,
    [switch]$Json,
    [switch]$Force,
    [string]$ConfigPath
)

$ErrorActionPreference = 'Continue'

if ($Delay -gt 0) { Start-Sleep -Seconds $Delay }

$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$modulePath = Join-Path $ScriptDir 'lib\ClaudeGuard.Core.psm1'
if (-not (Test-Path -LiteralPath $modulePath)) {
    Write-Error "找不到核心模块：$modulePath"
    exit 1
}

Import-Module -Name $modulePath -Force

$config = Get-GuardConfig -ScriptDir $ScriptDir -ConfigPath $ConfigPath
$configDir = Split-Path -Parent $config.ConfigPath
if (-not $configDir) { $configDir = $ScriptDir }
$statePath = Join-Path $configDir 'state.ini'
$state = Read-IniFile -Path $statePath

$expectedIP = $config.ExpectedIP
if (-not $expectedIP -and $state.ContainsKey('ExpectedIP')) {
    $expectedIP = [string]$state['ExpectedIP']
    if ($expectedIP -and -not (Test-IPAddress $expectedIP)) { $expectedIP = '' }
}

if ($Diagnose) {
    $snapshot = Get-GuardChecks -Config $config -ExpectedIP $expectedIP -Cache @{} -Force:$Force
    $overall = Get-OverallState -Checks $snapshot.Checks

    if ($Json) {
        $payload = [ordered]@{
            version = Get-GuardVersion
            overall = $overall
            configPath = $config.ConfigPath
            expectedIP = $expectedIP
            exitIP = $snapshot.ExitIp
            checks = @($snapshot.Checks.Values | ForEach-Object {
                [ordered]@{
                    key = $_.Key
                    label = $_.Label
                    ok = $_.Ok
                    text = $_.Text
                    severity = $_.Severity
                    detail = $_.Detail
                }
            })
            warnings = @($config.Warnings)
        }
        $payload | ConvertTo-Json -Depth 6
        exit 0
    }

    Write-Host ''
    Write-Host ("Claude Guard v{0}" -f (Get-GuardVersion)) -ForegroundColor Cyan
    Write-Host ("配置：{0}" -f $config.ConfigPath) -ForegroundColor DarkGray
    if ($config.ConfigCreated) { Write-Host '首次运行：已从 config.example.ini 生成 config.ini。' -ForegroundColor Yellow }
    Write-Host ''

    foreach ($check in $snapshot.Checks.Values) {
        $mark = if ($check.Ok) { '[OK]' } else { '[!!]' }
        $color = if ($check.Ok) { 'Green' } elseif ($check.Severity -eq 'leak') { 'Red' } else { 'Yellow' }
        Write-Host ("{0} {1,-10} {2}" -f $mark, $check.Label, $check.Text) -ForegroundColor $color
        if ($check.Detail) { Write-Host ("     {0}" -f $check.Detail) -ForegroundColor DarkGray }
    }

    if ($config.Warnings.Count -gt 0) {
        Write-Host ''
        Write-Host '配置警告：' -ForegroundColor Yellow
        foreach ($warning in $config.Warnings) { Write-Host ("  - {0}" -f $warning) -ForegroundColor Yellow }
    }

    Write-Host ''
    Write-Host ("总体状态：{0}" -f $overall) -ForegroundColor $(if ($overall -eq 'ok') { 'Green' } elseif ($overall -eq 'leak') { 'Red' } else { 'Yellow' })
    Write-Host ''
    exit 0
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

try {
    Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();' -Name 'GuardDpi' -Namespace 'GuardNative' -PassThru | Out-Null
    [GuardNative.GuardDpi]::SetProcessDPIAware() | Out-Null
} catch { }

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\ClaudeGuard', [ref]$createdNew)
if (-not $createdNew) {
    [System.Windows.Forms.MessageBox]::Show('Claude Guard 已经在运行。', 'Claude Guard', 'OK', 'Information') | Out-Null
    $mutex.Dispose()
    return
}

$fontName = 'Microsoft YaHei UI'
try {
    $installedFonts = (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }
    if ($installedFonts -notcontains $fontName) { $fontName = 'Segoe UI' }
} catch { $fontName = 'Segoe UI' }

$W = 280
$H = 104

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Claude Guard'
$form.AccessibleName = 'Claude Guard'
$form.FormBorderStyle = 'None'
$form.StartPosition = 'Manual'
$form.TopMost = $true
$form.ShowInTaskbar = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(10, 11, 15)
$form.Opacity = 0.9
$form.Size = New-Object System.Drawing.Size($W, $H)
$form.Font = New-Object System.Drawing.Font($fontName, 9)

$workingArea = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$defaultX = $workingArea.Right - $W - 12
$defaultY = $workingArea.Top + 96
$x = $defaultX
$y = $defaultY

$savedX = 0
$savedY = 0
if ($state.ContainsKey('WindowX') -and $state.ContainsKey('WindowY') -and
    [int]::TryParse([string]$state['WindowX'], [ref]$savedX) -and
    [int]::TryParse([string]$state['WindowY'], [ref]$savedY)) {
    $virtual = [System.Windows.Forms.SystemInformation]::VirtualScreen
    if ($savedX -ge $virtual.Left -and $savedX -le ($virtual.Right - 80) -and
        $savedY -ge $virtual.Top -and $savedY -le ($virtual.Bottom - 80)) {
        $x = $savedX
        $y = $savedY
    }
}
$form.Location = New-Object System.Drawing.Point($x, $y)

try {
    $radius = 12
    $shape = New-Object System.Drawing.Drawing2D.GraphicsPath
    $shape.AddArc(0, 0, $radius, $radius, 180, 90)
    $shape.AddArc($W - $radius, 0, $radius, $radius, 270, 90)
    $shape.AddArc($W - $radius, $H - $radius, $radius, $radius, 0, 90)
    $shape.AddArc(0, $H - $radius, $radius, $radius, 90, 90)
    $shape.CloseFigure()
    $form.Region = New-Object System.Drawing.Region($shape)
} catch { }

$C_OK = [System.Drawing.Color]::FromArgb(110, 220, 145)
$C_WARN = [System.Drawing.Color]::FromArgb(255, 190, 80)
$C_ORANGE = [System.Drawing.Color]::FromArgb(255, 160, 70)
$C_RED = [System.Drawing.Color]::FromArgb(255, 92, 92)
$C_DIM = [System.Drawing.Color]::FromArgb(150, 152, 160)

$lblMain = New-Object System.Windows.Forms.Label
$lblMain.AutoSize = $false
$lblMain.Location = New-Object System.Drawing.Point(14, 10)
$lblMain.Size = New-Object System.Drawing.Size(252, 26)
$lblMain.Font = New-Object System.Drawing.Font($fontName, 12, [System.Drawing.FontStyle]::Bold)
$lblMain.Text = '检查中…'
$lblMain.ForeColor = $C_DIM
$form.Controls.Add($lblMain)

$lblSub = New-Object System.Windows.Forms.Label
$lblSub.AutoSize = $false
$lblSub.Location = New-Object System.Drawing.Point(15, 40)
$lblSub.Size = New-Object System.Drawing.Size(252, 18)
$lblSub.Font = New-Object System.Drawing.Font($fontName, 8.5)
$lblSub.Text = ''
$lblSub.ForeColor = $C_DIM
$form.Controls.Add($lblSub)

$lblFoot = New-Object System.Windows.Forms.Label
$lblFoot.AutoSize = $false
$lblFoot.Location = New-Object System.Drawing.Point(15, 72)
$lblFoot.Size = New-Object System.Drawing.Size(252, 18)
$lblFoot.Font = New-Object System.Drawing.Font($fontName, 7.5)
$lblFoot.Text = '首次检查可能需要几秒…'
$lblFoot.ForeColor = [System.Drawing.Color]::FromArgb(120, 122, 132)
$form.Controls.Add($lblFoot)

$tip = New-Object System.Windows.Forms.ToolTip
$tip.AutoPopDelay = 40000
$tip.InitialDelay = 200
$tip.ReshowDelay = 100
$tip.SetToolTip($form, '检查中…')

$onDown = { param($sender, $eventArgs) if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) { $script:drag = $true; $script:dragPoint = $eventArgs.Location } }
$onMove = {
    param($sender, $eventArgs)
    if ($script:drag -and $script:dragPoint) {
        $point = $form.PointToScreen($eventArgs.Location)
        $form.Location = New-Object System.Drawing.Point(($point.X - $script:dragPoint.X), ($point.Y - $script:dragPoint.Y))
    }
}
$onUp = { param($sender, $eventArgs) $script:drag = $false }
foreach ($control in @($form, $lblMain, $lblSub, $lblFoot)) {
    $control.Add_MouseDown($onDown)
    $control.Add_MouseMove($onMove)
    $control.Add_MouseUp($onUp)
}

$script:drag = $false
$script:dragPoint = $null
$script:cfg = $config
$script:expectedIP = $expectedIP
$script:cache = @{}
$script:lastState = 'ok'
$script:lastSnapshot = $null

function Save-State {
    param([string]$Key, [string]$Value)
    try { Write-IniValue -Path $statePath -Key $Key -Value $Value } catch { }
}

function Save-WindowPosition {
    try {
        Write-IniValue -Path $statePath -Key 'WindowX' -Value ([string]$form.Location.X)
        Write-IniValue -Path $statePath -Key 'WindowY' -Value ([string]$form.Location.Y)
    } catch { }
}

function Get-DiagnosticText {
    if (-not $script:lastSnapshot) { return '尚未完成检查。' }
    $lines = @()
    foreach ($check in $script:lastSnapshot.Checks.Values) {
        $mark = if ($check.Ok) { '✓' } else { '✗' }
        $lines += ('{0} {1}  {2}' -f $mark, $check.Label, $check.Text)
        if ($check.Detail) { $lines += ('  {0}' -f $check.Detail) }
    }
    $lines += ''
    $lines += ('基准 IP: ' + $(if ($script:expectedIP) { $script:expectedIP } else { '(未设置)' }))
    $lines += ('配置: ' + $script:cfg.ConfigPath)
    $lines += ('版本: ' + (Get-GuardVersion))
    $lines += ('最后检查: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    return ($lines -join "`r`n")
}

function Update-Widget {
    try {
        $snapshot = Get-GuardChecks -Config $script:cfg -ExpectedIP $script:expectedIP -Cache $script:cache
        $overall = Get-OverallState -Checks $snapshot.Checks

        if ($script:cfg.AutoBaseline -and -not $script:expectedIP -and $snapshot.ExitIp -and
            $overall -notin @('leak', 'down')) {
            Save-State -Key 'ExpectedIP' -Value $snapshot.ExitIp
            $script:expectedIP = $snapshot.ExitIp
            $script:cache = @{}
            $snapshot = Get-GuardChecks -Config $script:cfg -ExpectedIP $script:expectedIP -Cache $script:cache -Force
            $overall = Get-OverallState -Checks $snapshot.Checks
        }

        $script:lastSnapshot = $snapshot
        $lines = @()
        foreach ($check in $snapshot.Checks.Values) {
            $mark = if ($check.Ok) { '✓' } else { '✗' }
            $lines += ('{0} {1}  {2}' -f $mark, $check.Label, $check.Text)
        }

        switch ($overall) {
            'leak' {
                $lblMain.Text = '✗  正在泄露！'
                $lblMain.ForeColor = $C_RED
                $lblSub.Text = 'Claude 有外部连接'
                $lblSub.ForeColor = $C_RED
                $lblFoot.Text = '立刻关闭 Claude Code'
            }
            'down' {
                $lblMain.Text = '⚠  代理已断开'
                $lblMain.ForeColor = $C_ORANGE
                $lblSub.Text = 'Claude 连不上 · 不泄露'
                $lblSub.ForeColor = $C_ORANGE
                $lblFoot.Text = '安全状态，重开 Clash'
            }
            'baseline' {
                $lblMain.Text = '⚠  未设基准'
                $lblMain.ForeColor = $C_WARN
                $lblSub.Text = '右键设置当前出口 IP'
                $lblSub.ForeColor = $C_WARN
                $lblFoot.Text = '确认代理正常后再设置'
            }
            'ip' {
                $lblMain.Text = '⚠  IP 异常'
                $lblMain.ForeColor = $C_WARN
                $lblSub.Text = '出口与基准不一致'
                $lblSub.ForeColor = $C_WARN
                $lblFoot.Text = $(if ($script:expectedIP) { "基准 $($script:expectedIP)" } else { '未设基准' })
            }
            'degrade' {
                $degraded = @($snapshot.Checks.Values | Where-Object { $_.Severity -eq 'degrade' } | ForEach-Object { $_.Label })
                $lblMain.Text = '⚠  防护降级'
                $lblMain.ForeColor = $C_WARN
                $lblSub.Text = ($degraded -join '、')
                $lblSub.ForeColor = $C_WARN
                $lblFoot.Text = '右键查看详情'
            }
            default {
                $lblMain.Text = '✓  安全'
                $lblMain.ForeColor = $C_OK
                $lblSub.Text = "$($snapshot.Checks.Count) 项全过 · 无法直连"
                $lblSub.ForeColor = $C_OK
                $footIp = [string]$snapshot.ExitIp
                if ($footIp.Length -gt 34) { $footIp = $footIp.Substring(0, 31) + '...' }
                $lblFoot.Text = $footIp
            }
        }

        $tooltipLines = @(
            ("Claude Guard v{0}" -f (Get-GuardVersion)),
            ("状态：{0}" -f $overall),
            ''
        ) + $lines

        if ($script:cfg.Warnings.Count -gt 0) {
            $tooltipLines += ''
            $tooltipLines += '配置警告：'
            $tooltipLines += @($script:cfg.Warnings | ForEach-Object { '  - ' + $_ })
        }

        if ($snapshot.Connections.Count -gt 0) {
            $tooltipLines += ''
            $tooltipLines += '外部连接：'
            $tooltipLines += @($snapshot.Connections | ForEach-Object { "  $($_.RemoteAddress):$($_.RemotePort)" } | Sort-Object -Unique)
        }

        $tooltipLines += ''
        $tooltipLines += ('基准 IP: ' + $(if ($script:expectedIP) { $script:expectedIP } else { '(未设置)' }))
        $tooltipLines += ('配置: ' + $script:cfg.ConfigPath)
        $tooltipLines += ('最后检查: ' + (Get-Date -Format 'HH:mm:ss'))
        $tip.SetToolTip($form, ($tooltipLines -join "`r`n"))

        if ($overall -ne 'ok' -and $script:lastState -eq 'ok') {
            try { [System.Media.SystemSounds]::Exclamation.Play() } catch { }
        }
        $script:lastState = $overall
    } catch {
        $lblMain.Text = '⚠  检查出错'
        $lblMain.ForeColor = $C_WARN
        $lblSub.Text = '把鼠标放上来查看错误'
        $lblSub.ForeColor = $C_WARN
        $lblFoot.Text = '右键可退出或重新加载'
        $tip.SetToolTip($form, ("检查失败：`r`n" + $_.Exception.Message + "`r`n`r`n配置：" + $script:cfg.ConfigPath))
    }
}

function Set-BaselineIP {
    $ip = Get-ExitIp -ServiceUrl $script:cfg.IpServiceUrl
    if (-not $ip) {
        [System.Windows.Forms.MessageBox]::Show('拿不到当前出口 IP。请先确认代理和网络正常，再试一次。', 'Claude Guard', 'OK', 'Warning') | Out-Null
        return
    }

    $message = "把当前出口 IP 设为基准？`r`n`r`n$ip`r`n`r`n请只在确认代理正常时设置。"
    if ($script:lastSnapshot -and $script:lastSnapshot.Connections.Count -gt 0) {
        $message += "`r`n`r`n警告：当前检测到 Claude 有外部连接，先处理泄露再设基准更安全。"
    }
    $answer = [System.Windows.Forms.MessageBox]::Show($message, 'Claude Guard', 'YesNo', 'Question')
    if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    Save-State -Key 'ExpectedIP' -Value $ip
    $script:expectedIP = $ip
    $script:cache = @{}
    Update-Widget
    [System.Windows.Forms.MessageBox]::Show("基准 IP 已设为`r`n$ip", 'Claude Guard', 'OK', 'Information') | Out-Null
}

function Reload-Config {
    try {
        $newConfig = Get-GuardConfig -ScriptDir $ScriptDir -ConfigPath $ConfigPath
        $newState = Read-IniFile -Path $statePath
        $newExpected = $newConfig.ExpectedIP
        if (-not $newExpected -and $newState.ContainsKey('ExpectedIP')) {
            $newExpected = [string]$newState['ExpectedIP']
            if ($newExpected -and -not (Test-IPAddress $newExpected)) { $newExpected = '' }
        }

        $script:cfg = $newConfig
        $script:expectedIP = $newExpected
        $script:cache = @{}
        $script:timer.Interval = [Math]::Max(2, $newConfig.RefreshSeconds) * 1000
        Update-Widget
    } catch {
        [System.Windows.Forms.MessageBox]::Show(("重新加载配置失败：`r`n" + $_.Exception.Message), 'Claude Guard', 'OK', 'Warning') | Out-Null
    }
}

function Copy-Diagnostics {
    try {
        $text = Get-DiagnosticText
        Set-Clipboard -Value $text
        [System.Windows.Forms.MessageBox]::Show('诊断信息已复制到剪贴板。', 'Claude Guard', 'OK', 'Information') | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show(("复制失败：`r`n" + $_.Exception.Message), 'Claude Guard', 'OK', 'Warning') | Out-Null
    }
}

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miCheck = $menu.Items.Add('立即检查')
$miCheck.Add_Click({ try { Update-Widget } catch { } })

$miBaseline = $menu.Items.Add('把当前 IP 设为基准')
$miBaseline.Add_Click({ try { Set-BaselineIP } catch { } })

$miReload = $menu.Items.Add('重新加载配置')
$miReload.Add_Click({ try { Reload-Config } catch { } })

$miOpen = $menu.Items.Add('打开配置文件')
$miOpen.Add_Click({
    try {
        if (-not (Test-Path -LiteralPath $script:cfg.ConfigPath)) {
            [System.Windows.Forms.MessageBox]::Show('配置文件不存在，请先重新加载配置。', 'Claude Guard', 'OK', 'Warning') | Out-Null
            return
        }
        Start-Process -FilePath 'notepad.exe' -ArgumentList ('"{0}"' -f $script:cfg.ConfigPath)
    } catch { }
})

$miCopy = $menu.Items.Add('复制诊断信息')
$miCopy.Add_Click({ try { Copy-Diagnostics } catch { } })

$miReset = $menu.Items.Add('放回右上角')
$miReset.Add_Click({
    try {
        $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $form.Location = New-Object System.Drawing.Point(($area.Right - $W - 12), ($area.Top + 96))
    } catch { }
})

$miExit = $menu.Items.Add('退出')
$miExit.Add_Click({ try { $form.Close() } catch { } })

$form.ContextMenuStrip = $menu
foreach ($control in @($lblMain, $lblSub, $lblFoot)) { $control.ContextMenuStrip = $menu }

$script:timer = New-Object System.Windows.Forms.Timer
$script:timer.Interval = [Math]::Max(2, $script:cfg.RefreshSeconds) * 1000
$script:timer.Add_Tick({ try { Update-Widget } catch { } })

$form.Add_Shown({
    try {
        $signature = @'
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
'@
        $native = Add-Type -MemberDefinition $signature -Name 'GuardWindow' -Namespace 'GuardNative' -PassThru
        $native::ShowWindow($form.Handle, 5) | Out-Null
        $native::SetWindowPos($form.Handle, [IntPtr](-1), 0, 0, 0, 0, 0x0003) | Out-Null
    } catch { }

    Update-Widget
    $script:timer.Start()
})

$form.Add_FormClosed({
    try { $script:timer.Stop() } catch { }
    Save-WindowPosition
})

try {
    [void]$form.ShowDialog()
} finally {
    try {
        if ($createdNew) { $mutex.ReleaseMutex() }
    } catch { }
    try { $mutex.Dispose() } catch { }
    try { $form.Dispose() } catch { }
}
