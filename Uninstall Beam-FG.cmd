@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0manager\Beam-FG-Manager.ps1" -Action Uninstall
pause

