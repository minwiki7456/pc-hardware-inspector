<#
.SYNOPSIS
    PC Hardware Inspector - Online Bootstrap Launcher (MAS-style irm | iex)
.DESCRIPTION
    Pure 7-bit ASCII bootstrap script for Windows 10 / Windows 11 (PowerShell 5.1 & 7+).
    Usage (One-liner):
        irm https://raw.githubusercontent.com/minwiki7456/pc-hardware-inspector/main/get.ps1 | iex
    Usage (With parameters):
        & ([ScriptBlock]::Create((irm https://raw.githubusercontent.com/minwiki7456/pc-hardware-inspector/main/get.ps1))) -ExportJson -IncludeUsb
#>
[CmdletBinding()]
param(
    [string]$OutputDir = "",
    [string]$Ref = "",
    [switch]$ExportJson,
    [switch]$IncludeUsb,
    [switch]$NoHtml,
    [switch]$NoOpen,
    [switch]$NoPause,
    [switch]$NoFeedback,
    [switch]$NoElevate
)

$ErrorActionPreference = "Stop"

if ($env:OS -ne "Windows_NT") {
    Write-Host "[ERROR] PC Hardware Inspector requires Windows 10 / Windows 11." -ForegroundColor Red
    return
}

# Ensure TLS 1.2 is enabled for older Windows 10 PowerShell 5.1 builds
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
} catch {}

$repoSlug = "minwiki7456/pc-hardware-inspector"
$urls = @()
if (-not [string]::IsNullOrWhiteSpace($Ref)) {
    $urls += "https://raw.githubusercontent.com/$repoSlug/$Ref/HardwareInspector.ps1"
} else {
    $urls += "https://github.com/$repoSlug/releases/latest/download/HardwareInspector.ps1"
    $urls += "https://raw.githubusercontent.com/$repoSlug/main/HardwareInspector.ps1"
}

Write-Host ""
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host "  PC Hardware Inspector - Downloading latest inspection engine..." -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan

$scriptText = $null
$lastErr = $null

foreach ($u in $urls) {
    try {
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add("User-Agent", "PC-Hardware-Inspector-Bootstrap/1.0")
        $rawBytes = $wc.DownloadData($u)
        if ($null -eq $rawBytes -or $rawBytes.Length -lt 4096) {
            throw "Downloaded payload too small."
        }
        $decoded = [System.Text.Encoding]::UTF8.GetString($rawBytes)
        if ($decoded.Length -gt 0 -and [int]$decoded[0] -eq 0xFEFF) {
            $decoded = $decoded.Substring(1)
        }
        # Verify payload signature to guard against captive Wi-Fi portal HTML pages
        if (-not ($decoded.Contains('$ToolName') -and $decoded.Contains('NvmeNative'))) {
            throw "Payload signature mismatch (possible captive network portal)."
        }
        $scriptText = $decoded
        Write-Host "[OK] Loaded engine from: $u" -ForegroundColor Green
        break
    } catch {
        $lastErr = $_.Exception.Message
    }
}

if ([string]::IsNullOrWhiteSpace($scriptText)) {
    Write-Host "[ERROR] Failed to download HardwareInspector.ps1: $lastErr" -ForegroundColor Red
    Write-Host "Offline alternative: Download the single-file portable .cmd from:" -ForegroundColor Yellow
    Write-Host "  https://github.com/$repoSlug/releases/latest" -ForegroundColor White
    return
}

# Resolve safe output directory (avoid dumping reports into C:\Windows\System32 or %TEMP%)
$resolvedOutDir = $OutputDir
if ([string]::IsNullOrWhiteSpace($resolvedOutDir)) {
    $cwd = (Get-Location).Path
    $winDir = if ($env:WINDIR) { $env:WINDIR.TrimEnd('\') } else { "C:\Windows" }
    $tmpRoot = ([System.IO.Path]::GetTempPath()).TrimEnd('\')
    if (-not $cwd.StartsWith($winDir, [System.StringComparison]::OrdinalIgnoreCase) -and
        -not $cwd.StartsWith($tmpRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        $resolvedOutDir = $cwd
    } else {
        $desk = [Environment]::GetFolderPath("Desktop")
        $resolvedOutDir = if (-not [string]::IsNullOrWhiteSpace($desk)) { $desk } else { $cwd }
    }
}

# Write UTF-8 with BOM temp script so Windows PowerShell 5.1 parses Unicode literals cleanly
$tmpScript = Join-Path ([System.IO.Path]::GetTempPath()) ("PCHardwareInspector_" + [Guid]::NewGuid().ToString("N") + ".ps1")
$normalizedText = ($scriptText -replace "`r?`n", "`r`n")
[System.IO.File]::WriteAllText($tmpScript, $normalizedText, (New-Object System.Text.UTF8Encoding($true)))

function Test-CurrentIsAdmin {
    try {
        $wid = [Security.Principal.WindowsIdentity]::GetCurrent()
        $wp  = New-Object Security.Principal.WindowsPrincipal($wid)
        return $wp.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

$isAdmin = Test-CurrentIsAdmin

# Build parameter splat for in-process execution
$invokeParams = @{ OutputDir = $resolvedOutDir }
if ($ExportJson) { $invokeParams["ExportJson"] = $true }
if ($IncludeUsb) { $invokeParams["IncludeUsb"] = $true }
if ($NoHtml)     { $invokeParams["NoHtml"]     = $true }
if ($NoOpen)     { $invokeParams["NoOpen"]     = $true }
if ($NoPause)    { $invokeParams["NoPause"]    = $true }
if ($NoFeedback) { $invokeParams["NoFeedback"] = $true }

if (-not $isAdmin -and -not $NoElevate) {
    Write-Host "[INFO] Requesting Administrator privileges via UAC (click No to continue in standard mode)..." -ForegroundColor Yellow
    $flagParts = @()
    if ($ExportJson) { $flagParts += "-ExportJson" }
    if ($IncludeUsb) { $flagParts += "-IncludeUsb" }
    if ($NoHtml)     { $flagParts += "-NoHtml" }
    if ($NoOpen)     { $flagParts += "-NoOpen" }
    if ($NoPause)    { $flagParts += "-NoPause" }
    if ($NoFeedback) { $flagParts += "-NoFeedback" }
    $safeTmp = $tmpScript.Replace("'", "''")
    $safeOut = $resolvedOutDir.Replace("'", "''")
    $flagStr = ($flagParts -join " ")
    $childCmd = "try { & '$safeTmp' -OutputDir '$safeOut' $flagStr } finally { Remove-Item -LiteralPath '$safeTmp' -Force -ErrorAction SilentlyContinue }"
    $elevatedLaunched = $false
    try {
        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $childCmd) -ErrorAction Stop | Out-Null
        $elevatedLaunched = $true
        Write-Host "[OK] Launched in elevated Administrator window. Report will be saved to: $resolvedOutDir" -ForegroundColor Green
    } catch {
        Write-Host "[INFO] UAC elevation canceled or unavailable; running in current session..." -ForegroundColor Yellow
    }
    if ($elevatedLaunched) {
        return
    }
}

try {
    & $tmpScript @invokeParams
} finally {
    Remove-Item -LiteralPath $tmpScript -Force -ErrorAction SilentlyContinue
}
