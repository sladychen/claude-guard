@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Install-Firewall.ps1"
if errorlevel 1 pause
exit /b 0
