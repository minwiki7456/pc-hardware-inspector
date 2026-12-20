<#
.SYNOPSIS
    PC Hardware Inspector 构建、编码规范化、语法静态检查与 Release 便携包打包脚本
.PARAMETER Check
    CI 只读校验模式：检查 AST 语法、花引号隐患、ASCII 纯净度，以及单文件 .cmd 是否已同步最新源码。
.PARAMETER ReleaseOutDir
    可选。指定输出目录（如 dist），自动编译生成 GitHub Release 全套便携产物与 SHA256SUMS.txt。
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [string]$ReleaseOutDir = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$dir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { (Get-Location).Path }

$ps1Path       = Join-Path $dir "HardwareInspector.ps1"
$getPs1Path    = Join-Path $dir "get.ps1"
$batPath       = Join-Path $dir "Run-Inspector.bat"
$singleCmdPath = Join-Path $dir "PC-Hardware-Inspector-Portable.cmd"
$readmePath    = Join-Path $dir "README.md"
$licensePath   = Join-Path $dir "LICENSE"

if (-not (Test-Path -LiteralPath $ps1Path)) {
    throw "Missing core script: $ps1Path"
}

function Assert-PowerShellAstValid {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($FilePath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        $errMsg = ($parseErrors | ForEach-Object { $_.ToString() }) -join "`r`n"
        throw "PowerShell AST syntax error in ${FilePath}:`r`n$errMsg"
    }
}

function Assert-PureAscii {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -gt 127) {
            throw "Non-ASCII byte (0x$($bytes[$i].ToString('X2'))) found at offset $i in $FilePath (must be 7-bit pure ASCII)."
        }
    }
}

# 读取主脚本并剥离可能已存在的首字节 BOM 字符，统一 CRLF 换行
$ps1Content = [System.IO.File]::ReadAllText($ps1Path, [System.Text.Encoding]::UTF8)
if ($ps1Content.Length -gt 0 -and [int]$ps1Content[0] -eq 0xFEFF) {
    $ps1Content = $ps1Content.Substring(1)
}
$ps1Content = ($ps1Content -replace "`r?`n", "`r`n")

# 检查是否存在会破坏 Windows PowerShell 5.1 字符串分词的中文弯引号
$badChars = @([char]0x201C, [char]0x201D, [char]0x2018, [char]0x2019)
foreach ($bc in $badChars) {
    if ($ps1Content.IndexOf($bc) -ge 0) {
        if ($Check) {
            throw "Curly quote character U+$([int]$bc | ForEach-Object { $_.ToString('X4') }) detected in HardwareInspector.ps1! Replace with corner brackets to keep PowerShell 5.1 compatibility."
        }
        $ps1Content = $ps1Content.Replace([char]0x201C, [char]0x300C).Replace([char]0x201D, [char]0x300D).Replace([char]0x2018, [char]0x300E).Replace([char]0x2019, [char]0x300F)
        break
    }
}

# 提取语义化版本号 $ToolVersion
$toolVer = "1.0.0"
if ($ps1Content -match '\$ToolVersion\s*=\s*"([^"]+)"') {
    $toolVer = $Matches[1]
}

# 单文件便携版 .cmd 的纯 ASCII 引导头 (无 BOM，cmd.exe 100% 兼容所有语言区域)
$cmdHeader = @'
@echo off
setlocal EnableExtensions
set "SELF_CMD=%~f0"
set "INSPECTOR_BASE_DIR=%~dp0"

if /i "%~1"=="--elevated" goto :RUN_PAYLOAD
if "%HWI_NO_ELEVATE%"=="1" goto :RUN_PAYLOAD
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
$cmdHeader  = ($cmdHeader -replace "`r?`n", "`r`n")
$fullSingle = $cmdHeader + "`r`n" + $ps1Content

if ($Check) {
    Write-Output "[CHECK] Validating pure-ASCII filenames & PowerShell AST syntax..."
    foreach ($item in @(Get-ChildItem -LiteralPath $dir -Force | Where-Object { $_.Name -ne ".git" })) {
        foreach ($ch in $item.Name.ToCharArray()) {
            if ([int]$ch -gt 127) {
                throw "Non-ASCII filename detected in repository root: '$($item.Name)'. Keep all filenames pure ASCII."
            }
        }
    }
    Assert-PowerShellAstValid -FilePath $ps1Path
    Assert-PowerShellAstValid -FilePath $PSCommandPath
    if (Test-Path -LiteralPath $getPs1Path) {
        Assert-PowerShellAstValid -FilePath $getPs1Path
        Assert-PureAscii -FilePath $getPs1Path
        Write-Output "[CHECK] get.ps1 AST & 7-bit ASCII check passed."
    }
    if (Test-Path -LiteralPath $batPath) {
        Assert-PureAscii -FilePath $batPath
        Write-Output "[CHECK] Run-Inspector.bat 7-bit ASCII check passed."
    }
    # 检查主脚本是否有 UTF-8 BOM
    $rawPs1Bytes = [System.IO.File]::ReadAllBytes($ps1Path)
    if ($rawPs1Bytes.Length -lt 3 -or $rawPs1Bytes[0] -ne 0xEF -or $rawPs1Bytes[1] -ne 0xBB -or $rawPs1Bytes[2] -ne 0xBF) {
        throw "HardwareInspector.ps1 is missing UTF-8 BOM (EF BB BF), required by Windows PowerShell 5.1!"
    }
    # 检查单文件 .cmd 是否无 BOM 且与主脚本一致
    if (-not (Test-Path -LiteralPath $singleCmdPath)) {
        throw "Single-file portable edition is missing: $singleCmdPath"
    }
    $rawCmdBytes = [System.IO.File]::ReadAllBytes($singleCmdPath)
    if ($rawCmdBytes.Length -ge 3 -and $rawCmdBytes[0] -eq 0xEF -and $rawCmdBytes[1] -eq 0xBB -and $rawCmdBytes[2] -eq 0xBF) {
        throw "Single-file .cmd must NOT start with UTF-8 BOM (breaks cmd.exe line 1)."
    }
    $expectedBytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($fullSingle)
    $actualHash    = [BitConverter]::ToString(([Security.Cryptography.SHA256]::Create()).ComputeHash($rawCmdBytes)).Replace("-", "")
    $expectedHash  = [BitConverter]::ToString(([Security.Cryptography.SHA256]::Create()).ComputeHash($expectedBytes)).Replace("-", "")
    if ($actualHash -ne $expectedHash) {
        throw "Single-file .cmd is out of sync with HardwareInspector.ps1! Run .\Build-SingleFile.ps1 to rebuild."
    }
    Write-Output "[CHECK] All checks passed for PC Hardware Inspector v$toolVer."
    return
}

