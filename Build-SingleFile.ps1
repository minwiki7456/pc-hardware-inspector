# 将 HardwareInspector.ps1 规范化为 UTF-8 with BOM (兼容 Win10/11 PowerShell 5.1)
# 并打包生成可单文件拷入 U 盘 / 微信发送的《一键硬件体检_单文件便携版.cmd》
$ErrorActionPreference = "Stop"
$dir = $PSScriptRoot
if (-not $dir) { $dir = "C:\Users\Mew2\.gemini\antigravity\scratch\pc-hardware-inspector" }

$ps1Path = Join-Path $dir "HardwareInspector.ps1"
$batPath = Join-Path $dir "一键硬件体检.bat"
$singleCmdPath = Join-Path $dir "一键硬件体检_单文件便携版.cmd"

# 1. 确保 HardwareInspector.ps1 为 UTF-8 with BOM + CRLF
$ps1Content = [System.IO.File]::ReadAllText($ps1Path, [System.Text.Encoding]::UTF8)
$ps1Content = ($ps1Content -replace "`r?`n", "`r`n")
[System.IO.File]::WriteAllText($ps1Path, $ps1Content, (New-Object System.Text.UTF8Encoding($true)))

# 2. 确保 一键硬件体检.bat 为纯 ASCII (无 BOM) + CRLF，避免 cmd.exe 第一行 BOM 报错
$batContent = [System.IO.File]::ReadAllText($batPath, [System.Text.Encoding]::ASCII)
$batContent = ($batContent -replace "`r?`n", "`r`n")
[System.IO.File]::WriteAllText($batPath, $batContent, [System.Text.Encoding]::ASCII)

# 3. 生成单文件便携版 .cmd (头部纯 ASCII 无 BOM 供 cmd.exe 执行，尾部明文 UTF-8 载荷供 PowerShell 读取)
$cmdHeader = @'
@echo off
setlocal EnableExtensions
set "SELF_CMD=%~f0"
set "INSPECTOR_BASE_DIR=%~dp0"

if /i "%~1"=="--elevated" goto :RUN_PAYLOAD
fltmc >nul 2>&1
if %errorlevel% equ 0 goto :RUN_PAYLOAD

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { Start-Process -FilePath $env:SELF_CMD -ArgumentList '--elevated' -Verb RunAs -ErrorAction Stop } catch { exit 77 }"
if %errorlevel% equ 77 goto :RUN_PAYLOAD
exit /b 0

:RUN_PAYLOAD
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$raw = [System.IO.File]::ReadAllText($env:SELF_CMD, [System.Text.Encoding]::UTF8); $m = '# === ' + 'POWERSHELL_PAYLOAD_BEGIN ==='; $i = $raw.IndexOf($m); if ($i -lt 0) { Write-Error 'Payload missing'; exit 1 }; $code = $raw.Substring($i + $m.Length).TrimStart(); $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('HwInspector_' + [Guid]::NewGuid().ToString('N') + '.ps1'); try { [System.IO.File]::WriteAllText($tmp, $code, (New-Object System.Text.UTF8Encoding($true))); & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tmp } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }"
exit /b %errorlevel%

# === POWERSHELL_PAYLOAD_BEGIN ===
'@
$cmdHeader = ($cmdHeader -replace "`r?`n", "`r`n")
$fullSingle = $cmdHeader + "`r`n" + $ps1Content
# 注意：UTF8Encoding($false) = UTF-8 无 BOM，确保 cmd.exe 第一行 @echo off 100% 兼容所有 Win10/11 语言环境
[System.IO.File]::WriteAllText($singleCmdPath, $fullSingle, (New-Object System.Text.UTF8Encoding($false)))

Write-Output "Built successfully:"
Write-Output " - $ps1Path (UTF-8 with BOM)"
Write-Output " - $batPath (ASCII CRLF)"
Write-Output " - $singleCmdPath (Single-file UTF-8 no-BOM polyglot)"
