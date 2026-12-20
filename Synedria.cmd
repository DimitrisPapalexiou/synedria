@echo off
rem Synedria - double-click to start. Opens http://localhost:4747/ in your browser.
title Synedria
cd /d "%~dp0"
rem Takes the new version from GitHub first (only a clean git clone on main; never blocks the start).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\tools\self-update.ps1" & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\server.ps1" %* & (if errorlevel 1 pause) & exit /b