# 1. 写入 UTF-8 with BOM 的 HardwareInspector.ps1
[System.IO.File]::WriteAllText($ps1Path, $ps1Content, (New-Object System.Text.UTF8Encoding($true)))

# 2. 规范化 Run-Inspector.bat (纯 ASCII 无 BOM + CRLF)
if (Test-Path -LiteralPath $batPath) {
    $batContent = [System.IO.File]::ReadAllText($batPath, [System.Text.Encoding]::ASCII)
    $batContent = ($batContent -replace "`r?`n", "`r`n")
    [System.IO.File]::WriteAllText($batPath, $batContent, [System.Text.Encoding]::ASCII)
    Assert-PureAscii -FilePath $batPath
}

# 3. 规范化 get.ps1 (纯 ASCII 无 BOM + CRLF)
if (Test-Path -LiteralPath $getPs1Path) {
    $getContent = [System.IO.File]::ReadAllText($getPs1Path, [System.Text.Encoding]::ASCII)
    $getContent = ($getContent -replace "`r?`n", "`r`n")
    [System.IO.File]::WriteAllText($getPs1Path, $getContent, [System.Text.Encoding]::ASCII)
    Assert-PureAscii -FilePath $getPs1Path
    Assert-PowerShellAstValid -FilePath $getPs1Path
}

# 4. 生成单文件便携版 .cmd (UTF-8 无 BOM + CRLF)
[System.IO.File]::WriteAllText($singleCmdPath, $fullSingle, (New-Object System.Text.UTF8Encoding($false)))

# 5. 语法自检
Assert-PowerShellAstValid -FilePath $ps1Path

Write-Output "Built successfully (v$toolVer):"
Write-Output " - $ps1Path (UTF-8 with BOM)"
Write-Output " - $singleCmdPath (Single-file UTF-8 no-BOM polyglot)"

# 6. 可选：构建 GitHub Release 完整便携分发目录 (含中英文单文件版、独立 ps1、完整 ZIP 包与 SHA256SUMS.txt)
if (-not [string]::IsNullOrWhiteSpace($ReleaseOutDir)) {
    $outFull = if ([System.IO.Path]::IsPathRooted($ReleaseOutDir)) { $ReleaseOutDir } else { Join-Path $dir $ReleaseOutDir }
    if (Test-Path -LiteralPath $outFull) {
        Remove-Item -LiteralPath $outFull -Recurse -Force
    }
    New-Item -ItemType Directory -Path $outFull -Force | Out-Null

    $enCmdOut  = Join-Path $outFull "PC-Hardware-Inspector-Portable.cmd"
    $ps1Out    = Join-Path $outFull "HardwareInspector.ps1"
    $zipName   = "PC-Hardware-Inspector-v${toolVer}.zip"
    $zipOut    = Join-Path $outFull $zipName
    $shaOut    = Join-Path $outFull "SHA256SUMS.txt"

    Copy-Item -LiteralPath $singleCmdPath -Destination $enCmdOut -Force
    Copy-Item -LiteralPath $ps1Path       -Destination $ps1Out   -Force

    $stageDir = Join-Path $outFull "_zip_stage"
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    foreach ($f in @($singleCmdPath, $batPath, $ps1Path, $getPs1Path, $readmePath, $licensePath)) {
        if (Test-Path -LiteralPath $f) {
            Copy-Item -LiteralPath $f -Destination (Join-Path $stageDir ([System.IO.Path]::GetFileName($f))) -Force
        }
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipOut)
    Remove-Item -LiteralPath $stageDir -Recurse -Force

    $shaLines = @()
    foreach ($artifact in @($enCmdOut, $ps1Out, $zipOut)) {
        $h = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
        $fn = [System.IO.Path]::GetFileName($artifact)
        $shaLines += "$h  $fn"
    }
    [System.IO.File]::WriteAllText($shaOut, (($shaLines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))

    Write-Output "Release bundle generated in: $outFull"
    foreach ($l in $shaLines) { Write-Output "  [SHA256] $l" }
}
