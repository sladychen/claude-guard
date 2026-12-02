#requires -Version 5.1
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$files = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
    $_.Extension -in @('.ps1', '.psm1') -and
    $_.FullName -notmatch '\\backup\\' -and
    $_.FullName -notmatch '\\dist\\'
})
$errors = @()
$missingBom = @()

foreach ($file in $files) {
    $tokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors) {
        $errors += $parseErrors
        Write-Host "SYNTAX: $($file.FullName)" -ForegroundColor Red
        $parseErrors | ForEach-Object { Write-Host ("  line {0}: {1}" -f $_.Extent.StartLineNumber, $_.Message) -ForegroundColor Red }
    }

    if ($file.Extension -in @('.ps1', '.psm1')) {
        $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
        if ($bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) {
            $missingBom += $file.FullName
        }
    }
}

if ($missingBom.Count -gt 0) {
    Write-Host 'PowerShell files without UTF-8 BOM:' -ForegroundColor Red
    $missingBom | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
}

$forbidden = @(
    ('23.137' + '.228.238'),
    ('D:' + '\slady'),
    ('C:\Users\' + '75975')
)
$textFiles = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
    $_.FullName -notmatch '\\\.git\\' -and
    $_.FullName -notmatch '\\dist\\' -and
    $_.Name -notin @('config.ini', 'state.ini') -and
    $_.Extension -in @('.ps1', '.psm1', '.bat', '.ini', '.md', '.yml', '.yaml')
})
$leaks = @()
foreach ($file in $textFiles) {
    $content = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    foreach ($needle in $forbidden) {
        if ($content -and $content.Contains($needle)) { $leaks += "$($file.FullName): $needle" }
    }
}

if ($leaks.Count -gt 0) {
    Write-Host 'Personal or machine-specific strings found:' -ForegroundColor Red
    $leaks | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
}

if ($errors.Count -gt 0 -or $missingBom.Count -gt 0 -or $leaks.Count -gt 0) {
    Write-Host ''
    Write-Host 'Syntax check failed.' -ForegroundColor Red
    exit 1
}

Write-Host "Parsed $($files.Count) PowerShell files; all have UTF-8 BOM; no personal paths found." -ForegroundColor Green
exit 0
