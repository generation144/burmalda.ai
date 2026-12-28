@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -File "%~dp0Build-iPhone.ps1"
if errorlevel 1 echo Build did not finish. Check the message above.
pause
