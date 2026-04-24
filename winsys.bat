@echo off
REM winsys launcher - double-click this file to run.
REM Bypasses execution policy for this session and lets winsys.ps1 self-elevate via UAC.

setlocal
set "SCRIPT_DIR=%~dp0"

where pwsh.exe >nul 2>&1
if %errorlevel%==0 (
    pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%winsys.ps1" %*
) else (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%winsys.ps1" %*
)
endlocal
