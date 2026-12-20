@echo off
rem Synedria - Export for Mac. Double-click = DRY RUN.
rem It only reads and prints the report: what would be packed for the other computer.
rem Nothing is copied, packed or changed. No password is asked.
rem The real run is started by hand, see the last lines that this window prints.
title Synedria - Export for Mac (dry run)
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0export-for-mac.ps1"
echo.
echo This was a DRY RUN. Nothing was copied or changed.
echo Real run, from a PowerShell window:
echo   powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0export-for-mac.ps1" -Execute
echo.
pause
