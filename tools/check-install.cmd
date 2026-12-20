@echo off
rem Synedria - shows what Synedria installed on this computer. Read only.
title Synedria check
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0check-install.ps1" %*
echo.
pause
