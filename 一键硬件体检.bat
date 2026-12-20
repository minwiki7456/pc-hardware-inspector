@echo off
setlocal EnableExtensions
set "SELF_BAT=%~f0"
set "INSPECTOR_BASE_DIR=%~dp0"
set "PS_SCRIPT=%~dp0HardwareInspector.ps1"

if not exist "%PS_SCRIPT%" (
    echo [ERROR] HardwareInspector.ps1 not found in "%~dp0"
    pause
    exit /b 1
)

if /i "%~1"=="--elevated" goto :RUN_ELEVATED
if "%HWI_NO_ELEVATE%"=="1" goto :RUN_DIRECT
fltmc >nul 2>&1
if %errorlevel% equ 0 goto :RUN_DIRECT

if "%~1"=="" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { Start-Process -FilePath $env:SELF_BAT -ArgumentList '--elevated' -Verb RunAs -ErrorAction Stop } catch { exit 77 }"
    if %errorlevel% equ 77 goto :RUN_DIRECT
    exit /b 0
)

:RUN_DIRECT
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS_SCRIPT%" %*
exit /b %errorlevel%

:RUN_ELEVATED
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS_SCRIPT%"
exit /b %errorlevel%
