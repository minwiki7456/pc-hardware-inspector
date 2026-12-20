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
<#
.SYNOPSIS
    PC Hardware Inspector —— Windows 全硬件真伪、健康度与靠谱度一键深度体检工具 (兼容 Win10 / Win11 | x86 / x64 / ARM64)
    版本号见下方 $ToolVersion (遵循语义化版本 SemVer)，项目主页: https://github.com/minwiki7456/pc-hardware-inspector
.DESCRIPTION
    零第三方依赖、纯离线本地运行，覆盖运行 Windows 10 及以上系统的几乎所有主流与特种硬件平台：
    [支持架构] x64 (AMD64)、x86、ARM64 / ARM (高通骁龙 X Elite/Plus/8cx/SQ、Apple M系虚拟机等)
    [支持形态] DIY 台式机、品牌整机、游戏本、轻薄本、二合一平板、Windows 掌机 (ROG Ally/Legion Go等)、迷你主机、工作站/服务器、虚拟机/云主机
    [十大体检模块]
      1. 整机平台、主板梯队防坑 (识别洋垃圾 X79/X99 寨板/魔改板)、BIOS、UEFI/安全启动与 TPM 2.0
      2. 处理器 (CPU) 与 AI 算力 NPU (识别工程版 ES/洋垃圾 E5/13-14代酷睿微码、Intel/AMD/高通 NPU)
      3. 显卡 (GPU) 深度溯源 (突破 4GB 限制读真实 64 位显存、PCI 子系统识别华硕/微星/七彩虹等具体板卡品牌、防假卡/矿卡提醒、掉驱动 4101 统计)
      4. 显示器与笔记本内屏面板 EDID 解码 (识别京东方/华星/LG/三星/友达等面板厂、真实面板工程料号、尺寸、刷新率)
      5. 内存条深度防坑 (SMBIOS Type 17 + SPD 厂商/料号核验、克隆相同序列号寨条猎杀、板载 LPDDR/ARM 智能豁免、通道与 XMP 检查)
      6. 固态/机械/UFS/eMMC 存储深度体检 (PCIe 主控溯源、隔离 Intel VMD、无需管理员直读 NVMe 原生 SMART 0E 坏块与 03 备用块、SATA 坏道、stornvme 129 掉盘重置日志)
      7. 网络通信模块 (有线网卡防百兆缩水/网线降速、Wi-Fi 4/5/6/6E/7 无线网卡梯队与断流型号提醒、蓝牙模块)
      8. 声卡芯片解码与多媒体/高速总线 (穿透驱动名解码 ALC897/ALC1220/ALC4080 等真实声卡芯片、USB4/雷电接口、摄像头、Windows Hello 生物识别)
      9. 电池损耗/真伪与电源散热稳定性 (笔记本/掌机电池设计容量 vs 满充容量、损耗率、循环次数；Kernel-Power 41 意外断电反推劣质电源/过热隐患)
     10. 设备管理器全局异常雷达与外设清点 (一次性揪出全机所有感叹号、Code 43 硬件故障、Code 28 缺驱动模块及键鼠手柄外设)
#>
[CmdletBinding()]
param(
    [string]$OutputDir = "",
    [switch]$ExportJson,
    [switch]$IncludeUsb,
    [switch]$NoHtml,
    [switch]$NoOpen,
    [switch]$NoPause,
    [switch]$NoFeedback,
    [switch]$Version
)

# ---- 版本与项目信息 (发布时 CI 会校验 Git Tag 必须等于 v$ToolVersion) ----
$ToolName    = "PC Hardware Inspector"
$ToolVersion = "1.0.1"
$KbDate      = "2026.12"
$RepoSlug    = "minwiki7456/pc-hardware-inspector"
$RepoUrl     = "https://github.com/$RepoSlug"

if ($Version) {
    Write-Output "$ToolName v$ToolVersion (KB $KbDate)"
    return
}

$ErrorActionPreference = "Continue"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

# 环境变量开关 (供单文件 .cmd / get.ps1 / CI / 批量部署使用)
if ($env:HWI_NO_PAUSE -eq "1") { $NoPause = $true }
if ($env:HWI_NO_OPEN  -eq "1") { $NoOpen  = $true }
if ($env:HWI_EXPORT_JSON -eq "1") { $ExportJson = $true }
if ($env:HWI_NO_FEEDBACK -eq "1") { $NoFeedback = $true }

function Test-DirWritable {
    param([string]$Dir)
    if ([string]::IsNullOrWhiteSpace($Dir)) { return $false }
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force -ErrorAction Stop | Out-Null }
        $probe = Join-Path $Dir (".hwi_write_test_" + [Guid]::NewGuid().ToString("N"))
        [System.IO.File]::WriteAllText($probe, "ok")
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        return $true
    } catch { return $false }
}

function Test-IsSystemOrTempDir {
    param([string]$Dir)
    if ([string]::IsNullOrWhiteSpace($Dir)) { return $true }
    $norm = $Dir.TrimEnd('\', '/')
    $winDir = if ($env:WINDIR) { $env:WINDIR.TrimEnd('\', '/') } else { "C:\Windows" }
    $tmpDir = ([System.IO.Path]::GetTempPath()).TrimEnd('\', '/')
    if ($norm.StartsWith($winDir, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($norm.StartsWith($tmpDir, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $false
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    if (-not [string]::IsNullOrWhiteSpace($env:INSPECTOR_BASE_DIR) -and (-not (Test-IsSystemOrTempDir -Dir $env:INSPECTOR_BASE_DIR))) {
        $OutputDir = $env:INSPECTOR_BASE_DIR
    } elseif (-not [string]::IsNullOrWhiteSpace($PSScriptRoot) -and (-not (Test-IsSystemOrTempDir -Dir $PSScriptRoot))) {
        $OutputDir = $PSScriptRoot
    } elseif (-not (Test-IsSystemOrTempDir -Dir (Get-Location).Path)) {
        $OutputDir = (Get-Location).Path
    } else {
        # 例如在管理员 PowerShell 默认目录 C:\Windows\System32 中通过 irm | iex 在线运行时，默认保存到桌面
        $desk = [Environment]::GetFolderPath("Desktop")
        $OutputDir = if (-not [string]::IsNullOrWhiteSpace($desk)) { $desk } else { (Get-Location).Path }
    }
}
# 输出目录不可写时 (如在只读介质 / 受控目录中运行) 自动回退到桌面或临时报告目录
if (-not (Test-DirWritable -Dir $OutputDir)) {
    $fallbackDirs = @(
        ([Environment]::GetFolderPath("Desktop")),
        (Join-Path ([Environment]::GetFolderPath("Desktop")) "HardwareInspector-Reports"),
        (Join-Path ([System.IO.Path]::GetTempPath()) "HardwareInspector-Reports")
    )
    foreach ($fd in $fallbackDirs) {
        if (-not [string]::IsNullOrWhiteSpace($fd) -and (Test-DirWritable -Dir $fd)) { $OutputDir = $fd; break }
    }
}

# ---- 未收录硬件收集器：信息库未命中的硬件统一登记，生成脱敏反馈清单 ----
$UnrecognizedItems = New-Object System.Collections.Generic.List[object]
$UnrecognizedKeys  = @{}
function Add-Unrecognized {
    param(
        [Parameter(Mandatory = $true)][string]$Category,
        [string]$Name,
        [string]$Identifiers,
        [string]$Missing
    )
    if ($NoFeedback) { return }
    $key = "$Category|$Identifiers|$Name"
    if ($script:UnrecognizedKeys.ContainsKey($key)) { return }
    $script:UnrecognizedKeys[$key] = $true
    $script:UnrecognizedItems.Add([PSCustomObject]@{
        Category    = $Category
        Name        = if ($Name) { $Name.Trim() } else { "-" }
        Identifiers = if ($Identifiers) { $Identifiers.Trim() } else { "-" }
        Missing     = $Missing
    })
}

# ============================================================================
# 通用工具函数
# ============================================================================

function Test-IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p = New-Object Security.Principal.WindowsPrincipal($id)
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Get-SafeCim {
    param(
        [Parameter(Mandatory = $true)][string]$ClassName,
        [string]$Namespace = "root\cimv2"
    )
    try {
        return @(Get-CimInstance -Namespace $Namespace -ClassName $ClassName -ErrorAction Stop)
    } catch {
        try {
            return @(Get-WmiObject -Namespace $Namespace -Class $ClassName -ErrorAction Stop)
        } catch {
            return @()
        }
    }
}

function ConvertTo-HtmlSafe {
    param([AllowNull()][string]$Text)
    if ($null -eq $Text) { return "" }
    return $Text.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace('"', "&quot;").Replace("'", "&#39;")
}

function Format-BytesHuman {
    param([double]$Bytes)
    if ($Bytes -le 0) { return "0 B" }
    if ($Bytes -ge 1099511627776.0) {
        $tbDec = [Math]::Round($Bytes / 1000000000000.0, 2)
        $tibBin = [Math]::Round($Bytes / 1099511627776.0, 2)
        return "${tbDec} TB (可用 ${tibBin} TiB)"
    }
    if ($Bytes -ge 1073741824.0) {
        $gbDec = [Math]::Round($Bytes / 1000000000.0, 1)
        $gibBin = [Math]::Round($Bytes / 1073741824.0, 1)
        return "${gibBin} GiB (约 ${gbDec} GB)"
    }
    return "$([Math]::Round($Bytes / 1048576.0, 1)) MB"
}

function Format-RamSize {
    param([double]$Bytes)
    if ($Bytes -le 0) { return "未知" }
    $gib = [Math]::Round($Bytes / 1073741824.0, 1)
    if ([Math]::Abs($gib - [Math]::Round($gib)) -lt 0.08) {
        return "$([int][Math]::Round($gib)) GB"
    }
    return "${gib} GB"
}

function Get-WorstLevel {
    param([string[]]$Levels)
    if ($Levels -contains "BAD")  { return "BAD" }
    if ($Levels -contains "WARN") { return "WARN" }
    return "GOOD"
}

# ============================================================================
# 内嵌 C# NVMe 原生协议模块 (跨 x86 / x64 / ARM64，普通用户权限亦可直读 0E 与 Identify)
# ============================================================================

$NvmeNativeReady = $false
try {
    if (-not ("HwInspectorV2.NvmeNative" -as [type])) {
        $csharpCode = @'
using System;
using System.Runtime.InteropServices;

namespace HwInspectorV2 {
    public static class NvmeNative {
        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern IntPtr CreateFile(
            string lpFileName, uint dwDesiredAccess, uint dwShareMode,
            IntPtr lpSecurityAttributes, uint dwCreationDisposition,
            uint dwFlagsAndAttributes, IntPtr hTemplateFile);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool DeviceIoControl(
            IntPtr hDevice, uint dwIoControlCode,
            byte[] lpInBuffer, int nInBufferSize,
            byte[] lpOutBuffer, int nOutBufferSize,
            out int lpBytesReturned, IntPtr lpOverlapped);

        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr hObject);

        private const uint IOCTL_STORAGE_QUERY_PROPERTY = 0x002D1400;
        private const uint FILE_SHARE_READ_WRITE = 0x00000003;
        private const uint OPEN_EXISTING = 3;

        private static byte[] SendNvmeQuery(int driveIndex, int propertyId, int dataType, int reqVal, uint subVal, int payloadLen) {
            IntPtr h = CreateFile("\\\\.\\PhysicalDrive" + driveIndex, 0, FILE_SHARE_READ_WRITE, IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
            if (h == new IntPtr(-1) || h == IntPtr.Zero) return null;
            try {
                int totalSize = 48 + payloadLen;
                byte[] inBuf = new byte[totalSize];
                BitConverter.GetBytes(propertyId).CopyTo(inBuf, 0);
                BitConverter.GetBytes(0).CopyTo(inBuf, 4);
                BitConverter.GetBytes(3).CopyTo(inBuf, 8);
                BitConverter.GetBytes(dataType).CopyTo(inBuf, 12);
                BitConverter.GetBytes(reqVal).CopyTo(inBuf, 16);
                BitConverter.GetBytes(subVal).CopyTo(inBuf, 20);
                BitConverter.GetBytes(40).CopyTo(inBuf, 24);
                BitConverter.GetBytes(payloadLen).CopyTo(inBuf, 28);

                byte[] outBuf = new byte[totalSize];
                int returned = 0;
                if (!DeviceIoControl(h, IOCTL_STORAGE_QUERY_PROPERTY, inBuf, totalSize, outBuf, totalSize, out returned, IntPtr.Zero)) {
                    return null;
                }
                int dataOffset = BitConverter.ToInt32(outBuf, 24);
                int dataLen = BitConverter.ToInt32(outBuf, 28);
                if (dataLen <= 0 || 8 + dataOffset + dataLen > outBuf.Length) return null;
                byte[] result = new byte[Math.Min(payloadLen, dataLen)];
                Array.Copy(outBuf, 8 + dataOffset, result, 0, result.Length);
                return result;
            } finally {
                CloseHandle(h);
            }
        }

        public static byte[] GetSmartHealthLog(int driveIndex) {
            int[] propIds = new int[] { 49, 50 };
            uint[] subVals = new uint[] { uint.MaxValue, 0u };
            foreach (int pid in propIds) {
                foreach (uint sv in subVals) {
                    byte[] data = SendNvmeQuery(driveIndex, pid, 2, 2, sv, 512);
                    if (data != null && data.Length >= 200) {
                        ushort tempK = BitConverter.ToUInt16(data, 1);
                        if (tempK > 0 || data[3] > 0) return data;
                    }
                }
            }
            return null;
        }

        public static byte[] GetIdentifyController(int driveIndex) {
            int[] propIds = new int[] { 49, 50 };
            foreach (int pid in propIds) {
                byte[] data = SendNvmeQuery(driveIndex, pid, 1, 1, 0u, 4096);
                if (data != null && data.Length >= 512) {
                    ushort vid = BitConverter.ToUInt16(data, 0);
                    if (vid != 0 && vid != 0xFFFF) return data;
                }
            }
            return null;
        }
    }
}
'@
        Add-Type -TypeDefinition $csharpCode -ErrorAction Stop
    }
    $NvmeNativeReady = $true
} catch {
    $NvmeNativeReady = $false
}

# ============================================================================
# 硬件品牌与编码知识库 (覆盖至 2026 主流与特种硬件)
# ============================================================================

# PCI 子系统厂商代码库 (用于免拆机识别显卡具体板卡 AIC/AIB 厂商与整机 OEM)
$PciSubsysVendorMap = @{
    "1043" = "华硕 (ASUS / ROG / TUF)"
    "1462" = "微星 (MSI)"
    "1458" = "技嘉 (Gigabyte / AORUS)"
    "7377" = "七彩虹 (Colorful / iGame)"
    "19DA" = "索泰 (Zotac)"
    "1569" = "同德系 (Palit / 影驰 GALAX / 耕升)"
    "10B0" = "耕升 (Gainward)"
    "1DA2" = "蓝宝石 (Sapphire)"
    "1682" = "讯景 (XFX)"
    "148C" = "撼讯 / 迪兰 (PowerColor / Dataland)"
    "1849" = "华擎 (ASRock)"
    "196D" = "盈通 (Yeston)"
    "3842" = "EVGA"
    "1642" = "铭瑄 / 梅捷 (Maxsun / Soyo - 商科系)"
    "1B4C" = "影驰 (GALAX / KFA2)"
    "19F1" = "映众 (Inno3D)"
    "10DE" = "NVIDIA 公版 (Founders Edition) 或未写入独立子系统 ID 的公版贴牌方案"
    "1002" = "AMD 公版 (MBA) 或未定制子系统 ID 的公版方案"
    "8086" = "Intel 原厂公版 (Limited Edition)"
    "1ED5" = "摩尔线程原厂 (Moore Threads)"
    "17AA" = "联想 / 拯救者 / ThinkPad (Lenovo OEM)"
    "1028" = "戴尔 / 外星人 (Dell / Alienware OEM)"
    "103C" = "惠普 / 暗影精灵 (HP / OMEN OEM)"
    "1025" = "宏碁 / 掠夺者 (Acer OEM)"
    "1D05" = "清华同方系公模 (机械革命 / 机械师等 OEM)"
    "1558" = "蓝天公模 (Clevo / 神舟 / 未来人类等 OEM)"
    "19E5" = "华为 (Huawei OEM)"
    "1414" = "微软 (Microsoft Surface OEM)"
    "1D72" = "小米 / Redmi (Xiaomi OEM)"
    "1854" = "LG (LG Gram OEM)"
    "144D" = "三星整机 (Samsung OEM)"
    "1A58" = "雷蛇 (Razer Blade OEM)"
    "1F4C" = "荣耀 (Honor MagicBook OEM)"
    "2782" = "微步 / 掌机/迷你主机公模方案"
}

# 显示器与笔记本屏幕面板 3 字母 EDID 厂商代码库
$EdidVendorMap = @{
    "BOE" = "京东方 (BOE 一线面板原厂)"
    "CSO" = "华星光电 (TCL CSOT 一线面板原厂)"
    "TCL" = "TCL / 华星光电"
    "AUO" = "友达光电 (AUO 一线面板原厂)"
    "LGD" = "LG Display (一线面板原厂)"
    "GSM" = "LG 电子 (LG 显示器)"
    "SDC" = "三星显示 (Samsung Display 一线面板原厂)"
    "SAM" = "三星电子 (Samsung 显示器)"
    "SHP" = "夏普 (Sharp IGZO/LCD 面板原厂)"
    "CMN" = "群创光电 (Innolux / 原奇美面板厂)"
    "CMO" = "奇美/群创光电 (CMO/Innolux)"
    "INL" = "群创光电 (Innolux)"
    "TMA" = "天马微电子 (Tianma 面板厂)"
    "EDO" = "和辉光电 (EverDisplay OLED 面板厂)"
    "IVO" = "龙腾光电 (IVO 面板厂)"
    "panda" = "中电熊猫 (CEC Panda)"
    "CEC" = "中电熊猫 (CEC Panda)"
    "HKC" = "惠科 (HKC 面板/显示器厂)"
    "LEN" = "联想 (Lenovo / Legion / ThinkVision)"
    "DEL" = "戴尔 (Dell / Alienware 显示器)"
    "AUS" = "华硕 (ASUS / ROG / TUF 显示器)"
    "ACI" = "华硕 (ASUS 显示器)"
    "AOC" = "AOC (冠捷显示器)"
    "TPV" = "冠捷科技 (TPV / Philips / AOC)"
    "PHL" = "飞利浦 (Philips 显示器)"
    "MSI" = "微星 (MSI 显示器)"
    "GBT" = "技嘉 (Gigabyte 显示器)"
    "BNQ" = "明基 (BenQ / ZOWIE 显示器)"
    "HWP" = "惠普 (HP 显示器)"
    "HPN" = "惠普 (HP 显示器)"
    "ACR" = "宏碁 (Acer 显示器)"
    "VSC" = "优派 (ViewSonic 显示器)"
    "XMI" = "小米 / Redmi 显示器"
    "HWM" = "华为 MateView 显示器"
    "SNY" = "索尼 (Sony INZONE / Bravia)"
    "APP" = "苹果 (Apple Display)"
    "MEI" = "松下 (Panasonic)"
    "EIZ" = "艺卓 (EIZO 专业显示器)"
    "NEC" = "NEC 专业显示器"
    "KTK" = "KTC (康冠显示器)"
    "SANC" = "SANC (盛色)"
    "TIT" = "泰坦军团 / 联合创新系"
    "INM" = "联合创新 (Innocn)"
}

# Realtek / 常见板载声卡 HDAUDIO Codec 芯片型号库
$HdaCodecMap = @{
    "10EC:0897" = "Realtek ALC897 (主流入门级板载声卡)"
    "10EC:0892" = "Realtek ALC892 (经典主流级板载声卡)"
    "10EC:0887" = "Realtek ALC887 (入门级板载声卡)"
    "10EC:0888" = "Realtek ALC888 (早期主流板载声卡)"
    "10EC:0662" = "Realtek ALC662 (百元入门/工控主板常见基础声卡)"
    "10EC:0255" = "Realtek ALC255 (笔记本常见集成声卡)"
    "10EC:0256" = "Realtek ALC256 (笔记本主流集成声卡)"
    "10EC:0257" = "Realtek ALC257 (联想/华硕等笔记本主流声卡)"
    "10EC:0285" = "Realtek ALC285 (高端轻薄本/ThinkPad 常见高推力声卡)"
    "10EC:0287" = "Realtek ALC287 (中高端笔记本定制声卡)"
    "10EC:0295" = "Realtek ALC295 (中高端笔记本声卡)"
    "10EC:0298" = "Realtek ALC298 (Surface/高端轻薄本常见声卡)"
    "10EC:1150" = "Realtek ALC1150 (上一代中高端高信噪比板载声卡)"
    "10EC:1200" = "Realtek ALC1200 (中高端板载声卡)"
    "10EC:1220" = "Realtek ALC1220 (高端旗舰板载声卡，高信噪比)"
    "10EC:4080" = "Realtek ALC4080 (新一代高端旗舰 USB 总线架构板载声卡)"
    "10EC:4082" = "Realtek ALC4082 (顶级旗舰主板板载声卡)"
}

# PnP ConfigManagerErrorCode 中文精确释义
function Get-PnpErrorDescription {
    param([int]$Code)
    switch ($Code) {
        1  { return "设备配置不正确 (Code 1)" }
        3  { return "驱动程序损坏或系统内存不足 (Code 3)" }
        10 { return "设备无法启动 — 驱动不兼容或硬件模块接触不良/损坏 (Code 10)" }
        12 { return "找不到足够可用系统资源，存在 PCIe/IRQ 冲突 (Code 12)" }
        14 { return "需要重启电脑才能正常工作 (Code 14)" }
        18 { return "需要重新安装该设备的驱动程序 (Code 18)" }
        19 { return "注册表配置信息损坏或不完整 (Code 19)" }
        22 { return "设备已被手动禁用 (Code 22)" }
        24 { return "设备不存在、工作不正常或未安装所有驱动 (Code 24)" }
        28 { return "未安装驱动程序 — 装机漏装芯片组/外设驱动 (Code 28)" }
        31 { return "Windows 无法加载所需驱动程序，设备工作异常 (Code 31)" }
        32 { return "驱动服务已被禁用 (Code 32)" }
        37 { return "Windows 无法初始化该硬件的驱动程序 (Code 37)" }
        39 { return "驱动程序损坏或丢失 (Code 39)" }
        43 { return "硬件报告故障被系统停止 — 若为显卡/网卡/指纹，极可能是核心/显存虚焊损坏或刷了假 BIOS (Code 43)！" }
        45 { return "设备当前未连接到计算机 (Code 45)" }
        48 { return "驱动因已知兼容性或稳定性问题被系统阻止运行 (Code 48)" }
        52 { return "Windows 无法验证驱动程序数字签名 — 可能安装了魔改驱动 (Code 52)" }
        default { return "设备管理器报告异常状态 (Code $Code)" }
    }
}

function Get-MemoryBrandInfo {
    param([string]$ManufacturerRaw, [string]$PartNumberRaw, [string]$JedecHex)
    $m = if ($null -ne $ManufacturerRaw) { $ManufacturerRaw.Trim() } else { "" }
    $p = if ($null -ne $PartNumberRaw)   { $PartNumberRaw.Trim() }   else { "" }
    $combined = "$m $p $JedecHex"

    $tier1Rules = @(
        @{ Pattern = "^(Samsung|80CE|CE00|00CE)|^M378|^M471|^M323|^M425"; Name = "三星 (Samsung 原厂)"; Tier = 1 }
        @{ Pattern = "^(SK Hynix|Hynix|Hyundai|80AD|AD00|00AD)|^HMA|^HMCG|^HMAA|^HMT"; Name = "SK海力士 (SK Hynix 原厂)"; Tier = 1 }
        @{ Pattern = "^(Micron|802C|2C00|002C)|^MTA|^MTC|^MT40|^MT62"; Name = "美光 (Micron 原厂)"; Tier = 1 }
        @{ Pattern = "Crucial|859B|059B|^CT\d+G"; Name = "英睿达 (Crucial / 美光旗下)"; Tier = 1 }
        @{ Pattern = "Kingston|0198|8098|^KF\d+|^HX\d+|^KVR|^ACR\d+"; Name = "金士顿 (Kingston)"; Tier = 1 }
        @{ Pattern = "G\.?Skill|04CD|84CD|^F4-|^F5-"; Name = "芝奇 (G.Skill)"; Tier = 1 }
        @{ Pattern = "Corsair|029E|829E|^CMK|^CMW|^CMH|^CMT|^CMSX"; Name = "海盗船 (Corsair)"; Tier = 1 }
        @{ Pattern = "ADATA|XPG|04CB|84CB|^AX4U|^AX5U|^AD4U|^AD5U"; Name = "威刚 (ADATA / XPG)"; Tier = 1 }
        @{ Pattern = "Nanya|830B|030B|^NT\d+"; Name = "南亚易胜 (Nanya 原厂)"; Tier = 1 }
        @{ Pattern = "Ramaxel|0443|8443|^RMSA|^RMUA|^RMR"; Name = "记忆科技 (Ramaxel 一线整机 OEM)"; Tier = 1 }
        @{ Pattern = "KleVV|Essencore|09F6"; Name = "科赋 (KLEVV / 海力士关联集团)"; Tier = 1 }
        @{ Pattern = "Team|T-FORCE|04EF|^TF\d+D|^TLZGD"; Name = "十铨 (TeamGroup)"; Tier = 1 }
        @{ Pattern = "BIWIN|Predator|Acer|0A94"; Name = "佰维 / 宏碁掠夺者 (BIWIN / Predator)"; Tier = 1 }
        @{ Pattern = "Lexar|Longsys|0A48|^LD4|^LD5"; Name = "雷克沙 / 江波龙 (Lexar / Longsys)"; Tier = 1 }
        @{ Pattern = "Transcend|014F"; Name = "创见 (Transcend)"; Tier = 1 }
        @{ Pattern = "Apacer|017A"; Name = "宇瞻 (Apacer)"; Tier = 1 }
        @{ Pattern = "GeIL|0213"; Name = "金邦 (GeIL)"; Tier = 1 }
        @{ Pattern = "Patriot|0502"; Name = "博帝 (Patriot)"; Tier = 1 }
    )
    foreach ($r in $tier1Rules) {
        if ($combined -match $r.Pattern) { return [PSCustomObject]@{ DisplayBrand = $r.Name; Tier = 1; IsKnown = $true } }
    }

    $tier2Rules = @(
        @{ Pattern = "ChangXin|CXMT|0A62|8A62"; Name = "长鑫存储 (CXMT 国产原厂)"; Tier = 1 }
        @{ Pattern = "Gloway|光威|嘉合劲威|Jiahe|^GW"; Name = "光威 (Gloway / 嘉合劲威)"; Tier = 2 }
        @{ Pattern = "Asgard|阿斯加特|^VMA|^AN\d"; Name = "阿斯加特 (Asgard / 嘉合劲威)"; Tier = 2 }
        @{ Pattern = "KingBank|金百达|^KP\d|^KB"; Name = "金百达 (KingBank)"; Tier = 2 }
        @{ Pattern = "Netac|朗科|^NTB"; Name = "朗科 (Netac)"; Tier = 2 }
        @{ Pattern = "Colorful|七彩虹|^CVN|^CF-"; Name = "七彩虹 (Colorful)"; Tier = 2 }
        @{ Pattern = "Maxsun|铭瑄|^MS-"; Name = "铭瑄 (Maxsun)"; Tier = 2 }
        @{ Pattern = "Tigo|金泰克|^TMK"; Name = "金泰克 (Tigo)"; Tier = 2 }
        @{ Pattern = "UniIC|紫光|UnilC|国芯"; Name = "紫光国芯 (UniIC)"; Tier = 2 }
        @{ Pattern = "aigo|爱国者"; Name = "爱国者 (aigo)"; Tier = 2 }
        @{ Pattern = "Hiksemi|Hikvision|海康"; Name = "海康存储 (Hiksemi)"; Tier = 2 }
        @{ Pattern = "JUHOR|玖合"; Name = "玖合 (JUHOR 电商性价比品牌)"; Tier = 2 }
        @{ Pattern = "CUSO|酷兽"; Name = "酷兽 (CUSO 电商副牌)"; Tier = 2 }
    )
    foreach ($r in $tier2Rules) {
        if ($combined -match $r.Pattern) { return [PSCustomObject]@{ DisplayBrand = $r.Name; Tier = $r.Tier; IsKnown = $true } }
    }

    if ([string]::IsNullOrWhiteSpace($m) -or $m -match "^(Unknown|Undefined|Not Specified|None|To Be Filled|0000|FFFF|Default|N/A|Manufacturer\d*)$") {
        return [PSCustomObject]@{ DisplayBrand = "未知厂商 (SPD 未登记品牌)"; Tier = 3; IsKnown = $false }
    }
    return [PSCustomObject]@{ DisplayBrand = "其他厂商 ($m)"; Tier = 2; IsKnown = $false }
}

function Get-NvmeControllerInfo {
    param([string]$VenHex, [string]$DevHex, [string]$SubsysHex, [string]$DriverService = "")
    $v = if ($VenHex) { $VenHex.ToUpper() } else { "" }
    $d = if ($DevHex) { $DevHex.ToUpper() } else { "" }
    $s = if ($SubsysHex) { $SubsysHex.ToUpper() } else { "" }

    $isRaidOrBridge = $false
    if ($DriverService -and $DriverService -notmatch "^(stornvme|nvme)$") {
        if ($DriverService -match "^(iaStor|rcbottom|amdsata|amd_sata|storahci|MegaSAS|percsas|ufs|sdbus|vioscsi|storvsc)") {
            $isRaidOrBridge = $true
        }
    }
    if ($v -eq "8086" -and $d -in @("9A0B", "467F", "A77F", "7D0B", "AD0B", "2822", "282A", "09AB")) {
        $isRaidOrBridge = $true
    }
    if ($isRaidOrBridge) {
        return [PSCustomObject]@{
            VendorHex = $v; DeviceHex = $d; SubsysHex = $s
            VendorName = "主板 RAID / VMD / 虚拟存储控制器 ($DriverService)"
            ChipName = "BIOS 开启了 VMD/RAID 托管，物理 SSD 主控 ID 被虚拟层隐藏 (0x${v}:0x${d})"
            IsOriginalBrand = $false; IsGenericSubsys = $false; IsRaidHidden = $true
        }
    }

    $isGenericSubsys = $false
    if ($v -and $d -and $s) {
        if ($s -eq "${d}${v}" -or $s -eq "0000${v}" -or $s -eq "${v}${v}" -or $s -eq "0001${v}") { $isGenericSubsys = $true }
    }

    $vendorName = "未知主控厂商 (0x$v)"; $chipName = "0x$d"; $isOriginal = $false
    switch ($v) {
        "144D" { $vendorName = "三星自研主控 (Samsung)"; $isOriginal = $true
            switch ($d) {
                "A808" { $chipName = "Phoenix / Elpis (970 EVO Plus / PM981a 级)" }
                "A809" { $chipName = "Samsung 无缓控制器 (980 级)" }
                "A80A" { $chipName = "Elpis / Pablo (980 PRO / PM9A1 级)" }
                "A80C" { $chipName = "Pascal (990 PRO / 990 EVO 级)" }
                "A80D" { $chipName = "Presto (9100 PRO / PCIe 5.0 级)" }
                default { $chipName = "Samsung NVMe ($d)" }
            }
        }
        "1C5C" { $vendorName = "SK海力士自研主控 (SK Hynix)"; $isOriginal = $true
            switch ($d) {
                "174A" { $chipName = "Cepheus (Gold P31 / PC711)" }
                "1D59" { $chipName = "Aries (Platinum P41 / PC801)" }
                "1339" { $chipName = "BC711 OEM 控制器" }
                "1F39" { $chipName = "Alistar (Platinum P51 / PCB01 PCIe 5.0)" }
                default { $chipName = "SK Hynix NVMe ($d)" }
            }
        }
        "1E0F" { $vendorName = "铠侠原厂主控方案 (Kioxia / 原东芝)"; $isOriginal = $true; $chipName = "Kioxia NVMe ($d)" }
        "15B7" { $vendorName = "西部数据/闪迪自研主控 (WD / SanDisk)"; $isOriginal = $true
            switch ($d) {
                "5006" { $chipName = "WD Black SN750 自研主控" }
                "5009" { $chipName = "WD Blue SN550 自研主控" }
                "5011" { $chipName = "WD Black SN850 自研主控" }
                "5017" { $chipName = "WD Blue SN570 / SN740 主控" }
                "5022" { $chipName = "WD Black SN770 (Jordan) 主控" }
                "5023" { $chipName = "WD Black SN850X 主控" }
                "5041" { $chipName = "WD Blue SN580 / SN5000 主控" }
                default { $chipName = "WD / SanDisk NVMe ($d)" }
            }
        }
        "1344" { $vendorName = "美光/英睿达原厂 (Micron)"; $isOriginal = $true; $chipName = "Micron NVMe ($d)" }
        "8086" { $vendorName = "英特尔原厂 (Intel)"; $isOriginal = $true; $chipName = "Intel NVMe ($d)" }
        "025E" { $vendorName = "Solidigm 原厂 (原 Intel NAND)"; $isOriginal = $true; $chipName = "Solidigm NVMe ($d)" }
        "1E49" { $vendorName = "长江存储 / 致态原厂 (YMTC / ZHITAI)"; $isOriginal = $true; $chipName = "YMTC / 致态定制控制器 ($d)" }
        "1CC4" { $vendorName = "忆联 (Union Memory 一线整机 OEM)"; $chipName = "忆联控制器 ($d)" }
        "1E4B" { $vendorName = "联芸科技 (Maxio 第三方主控)"
            switch ($d) {
                "1002" { $chipName = "联芸 MAP1002 (PCIe 3.0 无缓)" }
                "1202" { $chipName = "联芸 MAP1202 (PCIe 3.0 无缓)" }
                "1602" { $chipName = "联芸 MAP1602 (PCIe 4.0 无缓 HMB)" }
                "1802" { $chipName = "联芸 MAP1802 / MAP1806 (PCIe 5.0)" }
                default { $chipName = "联芸 Maxio ($d)" }
            }
        }
        "1987" { $vendorName = "群联电子 (Phison 第三方主控)"
            switch ($d) {
                "5012" { $chipName = "群联 PS5012-E12 (PCIe 3.0 有缓)" }
                "5013" { $chipName = "群联 PS5013-E13T (PCIe 3.0 无缓)" }
                "5016" { $chipName = "群联 PS5016-E16 (PCIe 4.0 有缓)" }
                "5018" { $chipName = "群联 PS5018-E18 (PCIe 4.0 旗舰有缓)" }
                "5019" { $chipName = "群联 PS5019-E19T (PCIe 4.0 无缓)" }
                "5021" { $chipName = "群联 PS5021-E21T (PCIe 4.0 无缓)" }
                "5026" { $chipName = "群联 PS5026-E26 (PCIe 5.0 旗舰)" }
                "5027" { $chipName = "群联 PS5027-E27T (PCIe 4.0 无缓)" }
                "5031" { $chipName = "群联 PS5031-E31T (PCIe 5.0 无缓)" }
                default { $chipName = "群联 Phison ($d)" }
            }
        }
        "126F" { $vendorName = "慧荣科技 (Silicon Motion 第三方主控)"
            switch ($d) {
                "2262" { $chipName = "慧荣 SM2262 / SM2262EN (PCIe 3.0 有缓)" }
                "2263" { $chipName = "慧荣 SM2263XT / EN (PCIe 3.0 入门)" }
                "2264" { $chipName = "慧荣 SM2264 (PCIe 4.0 旗舰有缓)" }
                "2267" { $chipName = "慧荣 SM2267 / SM2267XT (PCIe 4.0)" }
                "2268" { $chipName = "慧荣 SM2268XT (PCIe 4.0 无缓)" }
                "2269" { $chipName = "慧荣 SM2269XT (PCIe 4.0 无缓)" }
                "2508" { $chipName = "慧荣 SM2508 (PCIe 5.0 旗舰)" }
                default { $chipName = "慧荣 SMI ($d)" }
            }
        }
        "1DBE" { $vendorName = "英韧科技 (InnoGrit 第三方主控)"
            switch ($d) {
                "5216" { $chipName = "英韧 IG5216 (PCIe 3.0 无缓)" }
                "5220" { $chipName = "英韧 IG5220 (PCIe 4.0 无缓)" }
                "5236" { $chipName = "英韧 IG5236 (PCIe 4.0 高端有缓 - 留意早期固件与散热)" }
                default { $chipName = "英韧 InnoGrit ($d)" }
            }
        }
        "10EC" { $vendorName = "瑞昱半导体 (Realtek 入门级第三方主控)"
            switch ($d) {
                "5762" { $chipName = "瑞昱 RTS5762 (PCIe 3.0)" }
                "5763" { $chipName = "瑞昱 RTS5763DL (PCIe 3.0 无缓入门)" }
                "5765" { $chipName = "瑞昱 RTS5765DL (PCIe 3.0 无缓低端)" }
                "5766" { $chipName = "瑞昱 RTS5766DL (PCIe 4.0 无缓入门)" }
                default { $chipName = "瑞昱 Realtek ($d)" }
            }
        }
        "2646" { $vendorName = "金士顿标识主控 (Kingston)"; $chipName = "Kingston NVMe ($d)" }
        "1D97" { $vendorName = "江波龙 / 雷克沙 (Longsys / Lexar)"; $chipName = "Longsys NVMe ($d)" }
        "1F40" { $vendorName = "得一微电子 (YEESTOR 第三方主控)"; $chipName = "得一微 ($d)" }
        "1E3B" { $vendorName = "大普微 / 德明利系控制器"; $chipName = "Controller ($d)" }
        "1B4B" { $vendorName = "美满电子 (Marvell 主控)"; $chipName = "Marvell ($d)" }
        "17CB" { $vendorName = "高通骁龙平台存储控制器 (Qualcomm SoC)"; $chipName = "Qualcomm Host ($d)" }
        "1AF4" { $vendorName = "VirtIO 虚拟化存储控制器"; $chipName = "VirtIO Block/NVMe ($d)" }
    }

    if ($s.EndsWith("1E49")) {
        $isGenericSubsys = $false; $isOriginal = $true
        $vendorName = "$vendorName [长江存储/致态原厂定制子系统]"
    }
    # 信息库命中情况 (供「未收录硬件反馈」使用)
    $vendorKnown = ($vendorName -notmatch "^未知主控厂商")
    $chipTableVendors = @("144D", "1C5C", "15B7", "1E4B", "1987", "126F", "1DBE", "10EC")
    $chipKnown = $true
    if ($v -in $chipTableVendors -and $chipName -match "\($d\)$") { $chipKnown = $false }
    return [PSCustomObject]@{
        VendorHex = $v; DeviceHex = $d; SubsysHex = $s
        VendorName = $vendorName; ChipName = $chipName
        IsOriginalBrand = $isOriginal; IsGenericSubsys = $isGenericSubsys; IsRaidHidden = $false
        IsVendorKnown = $vendorKnown; IsChipKnown = $chipKnown
    }
}

function Get-DiskBrandClassification {
    param([string]$Model, [string]$BusType, [string]$MediaType, $CtrlInfo, [bool]$IsVm = $false)
    $m = if ($Model) { $Model.Trim() } else { "" }

    if ($m -match "Virtual|VMware|VBOX|QEMU|VirtIO|Msft Virtual|Parallels") {
        return [PSCustomObject]@{ BrandName = "虚拟机虚拟磁盘 ($m)"; Tier = 1; Category = "虚拟化存储设备"; IsKnownBad = $false; IsVirtual = $true }
    }

    if ($MediaType -eq "HDD" -or $m -match "^(ST\d{3,5}|WD\d{2,4}[A-Z]{2,4}|WDC WD\d|TOSHIBA (DT|HDWD|MG|MQ)|HGST |Hitachi )") {
        $hddBrand = "传统机械硬盘 (HDD)"
        if ($m -match "^ST\d|Seagate") { $hddBrand = "希捷机械硬盘 (Seagate HDD)" }
        elseif ($m -match "^WDC|^WD\d") { $hddBrand = "西部数据机械硬盘 (WD HDD)" }
        elseif ($m -match "TOSHIBA") { $hddBrand = "东芝机械硬盘 (Toshiba HDD)" }
        elseif ($m -match "HGST|Hitachi") { $hddBrand = "昱科/日立机械硬盘 (HGST HDD)" }
        return [PSCustomObject]@{ BrandName = $hddBrand; Tier = 1; Category = "机械硬盘 (全球仅三大原厂，重点看坏道与通电)"; IsKnownBad = $false; IsVirtual = $false }
    }

    $ufsEmmcRules = @(
        @{ Pattern = "^(KLU[A-Z0-9]{4,}|KM[A-Z0-9]{5,}|KLM[ABC][A-Z0-9]{3,})"; Name = "三星原厂 UFS/eMMC 嵌入式闪存 (Samsung Embedded)" }
        @{ Pattern = "^(H9HQ[A-Z0-9]{4,}|HN8T[A-Z0-9]{4,}|H26M[A-Z0-9]{4,}|H28U[A-Z0-9]{4,})"; Name = "SK海力士原厂 UFS/eMMC 嵌入式闪存 (SK Hynix Embedded)" }
        @{ Pattern = "^(THGJ[A-Z0-9]{4,}|THGA[A-Z0-9]{4,}|THGB[A-Z0-9]{4,}|THGL[A-Z0-9]{4,})"; Name = "铠侠/东芝原厂 UFS/eMMC 嵌入式闪存 (Kioxia Embedded)" }
        @{ Pattern = "^(MT\d{2,4}GAX[A-Z0-9]+|MTFC[A-Z0-9]{4,})"; Name = "美光原厂 UFS/eMMC 嵌入式闪存 (Micron Embedded)" }
        @{ Pattern = "^SDIN[A-Z0-9]{3,}"; Name = "闪迪/西数原厂 UFS/eMMC 嵌入式闪存 (SanDisk Embedded)" }
        @{ Pattern = "^YMN[0-9A-Z]{4,}"; Name = "长江存储原厂 UFS 嵌入式闪存 (YMTC Embedded)" }
    )
    foreach ($u in $ufsEmmcRules) {
        if ($m -match $u.Pattern) { return [PSCustomObject]@{ BrandName = $u.Name; Tier = 1; Category = "一线原厂 UFS/eMMC 板载闪存"; IsKnownBad = $false; IsVirtual = $false } }
    }

    $tier1Ssd = @(
        @{ Pattern = "Samsung|MZVL|MZAL|MZNL|MZ7L|PM981|PM9A1|PM9B1|PM9C1|PM9F1|BM9C1"; Name = "三星 (Samsung 一线原厂)" }
        @{ Pattern = "ZHITAI|致态|YMTC|PC005|TiPlus|TiPro|Ti600|PC210|PC300|PC411|PC41Q|PC450"; Name = "致态 / 长江存储 (ZHITAI / YMTC 一线国产原厂)" }
        @{ Pattern = "KIOXIA|EXCERIA|KBG[456]0|KXG[5678]0|^BG[456]-|THNSN"; Name = "铠侠 (KIOXIA / 原东芝一线原厂)" }
        @{ Pattern = "WD_BLACK|WDC PC SN|WD Blue SN|SanDisk|^SDBPN|^SDCPN|^SDBPT|^SDBQN|^SD[89]SN|SN550|SN560|SN570|SN580|SN5000|SN720|SN730|SN735|SN740|SN750|SN770|SN850"; Name = "西部数据 / 闪迪 (WD / SanDisk 一线原厂)" }
        @{ Pattern = "WD Green|SN350"; Name = "西部数据绿盘 (WD Green 一线入门款，品牌正规但擦写寿命偏低)" }
        @{ Pattern = "SK ?hynix|^HFS\d{3}|^HFM\d{3}|^HFB\d{3}|BC501|BC511|BC711|BC901|PC601|PC611|PC711|PC801|PCB01|PVC10|SHGP31|SHPP41"; Name = "SK海力士 (SK Hynix 一线原厂)" }
        @{ Pattern = "Solidigm|INTEL SSDPE"; Name = "Solidigm / 英特尔 (一线原厂)" }
        @{ Pattern = "Crucial|CT\d+(P2|P3|P5|T500|T700|MX500|BX500)|Micron_\d{4}|^MTFD[A-Z0-9]{6,}"; Name = "美光 / 英睿达 (Micron / Crucial 一线原厂)" }
        @{ Pattern = "^UMIS |Union Memory|RPJTJ|AM6\d0"; Name = "忆联 (Union Memory 一线品牌机正规 OEM)" }
        @{ Pattern = "^SSSTC |CL1-|CL4-|CL5-|CL6-|CA5-|CA6-|CA8-|CV8-|CVB-"; Name = "建兴 / 铠侠旗下 (SSSTC 正规品牌机 OEM)" }
        @{ Pattern = "^FORESEE "; Name = "江波龙行业/OEM盘 (FORESEE 正规品牌机 OEM)" }
    )
    foreach ($r in $tier1Ssd) {
        if ($m -match $r.Pattern) { return [PSCustomObject]@{ BrandName = $r.Name; Tier = 1; Category = "一线原厂 / 大厂正规 OEM"; IsKnownBad = $false; IsVirtual = $false } }
    }

    $tier2Ssd = @(
        @{ Pattern = "KINGSTON|SKC3000|SFYRS|SFYRD|SNV2S|SNV3S|SA2000|SA400|^OM8P|^OM3P|^OM8S|^RBUSNS8"; Name = "金士顿 (Kingston 主流模组厂，注: NV2/NV3 入门款方案混用)" }
        @{ Pattern = "^ESR\d{3,4}|^PS50[123]\d"; Name = "群联 OEM 定制盘 (Phison OEM 常见于品牌笔记本/掌机)" }
        @{ Pattern = "ADATA|XPG |SX8200|GAMMIX"; Name = "威刚 (ADATA / XPG 主流模组厂)" }
        @{ Pattern = "Lexar|NM610|NM620|NM710|NM790|NM800"; Name = "雷克沙 (Lexar / 江波龙旗下正规品牌)" }
        @{ Pattern = "Predator|GM7000|GM7 |GM9000|BIWIN"; Name = "宏碁掠夺者 / 佰维 (Predator / BIWIN 主流封测大厂)" }
        @{ Pattern = "^Acer |FA100|N5000|N7000"; Name = "宏碁 (Acer / 佰维代工主流品牌)" }
        @{ Pattern = "^HP SSD|FX900|EX900|EX950"; Name = "惠普授权存储 (HP / 佰维代工主流品牌)" }
        @{ Pattern = "Corsair|MP600|MP700|MP510"; Name = "海盗船 (Corsair 主流品牌)" }
        @{ Pattern = "Seagate|FireCuda|ZP\d+GM"; Name = "希捷固态 (Seagate 主流品牌)" }
        @{ Pattern = "Plextor|PX-\d+"; Name = "浦科特 (Plextor)" }
        @{ Pattern = "Transcend|TS\d+MTE"; Name = "创见 (Transcend)" }
        @{ Pattern = "TEAM|TM8FP"; Name = "十铨 (TeamGroup)" }
        @{ Pattern = "Fanxiang|梵想|^S500|^S790|^S690"; Name = "梵想 (Fanxiang 国产电商二线性价比品牌)" }
        @{ Pattern = "Movespeed|移速"; Name = "移速 (Movespeed 电商二线品牌)" }
        @{ Pattern = "aigo|爱国者|^P7000|^P3500"; Name = "爱国者 (aigo 国产二线品牌)" }
        @{ Pattern = "Netac|朗科|^NV\d000"; Name = "朗科 (Netac 国产二线品牌)" }
        @{ Pattern = "HIKSEMI|HIKVISION|CC500|C2000|E3000|C4000"; Name = "海康存储 (Hiksemi 二线品牌，留意颗粒批次与 0E)" }
        @{ Pattern = "KingBank|金百达|^KP2[367]0"; Name = "金百达 (KingBank 国产二线性价比品牌)" }
        @{ Pattern = "COLORFUL|七彩虹|^CN[67]00"; Name = "七彩虹 (Colorful 二三线过渡品牌)" }
        @{ Pattern = "MAXSUN|铭瑄"; Name = "铭瑄 (Maxsun 二三线性价比品牌)" }
        @{ Pattern = "Tigo|金泰克"; Name = "金泰克 (Tigo 国产二线品牌)" }
        @{ Pattern = "Gloway|光威|Asgard|阿斯加特"; Name = "嘉合劲威系 (光威 / 阿斯加特 国产二线品牌)" }
    )
    foreach ($r in $tier2Ssd) {
        if ($m -match $r.Pattern) { return [PSCustomObject]@{ BrandName = $r.Name; Tier = 2; Category = "主流第三方模组品牌"; IsKnownBad = $false; IsVirtual = $false } }
    }

    $tier3Bad = @(
        @{ Pattern = "^GXF-|GUDGA|固德佳"; Name = "固德佳 (GUDGA / GXF 系列 — 三线低价组装白牌)" }
        @{ Pattern = "KingFast|金速"; Name = "金速 (KingFast — 三线低价品牌，常见白片/公版方案)" }
        @{ Pattern = "KingSpec|金胜维"; Name = "金胜维 (KingSpec — 三线低价品牌)" }
        @{ Pattern = "KingDian|金典"; Name = "金典 (KingDian — 三线低价白牌)" }
        @{ Pattern = "Goldenfir"; Name = "Goldenfir (跨境/电商低价白牌)" }
        @{ Pattern = "Somnambulist|梦境"; Name = "梦境 (电商极低价杂牌固态)" }
        @{ Pattern = "XrayDisk"; Name = "XrayDisk (电商低价白牌)" }
        @{ Pattern = "Walram"; Name = "Walram (电商低价白牌)" }
        @{ Pattern = "Huadisk|华盘"; Name = "华盘 (电商低价杂牌/回收颗粒高发)" }
        @{ Pattern = "^(NVMe SSD|PCIe SSD|M\.2 SSD|SSD \d+(GB|TB)|SATA SSD|Generic SSD|\d+(GB|TB) SSD)$"; Name = "无品牌公版贴牌盘 ($m — 典型山寨/工包白牌命名)" }
    )
    foreach ($r in $tier3Bad) {
        if ($m -match $r.Pattern) { return [PSCustomObject]@{ BrandName = $r.Name; Tier = 3; Category = "三线白牌 / 低价杂牌高风险阵营"; IsKnownBad = $true; IsVirtual = $false } }
    }

    if ($null -ne $CtrlInfo -and $CtrlInfo.IsOriginalBrand) {
        return [PSCustomObject]@{ BrandName = "原厂 OEM 固态 ($m)"; Tier = 1; Category = "主控验证为一线原厂方案"; IsKnownBad = $false; IsVirtual = $false }
    }
    return [PSCustomObject]@{ BrandName = "冷门/未收录型号 ($m)"; Tier = 3; Category = "非主流或未识别品牌"; IsKnownBad = $false; IsVirtual = $false; IsUnknown = $true }
}

# ============================================================================
# 开始执行全硬件深度体检
# ============================================================================

Write-Host ""
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host "   $ToolName v$ToolVersion —— Windows 全硬件真伪、健康度与靠谱度深度体检" -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan

$IsAdmin = Test-IsAdmin
if ($IsAdmin) {
    Write-Host "[权限模式] 已获取管理员权限 (全模块深度体检已激活)" -ForegroundColor Green
} else {
    Write-Host "[权限模式] 当前为标准用户权限 (NVMe SMART / 显卡显存 / 屏幕 EDID 等均可直读；SATA SMART 与 TPM 详情建议右键管理员运行)" -ForegroundColor Yellow
}

# 一次性预拉取全局复用数据 (PnP 设备树 + 系统警告/错误事件日志)，将 10 大模块总耗时控制在 3~5 秒内！
Write-Host "[1/6] 正在扫描整机架构、主板/BIOS、安全芯片与全局 PnP 设备树..." -ForegroundColor Gray

$osObj    = @(Get-SafeCim -ClassName "Win32_OperatingSystem") | Select-Object -First 1
$csObj    = @(Get-SafeCim -ClassName "Win32_ComputerSystem")  | Select-Object -First 1
$bbObj    = @(Get-SafeCim -ClassName "Win32_BaseBoard")       | Select-Object -First 1
$biosObj  = @(Get-SafeCim -ClassName "Win32_BIOS")            | Select-Object -First 1
$cpuObjs  = @(Get-SafeCim -ClassName "Win32_Processor")
$encObjs  = @(Get-SafeCim -ClassName "Win32_SystemEnclosure")
$allPnp   = @(Get-SafeCim -ClassName "Win32_PnPEntity")

# ============================================================================
# 模块 1：整机形态、架构、虚拟化、主板梯队与固件安全 (UEFI / SecureBoot / TPM)
# ============================================================================

$regBios = $null
try { $regBios = Get-ItemProperty -LiteralPath "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -ErrorAction SilentlyContinue } catch {}

$sysVendor   = if ($csObj -and $csObj.Manufacturer) { ([string]$csObj.Manufacturer).Trim() } elseif ($regBios -and $regBios.SystemManufacturer) { ([string]$regBios.SystemManufacturer).Trim() } else { "" }
$sysModel    = if ($csObj -and $csObj.Model)        { ([string]$csObj.Model).Trim() }        elseif ($regBios -and $regBios.SystemProductName)  { ([string]$regBios.SystemProductName).Trim() }  else { "" }
$boardVendor = if ($bbObj -and $bbObj.Manufacturer) { ([string]$bbObj.Manufacturer).Trim() } elseif ($regBios -and $regBios.BaseBoardManufacturer) { ([string]$regBios.BaseBoardManufacturer).Trim() } else { "未知厂商" }
$boardModel  = if ($bbObj -and $bbObj.Product)      { ([string]$bbObj.Product).Trim() }      elseif ($regBios -and $regBios.BaseBoardProduct)      { ([string]$regBios.BaseBoardProduct).Trim() }      else { "未知型号" }
$biosVendor  = if ($biosObj -and $biosObj.Manufacturer) { ([string]$biosObj.Manufacturer).Trim() } elseif ($regBios -and $regBios.BIOSVendor) { ([string]$regBios.BIOSVendor).Trim() } else { "" }
$biosVer     = if ($regBios -and $regBios.BIOSVersion) { ($regBios.BIOSVersion -join " ").Trim() } elseif ($biosObj -and $biosObj.SMBIOSBIOSVersion) { ([string]$biosObj.SMBIOSBIOSVersion).Trim() } else { "未知" }
$biosDate    = if ($regBios -and $regBios.BIOSReleaseDate) { ([string]$regBios.BIOSReleaseDate).Trim() } else { "" }
$osCaption   = if ($osObj -and $osObj.Caption) { "$($osObj.Caption.Trim()) (Build $($osObj.BuildNumber))" } else { [Environment]::OSVersion.VersionString }

# CPU 名称与微码初步提取
$cpuName = "未知处理器"
if ($cpuObjs.Count -gt 0 -and $cpuObjs[0].Name) {
    $cpuName = ([string]$cpuObjs[0].Name).Trim()
}
$regCpu0 = $null
try { $regCpu0 = Get-ItemProperty -LiteralPath "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -ErrorAction SilentlyContinue } catch {}
if ($cpuName -eq "未知处理器" -and $regCpu0) {
    if ($regCpu0.ProcessorNameString) { $cpuName = ([string]$regCpu0.ProcessorNameString).Trim() }
    elseif ($regCpu0.Identifier) {
        $vId = if ($regCpu0.VendorIdentifier) { "$($regCpu0.VendorIdentifier) " } else { "" }
        $cpuName = "${vId}$($regCpu0.Identifier)".Trim()
    }
}

# 穿透 WOW64 仿真检测真实宿主架构
$hostArch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432.ToUpper() }
            elseif ($env:PROCESSOR_ARCHITECTURE) { $env:PROCESSOR_ARCHITECTURE.ToUpper() }
            else { "X64" }
if ($cpuObjs.Count -gt 0 -and $null -ne $cpuObjs[0].Architecture) {
    switch ([int]$cpuObjs[0].Architecture) {
        12 { $hostArch = "ARM64" }; 5 { $hostArch = "ARM" }; 9 { $hostArch = "X64" }; 0 { $hostArch = "X86" }
    }
}
if ($hostArch -eq "AMD64") { $hostArch = "X64" }
$IsArmPlatform = ($hostArch -match "^ARM" -or $cpuName -match "Snapdragon|Qualcomm|Oryon|Kryo|Microsoft SQ[123]|Apple Silicon|Virtual Apple|ARMv[89]|MediaTek")

# 虚拟机 / 云主机识别
$IsVirtualMachine = $false
$VmType = ""
$vmCheckStr = "$sysVendor $sysModel $boardVendor $boardModel $biosVendor $biosVer"
if ($vmCheckStr -match "VMware") { $IsVirtualMachine = $true; $VmType = "VMware 虚拟机" }
elseif ($vmCheckStr -match "VirtualBox|VBOX") { $IsVirtualMachine = $true; $VmType = "VirtualBox 虚拟机" }
elseif ($vmCheckStr -match "Parallels") { $IsVirtualMachine = $true; $VmType = "Parallels Desktop 虚拟机" }
elseif ($vmCheckStr -match "QEMU|KVM|Bochs|SeaBIOS|Proxmox") { $IsVirtualMachine = $true; $VmType = "QEMU / KVM 虚拟机或云主机" }
elseif ($vmCheckStr -match "Virtual Machine" -and $sysVendor -match "Microsoft") { $IsVirtualMachine = $true; $VmType = "Microsoft Hyper-V / Azure 虚拟机" }
elseif ($vmCheckStr -match "Alibaba Cloud|Tencent Cloud|Amazon EC2|Google Compute") { $IsVirtualMachine = $true; $VmType = "公有云实例 ($sysVendor)" }
elseif ($csObj -and $csObj.Model -match "Virtual") { $IsVirtualMachine = $true; $VmType = "虚拟化环境 ($sysModel)" }

# 设备物理形态细分 (台式机 / 笔记本 / 二合一平板 / Windows 掌机 / 迷你主机 / 服务器工作站)
$isLaptop = $false
$isTablet = $false
$isServer = ($osCaption -match "Server")
foreach ($enc in $encObjs) {
    if ($null -ne $enc.ChassisTypes) {
        foreach ($ct in $enc.ChassisTypes) {
            if (@(8, 9, 10, 11, 12, 14, 18, 21) -contains [int]$ct) { $isLaptop = $true }
            if (@(30, 31, 32) -contains [int]$ct) { $isLaptop = $true; $isTablet = $true }
            if (@(17, 23, 25, 28) -contains [int]$ct) { $isServer = $true }
        }
    }
}
if (-not $isLaptop -and $csObj -and $csObj.PCSystemType -eq 2) { $isLaptop = $true }

$isHandheld = ("$sysVendor $sysModel $boardModel" -match "ROG Ally|RC71L|RC72L|Legion Go|83E1|MSI Claw|A1M|AYANEO|GPD |G1618|G1619|ONEXPLAYER|Jupiter|Steam Deck")
$isMiniPc   = (-not $isLaptop -and "$sysVendor $sysModel $boardVendor $boardModel" -match "NUC|Beelink|零刻|Minisforum|铭凡|GMKtec|极摩客|Mac mini|Mini PC")

$deviceFormText = if ($IsVirtualMachine) { "$VmType [$hostArch]" }
                  elseif ($isHandheld)   { "Windows 游戏掌机 [$hostArch]" }
                  elseif ($isTablet)     { "二合一平板 / 变形本 [$hostArch]" }
                  elseif ($isLaptop)     { "笔记本 / 移动工作站 [$hostArch]" }
                  elseif ($isMiniPc)     { "迷你主机 (Mini-PC) [$hostArch]" }
                  elseif ($isServer)     { "工作站 / 服务器平台 [$hostArch]" }
                  else                   { "台式机 / 桌面平台 [$hostArch]" }
if ($IsArmPlatform -and $deviceFormText -notmatch "Windows on ARM") {
    $deviceFormText += " (Windows on ARM)"
}

# 主板品牌靠谱度与「洋垃圾 X79/X99 寨板」识别
$BoardLevel = "GOOD"
$BoardVerdict = "靠谱 (正规品牌主板)"
$BoardFindings = New-Object System.Collections.Generic.List[string]
$bmCombined = "$boardVendor $boardModel $sysVendor $sysModel"

if ($IsVirtualMachine) {
    $BoardVerdict = "虚拟化主板 ($VmType)"
    $BoardFindings.Add("当前运行于虚拟化/云主机环境，主板信息由虚拟监控器 (Hypervisor) 提供。")
} elseif ($boardVendor -match "^Intel( Corporation)?$" -and ($boardModel -match "X79|X99|B75|B85|H61|H81|Q87" -or $cpuName -match "Xeon.*E5-")) {
    $BoardLevel = "BAD"
    $BoardVerdict = "不靠谱 (典型华强北 X79/X99 洋垃圾翻新寨板)"
    $BoardFindings.Add("高危防坑警告：Intel 早已停产消费级主板十余年！所有新近组装机中显示厂商为「Intel Corporation」且型号为 X79/X99/B75/H61 的主板，几乎 100% 是采用报废退役芯片组手工拼装的华强北寨板（常搭配洋垃圾至强 E5 冒充多核高配新机）！")
} elseif ($boardVendor -match "^(To be filled|Default string|Unknown|System manufacturer|OEM)$" -and $sysVendor -match "^(To be filled|Default string|Unknown|System manufacturer|OEM|)$") {
    if ($bmCombined -match "X79|X99|E5|B75|H61") {
        $BoardLevel = "BAD"
        $BoardVerdict = "不靠谱 (无品牌标识的公版/寨板)"
        $BoardFindings.Add("主板厂商与型号均为未烧录的公版默认字符 ($boardVendor / $boardModel)，且属于老旧平台，高度疑似山寨拼装主板。")
    } else {
        $BoardLevel = "WARN"
        $BoardVerdict = "一般 / 白牌公模主板 (未写入厂商名)"
        $BoardFindings.Add("主板 DMI 未写入具体厂商名称 ($boardVendor / $boardModel)，常见于部分国产小众迷你主机、工控板或三线寨板，建议核对购买配置单。")
    }
} elseif ($bmCombined -match "ERYING|尔英") {
    $BoardLevel = "WARN"
    $BoardVerdict = "特色魔改板 (尔英板载移动处理器主板)"
    $BoardFindings.Add("识别为尔英 (ERYING) 板载笔记本 CPU 魔改桌面主板：性价比高，但非标准桌面平台，需注意供电散热、内存兼容性及 BIOS 更新维护。")
} elseif ($bmCombined -match "HUANANZHI|华南金牌|JGINYUE|精粤|MACHINIST|机械师X99|SZMZ") {
    $BoardLevel = "WARN"
    $BoardVerdict = "三线性价比/寨板阵营 ($boardVendor)"
    $BoardFindings.Add("识别为华南/精粤等国产三线主板阵营：若为 X79/X99 平台则属回收芯片组拼装板；若为新平台入门板，BIOS 调校与供电余量较一线大厂有差距。")
} elseif ($bmCombined -match "ASUSTeK|ASUS|Micro-Star|MSI|Gigabyte|ASRock|华硕|微星|技嘉|华擎|Supermicro|超微") {
    $BoardVerdict = "非常靠谱 (一线主力板厂)"
    $BoardFindings.Add("识别为御四家/服务器一线大厂主板 ($boardVendor $boardModel)，供电设计与 BIOS 维护成熟可靠。")
} elseif ($bmCombined -match "Lenovo|Dell|Alienware|HP|Hewlett-Packard|Acer|Huawei|Honor|Microsoft|Apple|Xiaomi|Razer|LG|Samsung|Clevo|Tongfang|MECHREVO|机械革命|Hasee|神舟") {
    $BoardVerdict = "靠谱 (正规品牌整机 / 笔记本原厂定制主板)"
    $BoardFindings.Add("识别为正规品牌整机/笔记本原厂主板 ($sysVendor / $boardVendor $boardModel)。")
} elseif ($bmCombined -match "Colorful|七彩虹|Maxsun|铭瑄|Biostar|映泰|Soyo|梅捷|ONDA|昂达|Beelink|Minisforum|GMKtec|AYANEO|GPD") {
    $BoardVerdict = "较靠谱 (主流国产二线/迷你主机正规厂商)"
    $BoardFindings.Add("识别为国内主流二线主板或知名迷你主机/掌机厂商 ($boardVendor $boardModel)。")
} else {
    $BoardLevel = "WARN"
    $BoardVerdict = "小众/未收录主板厂商 ($boardVendor)"
    $BoardFindings.Add("主板厂商 ($boardVendor $boardModel) 不在常见一二线列表中，可能为工控机、海外小众 OEM 或贴牌主板。")
    Add-Unrecognized -Category "主板/整机" -Name "$boardVendor $boardModel" -Identifiers "Board=$boardVendor | $boardModel; System=$sysVendor | $sysModel; BIOS=$biosVendor" -Missing "主板/整机厂商未收录于品牌梯队库"
}

# UEFI / Secure Boot / TPM / PCIe ASPM 检查
$secureBootText = "不支持 (传统 Legacy 模式)"
$firmwareType = "传统 Legacy BIOS (CSM) 模式"
try {
    if ($env:firmware_type -eq "UEFI" -or (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State") -or (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\FirmwareResources")) {
        $firmwareType = "UEFI 模式"
        $secureBootText = "未开启或未知"
    }
    $sbVal = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -Name "UEFISecureBootEnabled" -ErrorAction SilentlyContinue).UEFISecureBootEnabled
    if ($sbVal -eq 1) { $firmwareType = "UEFI 模式"; $secureBootText = "已开启 (Enabled)" }
    elseif ($sbVal -eq 0) { $firmwareType = "UEFI 模式"; $secureBootText = "未开启 (Disabled)" }
} catch {}

$tpmText = "未检出 TPM 安全芯片"
$tpmFound = $false
if ($IsAdmin) {
    try {
        $tpmWmi = @(Get-SafeCim -Namespace "root\cimv2\Security\MicrosoftTpm" -ClassName "Win32_Tpm") | Select-Object -First 1
        if ($tpmWmi) {
            $tpmFound = $true
            $specVer = if ($tpmWmi.SpecVersion) { ($tpmWmi.SpecVersion.Split(",")[0]).Trim() } else { "2.0" }
            $tpmText = "TPM $specVer 已启用并就绪 (固件版本: $($tpmWmi.ManufacturerVersion))"
        }
    } catch {}
}
if (-not $tpmFound) {
    $tpmPnp = @($allPnp | Where-Object { $_.PNPClass -eq "SecurityDevices" -or $_.Name -match "Trusted Platform Module|受信任的平台模块|TPM 2\.0" }) | Select-Object -First 1
    if ($tpmPnp) {
        $tpmFound = $true
        $tpmStatus = if ($tpmPnp.ConfigManagerErrorCode -eq 0) { "工作正常" } else { Get-PnpErrorDescription -Code ([int]$tpmPnp.ConfigManagerErrorCode) }
        $tpmText = "$($tpmPnp.Name) [$tpmStatus]"
    }
}

$pciePowerSetting = "未知 / 现代待机托管"
try {
    $pwrOut = & powercfg.exe /query SCHEME_CURRENT SUB_PCIEXPRESS ASPM 2>$null
    if ($LASTEXITCODE -eq 0 -and $pwrOut) {
        $acLine = @($pwrOut | Where-Object { $_ -match "0x0000000[012]" }) | Select-Object -First 1
        if ($acLine -match "0x00000000") { $pciePowerSetting = "已关闭 (最佳防掉盘稳定性设置)" }
        elseif ($acLine -match "0x00000001") { $pciePowerSetting = "中度省电" }
        elseif ($acLine -match "0x00000002") { $pciePowerSetting = "最大省电 (部分无缓国产固态易诱发唤醒超时重置)" }
    }
} catch {}

# ============================================================================
# 扫描 Windows 系统事件日志 (一次查询近 90 天全部关键硬件警告/错误！)
# ============================================================================

Write-Host "[2/6] 正在回溯近 90 天系统底层硬件报错日志 (WHEA / 掉驱动 / 掉盘重置 / 意外断电)..." -ForegroundColor Gray

$scsiPortMap = @{}
try {
    foreach ($sp in @(Get-ChildItem -LiteralPath "HKLM:\HARDWARE\DEVICEMAP\Scsi" -ErrorAction SilentlyContinue)) {
        if ($sp.PSChildName -match "^Scsi Port (\d+)$") {
            $portNum = [int]$Matches[1]
            $pProp = Get-ItemProperty -LiteralPath $sp.PSPath -ErrorAction SilentlyContinue
            $drvName = if ($pProp -and $pProp.Driver) { [string]$pProp.Driver } else { "" }
            $targets = @(Get-ChildItem -LiteralPath $sp.PSPath -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                $tp = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
                if ($tp -and ($tp.Identifier -or $tp.SerialNumber)) {
                    [PSCustomObject]@{ Identifier = ([string]$tp.Identifier).Trim(); SerialNumber = ([string]$tp.SerialNumber).Trim() }
                }
            })
            $scsiPortMap[$portNum] = [PSCustomObject]@{ PortNumber = $portNum; Driver = $drvName; Targets = $targets }
        }
    }
} catch {}

$EventReadOk      = $false
$RaidPortEvents   = @{}
$HarddiskEvents   = @{}
$WheaEvents       = New-Object System.Collections.Generic.List[object]
$MemDiagEvents    = New-Object System.Collections.Generic.List[object]
$GpuTdrEvents     = New-Object System.Collections.Generic.List[object]
$KernelPower41    = New-Object System.Collections.Generic.List[object]
$CpuThrottle37    = 0
$BsodCount90d     = 0

try {
    $sinceDate = (Get-Date).AddDays(-90)
    $watchProviders = @{
        "stornvme" = $true; "storahci" = $true; "iaStorA" = $true; "iaStorAC" = $true
        "iaStorVD" = $true; "amd_sata" = $true; "nvme" = $true; "disk" = $true; "Ntfs" = $true
        "Display" = $true
        "Microsoft-Windows-WHEA-Logger" = $true
        "Microsoft-Windows-MemoryDiagnostics-Results" = $true
        "Microsoft-Windows-WER-SystemErrorReporting" = $true
        "Microsoft-Windows-Kernel-Power" = $true
        "Microsoft-Windows-Kernel-Processor-Power" = $true
    }
    $sysEvents = @(Get-WinEvent -FilterHashtable @{
        LogName   = "System"
        Level     = @(1, 2, 3)
        StartTime = $sinceDate
    } -MaxEvents 2000 -ErrorAction Stop)
    $EventReadOk = $true

    foreach ($ev in $sysEvents) {
        $prov = $ev.ProviderName
        if (-not $prov -or -not $watchProviders.ContainsKey($prov)) { continue }
        $eid = [int]$ev.Id
        $timeStr = $ev.TimeCreated.ToString("yyyy-MM-dd HH:mm:ss")

        if ($prov -eq "Microsoft-Windows-WER-SystemErrorReporting") {
            if ($eid -eq 1001) { $BsodCount90d++ }
            continue
        }
        if ($prov -eq "Microsoft-Windows-Kernel-Power") {
            if ($eid -eq 41) { $KernelPower41.Add($timeStr) }
            continue
        }
        if ($prov -eq "Microsoft-Windows-Kernel-Processor-Power") {
            if ($eid -eq 37) { $CpuThrottle37++ }
            continue
        }
        if ($prov -eq "Display") {
            if ($eid -eq 4101) {
                $msg = if ($ev.Message) { $ev.Message.Replace("`r", " ").Replace("`n", " ").Trim() } else { "显示器驱动程序停止响应并且已成功恢复" }
                $GpuTdrEvents.Add([PSCustomObject]@{ Time = $timeStr; Message = $msg })
            }
            continue
        }

        $msg = if ($ev.Message) { $ev.Message.Replace("`r", " ").Replace("`n", " ").Trim() } else { "" }

        if ($prov -eq "Microsoft-Windows-MemoryDiagnostics-Results") {
            $MemDiagEvents.Add([PSCustomObject]@{ Time = $timeStr; Id = $eid; Message = $msg })
            continue
        }
        if ($prov -eq "Microsoft-Windows-WHEA-Logger") {
            $WheaEvents.Add([PSCustomObject]@{ Time = $timeStr; Id = $eid; Message = $msg })
            continue
        }

        if ($msg -match "RaidPort(\d+)") {
            $rp = [int]$Matches[1]
            if (-not $RaidPortEvents.ContainsKey($rp)) { $RaidPortEvents[$rp] = New-Object System.Collections.Generic.List[object] }
            $RaidPortEvents[$rp].Add([PSCustomObject]@{ Time = $timeStr; Provider = $prov; Id = $eid; Message = $msg })
        }
        if ($prov -eq "disk" -and @(7, 11, 51, 153, 154) -contains $eid -and $msg -match "Harddisk(\d+)") {
            $hd = [int]$Matches[1]
            if (-not $HarddiskEvents.ContainsKey($hd)) { $HarddiskEvents[$hd] = New-Object System.Collections.Generic.List[object] }
            $HarddiskEvents[$hd].Add([PSCustomObject]@{ Time = $timeStr; Provider = $prov; Id = $eid; Message = $msg })
        }
    }
} catch {
    $EventReadOk = $false
}

# ============================================================================
# 模块 2：处理器 (CPU) 与 AI 算力单元 (NPU) 深度检测
# ============================================================================

Write-Host "[3/6] 正在检测处理器 (CPU/微码)、AI NPU、显卡 (64位显存/板卡品牌) 与屏幕 EDID..." -ForegroundColor Gray

$cpuFirst = if ($cpuObjs.Count -gt 0) { $cpuObjs[0] } else { $null }
$cpuSockets = if ($cpuObjs.Count -gt 0) { $cpuObjs.Count } else { 1 }
$cpuCores = if ($cpuObjs.Count -gt 0) { ($cpuObjs | Measure-Object -Property NumberOfCores -Sum).Sum } else { [Environment]::ProcessorCount }
$cpuThreads = if ($cpuObjs.Count -gt 0) { ($cpuObjs | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum } else { [Environment]::ProcessorCount }
$cpuMaxMhz = if ($cpuFirst -and $cpuFirst.MaxClockSpeed) { "$($cpuFirst.MaxClockSpeed) MHz" } elseif ($regCpu0 -and $regCpu0.'~MHz') { "$($regCpu0.'~MHz') MHz" } else { "-" }
$cpuL2KB   = if ($cpuFirst -and $cpuFirst.L2CacheSize) { [double]$cpuFirst.L2CacheSize } else { 0 }
$cpuL3KB   = if ($cpuFirst -and $cpuFirst.L3CacheSize) { [double]$cpuFirst.L3CacheSize } else { 0 }
$cpuCacheText = if ($cpuL3KB -gt 0) { "L2 $([Math]::Round($cpuL2KB/1024.0, 1)) MB / L3 $([Math]::Round($cpuL3KB/1024.0, 1)) MB" }
                elseif ($cpuL2KB -gt 0) { "L2 $([Math]::Round($cpuL2KB/1024.0, 1)) MB" }
                else { "系统未上报或 SoC 共享缓存架构" }
$cpuVirtText = if ($cpuFirst -and $null -ne $cpuFirst.VirtualizationFirmwareEnabled) {
    if ($cpuFirst.VirtualizationFirmwareEnabled) { "已开启" } else { "BIOS 中未开启" }
} elseif ($IsVirtualMachine) { "运行于客户机内" } else { "已支持" }

# 解析 CPU 微码版本 (Microcode Revision)
$microcodeHex = "-"
$intelMicrocodeNum = 0
if ($regCpu0) {
    $mcBytes = $regCpu0.'Update Revision'
    if (-not $mcBytes) { $mcBytes = $regCpu0.'Previous Update Revision' }
    if ($mcBytes -and $mcBytes.Length -ge 4) {
        $lo32 = [BitConverter]::ToUInt32($mcBytes, 0)
        $hi32 = if ($mcBytes.Length -ge 8) { [BitConverter]::ToUInt32($mcBytes, 4) } else { [uint32]0 }
        if ($hi32 -gt 0 -and $lo32 -eq 0) {
            $intelMicrocodeNum = $hi32
            $microcodeHex = "0x{0:X}" -f $hi32
        } elseif ($lo32 -gt 0) {
            $microcodeHex = "0x{0:X8}" -f $lo32
        }
    }
}

$CpuLevel = "GOOD"
$CpuVerdict = "靠谱 (正规量产零售/OEM 处理器)"
$CpuFindings = New-Object System.Collections.Generic.List[string]

# CPU 厂商归属
$cpuBrandLabel = if ($cpuName -match "Intel|Xeon|Core|Pentium|Celeron") { "英特尔 (Intel)" }
                 elseif ($cpuName -match "AMD|Ryzen|EPYC|Threadripper|Athlon") { "超威半导体 (AMD)" }
                 elseif ($cpuName -match "Snapdragon|Qualcomm|Oryon|Kryo|SQ[123]") { "高通骁龙 (Qualcomm ARM64)" }
                 elseif ($cpuName -match "Hygon|海光") { "海光信息 (Hygon 国产 x86)" }
                 elseif ($cpuName -match "Zhaoxin|KaiXian|KaiSheng|兆芯|开先|开胜") { "上海兆芯 (Zhaoxin 国产 x86)" }
                 elseif ($cpuName -match "Apple") { "苹果芯片 (Apple Silicon)" }
                 elseif ($cpuName -match "MediaTek") { "联发科 (MediaTek ARM)" }
                 elseif ($cpuName -match "Ampere") { "Ampere (ARM 服务器处理器)" }
                 else { "通用处理器" }
if ($cpuBrandLabel -eq "通用处理器" -and -not $IsVirtualMachine) {
    $cpuIdStr = if ($regCpu0 -and $regCpu0.Identifier) { [string]$regCpu0.Identifier } else { "-" }
    $cpuVendStr = if ($regCpu0 -and $regCpu0.VendorIdentifier) { [string]$regCpu0.VendorIdentifier } else { "-" }
    Add-Unrecognized -Category "处理器 (CPU)" -Name $cpuName -Identifiers "Vendor=$cpuVendStr; Id=$cpuIdStr; Arch=$hostArch" -Missing "处理器厂商/系列未收录"
}

# CPU 防坑规则 1：ES / QS 工程测试版识别
if ($cpuName -match "Genuine Intel\(R\) CPU 0000|AMD Eng Sample|^100-00000|\bES\b|Engineering Sample") {
    $CpuLevel = "BAD"
    $CpuVerdict = "不靠谱 (ES 工程测试版样品 CPU！)"
    $CpuFindings.Add("严重防坑报警：检测到该处理器为未正式上市的【ES 工程测试版样品 ($cpuName)】！工程版普遍存在频率缩水、PCIe/内存通道 Bug、无官方质保且极易蓝屏死机，严禁当正式版新机购买！")
}
# CPU 防坑规则 2：十年前退役服务器洋垃圾 E5 冒充高配新机
elseif ($cpuName -match "Xeon\(R\) CPU E5-[124]6\d\d(\s*v[234])?\b" -and (-not $isServer) -and (-not $IsVirtualMachine)) {
    $CpuLevel = "WARN"
    $CpuVerdict = "需警惕 (退役服务器至强 E5 洋垃圾装机平台)"
    $CpuFindings.Add("洋垃圾装机防骗提醒：当前处理器为十年前退役的服务器拆机芯片 [$cpuName]。虽然核心数多、二手仅几十元，但单核性能极弱且常搭配华强北翻新 X79/X99 寨板；若您是花高价按「全新高配游戏电脑」买的整机，属于典型电商整机骗局！")
}
# CPU 防坑规则 3：Intel 13/14 代酷睿桌面带 K 处理器微码防缩肛提醒
elseif ($cpuName -match "i[579]-1(36|37|39|46|47|49)00K[FS]?\b") {
    if ($intelMicrocodeNum -gt 0 -and $intelMicrocodeNum -lt 0x12B) {
        $CpuLevel = "WARN"
        $CpuVerdict = "需更新微码 (13/14代带K酷睿防缩肛提醒)"
        $CpuFindings.Add("重要维护提醒：检测到 [$cpuName] 当前微码版本为 $microcodeHex（低于 Intel 修复高电压缩肛问题的 0x12B 微码）！强烈建议尽快前往主板官网升级最新 BIOS，以防长期高负载运行出现不稳定。")
    } else {
        $CpuFindings.Add("已检出 13/14 代带 K 酷睿处理器 [$cpuName]，当前微码版本 $microcodeHex 状态正常。")
    }
} else {
    $CpuFindings.Add("处理器型号 [$cpuName] 规格正常（物理核心 $cpuCores 核 / $cpuThreads 线程，$cpuCacheText）。")
}

# CPU WHEA 错误检查
$cpuWhea = @($WheaEvents | Where-Object { $_.Message -match "Processor|处理器|APIC" })
if ($cpuWhea.Count -gt 0) {
    $CpuLevel = "BAD"
    $CpuVerdict = "高风险 (存在 WHEA 处理器底层硬件报错！)"
    $CpuFindings.Add("严重稳定性警告：近 90 天内系统记录到 $($cpuWhea.Count) 次 WHEA 处理器底层硬件错误！可能因 CPU 体质缩肛、降压超频过度或供电不稳导致。")
}
if ($CpuThrottle37 -gt 0) {
    $CpuFindings.Add("供电/温控提示：近 90 天系统记录到 $CpuThrottle37 次固件限制处理器最高频率事件 (Event 37)，若为笔记本多因使用低功率充电器或高负载温度墙触发。")
}

# NPU (AI 神经网络加速硬件) 检测
$npuDevices = @($allPnp | Where-Object {
    $_.ClassGuid -eq "{f01a9d53-3ff6-48d2-9f97-c8a7004be10c}" -or
    $_.PNPClass -eq "ComputeAccelerator" -or
    $_.Name -match "AI Boost|Hexagon.*NPU|Ryzen AI|AMD IPU|Neural Processing Unit"
})
$NpuSummary = if ($npuDevices.Count -gt 0) {
    ($npuDevices | ForEach-Object {
        if (-not $IsVirtualMachine -and $_.Name -notmatch "Intel|AI Boost|AMD|Ryzen AI|IPU|Qualcomm|Hexagon|Microsoft|NVIDIA") {
            Add-Unrecognized -Category "AI 加速器 (NPU)" -Name ([string]$_.Name) -Identifiers ([string]$_.PNPDeviceID) -Missing "新型 NPU 硬件单元未收录"
        }
        $st = if ($_.ConfigManagerErrorCode -eq 0) { "正常" } else { Get-PnpErrorDescription -Code ([int]$_.ConfigManagerErrorCode) }
        "$($_.Name) [$st]"
    }) -join " ; "
} else {
    "未配备独立 NPU 单元 (传统架构，AI 算力由 GPU/CPU 承担)"
}

$CpuSummaryObj = [PSCustomObject]@{
    Name          = $cpuName
    Brand         = $cpuBrandLabel
    Sockets       = $cpuSockets
    Cores         = $cpuCores
    Threads       = $cpuThreads
    MaxClock      = $cpuMaxMhz
    Cache         = $cpuCacheText
    Microcode     = $microcodeHex
    Virtualization= $cpuVirtText
    Npu           = $NpuSummary
    Level         = $CpuLevel
    Verdict       = $CpuVerdict
    Findings      = $CpuFindings
}

# ============================================================================
# 模块 3：显卡与图形计算子系统 (64位真实显存 + 板卡子系统品牌 + 假卡/矿卡/掉驱动检测)
# ============================================================================

# 从注册表读取 64 位精确显存与驱动映射表 (突破 WMI 4GB uint32 截断 Bug)
$regGpuList = @()
try {
    $dispClassPath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
    foreach ($gk in @(Get-ChildItem -LiteralPath $dispClassPath -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match "^\d{4}$" })) {
        $gp = Get-ItemProperty -LiteralPath $gk.PSPath -ErrorAction SilentlyContinue
        if ($gp -and ($gp.DriverDesc -or $gp.'HardwareInformation.AdapterString')) {
            $qw = $gp.'HardwareInformation.qwMemorySize'
            $vram64 = [double]0
            if ($null -ne $qw) {
                if ($qw -is [byte[]] -and $qw.Length -ge 8) {
                    $vram64 = [double][BitConverter]::ToUInt64($qw, 0)
                } else {
                    try { $vram64 = [double]$qw } catch {}
                }
            }
            $regGpuList += [PSCustomObject]@{
                Desc       = [string]$gp.DriverDesc
                MatchId    = if ($gp.MatchingDeviceId) { ([string]$gp.MatchingDeviceId).ToUpper() } else { "" }
                DriverVer  = [string]$gp.DriverVersion
                DriverDate = [string]$gp.DriverDate
                VramBytes  = $vram64
            }
        }
    }
} catch {}

$wmiGpus = @(Get-SafeCim -ClassName "Win32_VideoController")
$GpuResults = @()
$gpuIdx = 0

foreach ($vc in $wmiGpus) {
    $gName = if ($vc.Name) { ([string]$vc.Name).Trim() } else { "未知显示适配器" }
    # 跳过远程桌面虚拟镜像驱动 (除非本机只有它)
    if ($wmiGpus.Count -gt 1 -and $gName -match "Remote Desktop|DameWare|OrayIddDriver|向日葵|ToDesk|Parsec Virtual|Virtual Desktop|spacedesk") {
        continue
    }
    $gpuIdx++
    $pnpId = if ($vc.PNPDeviceID) { ([string]$vc.PNPDeviceID).ToUpper() } else { "" }
    $errCode = if ($null -ne $vc.ConfigManagerErrorCode) { [int]$vc.ConfigManagerErrorCode } else { 0 }

    $gVen = ""; $gDev = ""; $gSubsys = ""; $subVendorCode = ""
    if ($pnpId -match "VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})(?:&SUBSYS_([0-9A-F]{8}))?") {
        $gVen = $Matches[1]
        $gDev = $Matches[2]
        if ($Matches[3]) {
            $gSubsys = $Matches[3]
            $subVendorCode = $gSubsys.Substring(4, 4) # PCI SUBSYS_DDDDVVVV 后4位为板卡子系统厂商 ID！
        }
    }

    # 匹配注册表 64 位真实显存
    $matchedReg = $null
    if ($gVen -and $gDev) {
        $matchedReg = $regGpuList | Where-Object { $_.MatchId -match "VEN_${gVen}&DEV_${gDev}" } | Select-Object -First 1
    }
    if (-not $matchedReg) {
        $matchedReg = $regGpuList | Where-Object { $_.Desc -eq $gName } | Select-Object -First 1
    }

    $vramBytes = if ($matchedReg -and $matchedReg.VramBytes -gt 0) { $matchedReg.VramBytes }
                 elseif ($vc.AdapterRAM -and [double]$vc.AdapterRAM -gt 0) { [double]$vc.AdapterRAM }
                 else { 0 }

    $isIntegrated = ($gName -match "UHD Graphics|HD Graphics|Iris|Radeon\(TM\) Graphics|Radeon 7[468]0M|Radeon 8[89]0M|Radeon 6[68]0M|Vega \d|Adreno|Arc\(TM\) 1[34]0[VT]|C-960|C-1190" -or
                    ($gVen -eq "8086" -and $gName -notmatch "Arc\(TM\) [ABC]\d{3}"))
    $vramText = if ($vramBytes -ge 1073741824.0) { Format-RamSize -Bytes $vramBytes }
                elseif ($vramBytes -gt 0) { "$([Math]::Round($vramBytes / 1048576.0, 0)) MB" }
                elseif ($isIntegrated) { "动态共享系统内存 (核显)" }
                else { "未知" }

    # 芯片厂商与板卡 AIC/AIB 具体品牌识别
    $chipVendor = switch ($gVen) {
        "10DE" { "NVIDIA (英伟达)" }
        "1002" { "AMD (超威)" }
        "8086" { "Intel (英特尔)" }
        "1ED5" { "摩尔线程 (Moore Threads 国产显卡)" }
        "0731" { "景嘉微 (JM 国产显卡)" }
        "5143" { "Qualcomm Adreno (高通骁龙 GPU)" }
        "4D4F" { "Qualcomm Adreno (高通骁龙 GPU)" }
        "1D17" { "兆芯集成显卡 (Zhaoxin)" }
        default {
            if ($gName -match "Qualcomm|Adreno") { "Qualcomm Adreno (高通骁龙 GPU)" }
            elseif ($gName -match "VirtIO|VMware|Parallels|Hyper-V|Basic Display|基本显示") { "虚拟/基础显示适配器" }
            else { "其他图形芯片 ($gVen)" }
        }
    }

    $boardPartner = if ($subVendorCode -and $PciSubsysVendorMap.ContainsKey($subVendorCode)) {
        "$($PciSubsysVendorMap[$subVendorCode]) [SUBSYS: $gSubsys]"
    } elseif ($subVendorCode) {
        "未收录子系统品牌 (代码 0x$subVendorCode / SUBSYS: $gSubsys)"
    } elseif ($IsArmPlatform -and $gName -match "Adreno") {
        "高通骁龙 SoC 片上集成 GPU"
    } else { "-" }

    if (-not $IsVirtualMachine -and $chipVendor -notmatch "^虚拟") {
        $gpuIds = "PCI VEN_$gVen DEV_$gDev SUBSYS_$gSubsys"
        if ($chipVendor -match "^其他图形芯片") {
            Add-Unrecognized -Category "显卡 (GPU)" -Name $gName -Identifiers $gpuIds -Missing "图形芯片厂商代码 0x$gVen 未收录"
        } elseif ($subVendorCode -and -not $PciSubsysVendorMap.ContainsKey($subVendorCode) -and $subVendorCode -ne "0000") {
            Add-Unrecognized -Category "显卡 (GPU)" -Name $gName -Identifiers $gpuIds -Missing "板卡/整机子系统厂商代码 0x$subVendorCode 未收录 (无法识别具体品牌)"
        }
    }

    # 驱动版本与 NVIDIA 易读版本号换算 (例如 32.0.16.1742 -> NVIDIA 617.42)
    $drvVer = if ($vc.DriverVersion) { [string]$vc.DriverVersion } elseif ($matchedReg) { $matchedReg.DriverVer } else { "未知" }
    if ($gVen -eq "10DE" -and $drvVer -match "\.1?(\d)\.(\d{4})$") {
        $nvNumStr = "$($Matches[1])$($Matches[2])"
        if ($nvNumStr.Length -eq 5) {
            $drvVer = "$drvVer (即 NVIDIA $($nvNumStr.Substring(0,3)).$($nvNumStr.Substring(3,2)))"
        }
    }
    $drvDate = ""
    if ($vc.DriverDate) {
        try {
            if ($vc.DriverDate -is [datetime]) { $drvDate = $vc.DriverDate.ToString("yyyy-MM-dd") }
            else { $drvDate = ([Management.ManagementDateTimeConverter]::ToDateTime([string]$vc.DriverDate)).ToString("yyyy-MM-dd") }
        } catch { $drvDate = [string]$vc.DriverDate }
    } elseif ($matchedReg -and $matchedReg.DriverDate) {
        $drvDate = $matchedReg.DriverDate
    }

    $resText = if ($vc.CurrentHorizontalResolution -and $vc.CurrentVerticalResolution) {
        "$($vc.CurrentHorizontalResolution) x $($vc.CurrentVerticalResolution) @ $($vc.CurrentRefreshRate) Hz"
    } else { "当前未连接活动输出显示器" }

    $gFlags = New-Object System.Collections.Generic.List[string]
    $gLevel = "GOOD"
    $gVerdict = if ($isIntegrated) { "正常 (集成核显)" } else { "靠谱 (正规独立显卡)" }

    if ($IsVirtualMachine -or $gName -match "Hyper-V|VMware|Parallels|QEMU|VirtIO") {
        $gVerdict = "虚拟化显卡"
        $gFlags.Add("虚拟机图形适配器，状态正常。")
    } elseif ($gName -match "Microsoft 基本显示适配器|Microsoft Basic Display Adapter") {
        $gLevel = "WARN"
        $gVerdict = "未安装显卡驱动！"
        $gFlags.Add("当前处于系统默认「Microsoft 基本显示适配器」无驱动状态（PCI ID: VEN_${gVen}&DEV_${gDev}）！请前往 NVIDIA/AMD/Intel 官网安装显卡驱动；若安装官方驱动后黑屏或报 Code 43，则需警惕假卡或显卡硬件损坏。")
    } else {
        if ($errCode -ne 0) {
            $gLevel = "BAD"
            $gVerdict = "硬件/驱动故障 (Code $errCode)"
            $gFlags.Add("严重异常：$(Get-PnpErrorDescription -Code $errCode)")
        }

        # 刷 BIOS 假卡猎杀 (电商百元假 GTX 1050Ti / 1060 / 960 典型特征：老核心 DEV < 0x1300 或显存 <= 1GB 或锁死 388/391 远古驱动)
        if ($gVen -eq "10DE" -and $gName -match "GTX (960|970|1050|1060)" -and ($gDev -match "^(06|0A|0D|0E|0F|10|11|12)" -or ($vramBytes -gt 0 -and $vramBytes -le 1100000000))) {
            $gLevel = "BAD"
            $gVerdict = "高危报警：疑似刷 BIOS 假显卡！"
            $gFlags.Add("严重假卡报警：显卡名称显示为 [$gName]，但底层 PCI 核心代号 (DEV_$gDev) 或真实显存 ($vramText) 与正品严重不符！这是典型的用十多年前报废 GTS450/GTX550Ti 强刷假 BIOS 冒充的电商假显卡！")
        }

        # 矿卡重灾区客观验机提醒
        if ($gName -match "RX ?(470|480|570|580|590)\b|2048SP|P106-|CMP \d+HX|RX 5700") {
            if ($gLevel -eq "GOOD") { $gLevel = "WARN"; $gVerdict = "需警惕 (历史矿卡翻新重灾区型号)" }
            $gFlags.Add("矿卡防坑提醒：[$gName] 属于历史上大规模挖矿重灾区型号（市面上宣称「全新 RX 580 8G」几乎 100% 为拆机矿卡核心/显存重植翻新卡），建议用 FurMark / 3DMark TimeSpy 满载烤机测试是否花屏或过热掉驱动。")
        } elseif ($gName -match "RTX 30(60 Ti|70|70 Ti|80|90)\b" -and (-not $isLaptop)) {
            $gFlags.Add("二手验卡参考：桌面端 [$gName] 早期批次曾经历过以太坊矿潮，若为近期购入的二手卡，建议跑 3DMark 压力测试核验稳定性。")
        }

        if ($subVendorCode -eq "10DE" -and (-not $isLaptop) -and $gName -match "GeForce") {
            $gFlags.Add("板卡来源提示：子系统厂商 ID 为 NVIDIA 公版默认代码 (10DE)，既可能是 NVIDIA 官方公版 (FE)，也常见于部分未申请独立子系统 ID 的二三线贴牌卡，请结合显卡实物外观核对。")
        } elseif ($subVendorCode -and $PciSubsysVendorMap.ContainsKey($subVendorCode)) {
            $gFlags.Add("板卡品牌溯源：底层 PCI 子系统验证为【$($PciSubsysVendorMap[$subVendorCode])】出品，驱动日期 $drvDate。")
        }

        if ($gFlags.Count -eq 0) {
            $gFlags.Add("图形芯片与驱动程序工作状态正常。")
        }
    }

    $GpuResults += [PSCustomObject]@{
        Index        = $gpuIdx
        Name         = $gName
        ChipVendor   = $chipVendor
        BoardPartner = $boardPartner
        IsIntegrated = $isIntegrated
        VramText     = $vramText
        DriverVer    = $drvVer
        DriverDate   = $drvDate
        OutputMode   = $resText
        PnpId        = $pnpId
        Level        = $gLevel
        Verdict      = $gVerdict
        Flags        = $gFlags
    }
}

if ($GpuTdrEvents.Count -gt 0 -and $GpuResults.Count -gt 0) {
    $targetGpu = @($GpuResults | Where-Object { -not $_.IsIntegrated }) | Select-Object -First 1
    if (-not $targetGpu) { $targetGpu = $GpuResults[0] }
    $targetGpu.Flags.Add("掉驱动日志警告：近 90 天内系统记录到 $($GpuTdrEvents.Count) 次显卡驱动超时崩溃恢复 (Display 4101，最近一次: $($GpuTdrEvents[0].Time))！若频繁黑屏闪退，请排查显卡散热、电源供电线或用 DDU 重装稳定版驱动。")
    if ($targetGpu.Level -eq "GOOD" -and $GpuTdrEvents.Count -ge 3) {
        $targetGpu.Level = "WARN"
        $targetGpu.Verdict += " (近期多次掉驱动)"
    }
}

$GpuOverallLevel = Get-WorstLevel -Levels @($GpuResults | ForEach-Object { $_.Level })
$GpuOverallTitle = switch ($GpuOverallLevel) {
    "BAD"  { "异常 / 高风险 (检出显卡故障或假卡特征)" }
    "WARN" { "一般 / 需留意 (未装驱动、矿卡高发型号或掉驱动记录)" }
    default { "靠谱 (显卡身份正宗且状态正常)" }
}

# ============================================================================
# 模块 4：显示器与笔记本内屏面板 EDID 深度解码
# ============================================================================

$MonitorResults = @()
$monIdx = 0

# 优先读取 root\wmi WmiMonitorID (仅包含当前真正通电激活连接的屏幕，无历史鬼影)
$wmiMonIds = @(Get-SafeCim -Namespace "root\wmi" -ClassName "WmiMonitorID" | Where-Object { $_.Active -ne $false })
$wmiMonParams = @(Get-SafeCim -Namespace "root\wmi" -ClassName "WmiMonitorBasicDisplayParams")

foreach ($wm in $wmiMonIds) {
    $monIdx++
    $instName = [string]$wm.InstanceName
    $mfgCode = if ($wm.ManufacturerName) { ([char[]]($wm.ManufacturerName | Where-Object { $_ -gt 0 })).ForEach({ [char]$_ }) -join "" } else { "" }
    $prodCode = if ($wm.ProductCodeID)   { ([char[]]($wm.ProductCodeID    | Where-Object { $_ -gt 0 })).ForEach({ [char]$_ }) -join "" } else { "" }
    $friendly = if ($wm.UserFriendlyName){ ([char[]]($wm.UserFriendlyName | Where-Object { $_ -gt 0 })).ForEach({ [char]$_ }) -join "" } else { "" }
    $monSn    = if ($wm.SerialNumberID)  { ([char[]]($wm.SerialNumberID   | Where-Object { $_ -gt 0 })).ForEach({ [char]$_ }) -join "" } else { "" }
    $yr       = if ($wm.YearOfManufacture) { [int]$wm.YearOfManufacture } else { 0 }
    $wk       = if ($wm.WeekOfManufacture) { [int]$wm.WeekOfManufacture } else { 0 }

    # 进一步从注册表原始 128 字节 EDID 提取笔记本内屏的精确液晶面板工程料号 (如 NE160QDM-NY1 / BOE0A8F)
    $panelModelStr = ""
    $pnpShort = ($instName -replace "_0$", "")
    if ($pnpShort) {
        try {
            $edidBytes = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Enum\$pnpShort\Device Parameters" -ErrorAction SilentlyContinue).EDID
            if ($edidBytes -and $edidBytes.Length -ge 128) {
                # 扫描 EDID 4 个 18 字节描述符块 (偏移 54, 72, 90, 108) 中的 ASCII 字符串块 (Tag 0xFE 或 0xFC)
                foreach ($dOff in @(54, 72, 90, 108)) {
                    if ($edidBytes[$dOff] -eq 0 -and $edidBytes[$dOff + 1] -eq 0 -and $edidBytes[$dOff + 3] -in @(0xFE, 0xFC)) {
                        $strTxt = ([System.Text.Encoding]::ASCII.GetString($edidBytes, $dOff + 5, 13)).Trim() -replace "[\x00-\x1F]", ""
                        if ($strTxt -and $strTxt -ne $friendly) { $panelModelStr = $strTxt }
                    }
                }
            }
        } catch {}
    }

    # 计算物理对角线英寸
    $sizeInchText = "未知尺寸"
    $mp = $wmiMonParams | Where-Object { $_.InstanceName -eq $instName } | Select-Object -First 1
    if ($mp -and $mp.MaxHorizontalImageSize -gt 0 -and $mp.MaxVerticalImageSize -gt 0) {
        $diagCm = [Math]::Sqrt([Math]::Pow($mp.MaxHorizontalImageSize, 2) + [Math]::Pow($mp.MaxVerticalImageSize, 2))
        $diagIn = [Math]::Round($diagCm / 2.54, 1)
        if ($diagIn -ge 6 -and $diagIn -le 120) {
            $sizeInchText = "约 ${diagIn} 英寸 ($($mp.MaxHorizontalImageSize) x $($mp.MaxVerticalImageSize) cm)"
        }
    }

    $vendorDisplay = if ($mfgCode -and $EdidVendorMap.ContainsKey($mfgCode)) { "$($EdidVendorMap[$mfgCode]) [$mfgCode]" }
                     elseif ($mfgCode) { "厂商代码 [$mfgCode]" }
                     else { "未知面板厂商" }
    if ($mfgCode -and -not $EdidVendorMap.ContainsKey($mfgCode) -and -not $IsVirtualMachine) {
        Add-Unrecognized -Category "显示器/屏幕面板" -Name $(if ($friendly) { $friendly } elseif ($panelModelStr) { $panelModelStr } else { "${mfgCode}${prodCode}" }) -Identifiers "EDID=${mfgCode}${prodCode}; Panel=$panelModelStr" -Missing "EDID 厂商代码 $mfgCode 未收录"
    }

    $dispTitle = if ($friendly) { $friendly } elseif ($panelModelStr) { $panelModelStr } elseif ($mfgCode -or $prodCode) { "${mfgCode}${prodCode}" } else { "显示器 #$monIdx" }
    $dateStr   = if ($yr -gt 1995) { "${yr} 年第 ${wk} 周" } else { "-" }

    $MonitorResults += [PSCustomObject]@{
        Index       = $monIdx
        Name        = $dispTitle.Trim()
        Vendor      = $vendorDisplay
        PanelCode   = if ($panelModelStr) { "$panelModelStr (ID: ${mfgCode}${prodCode})" } else { "${mfgCode}${prodCode}" }
        SizeText    = $sizeInchText
        MfgDate     = $dateStr
        Serial      = if ($monSn -and $monSn -ne "0") { $monSn.Trim() } else { "-" }
    }
}

# ============================================================================
# 模块 5：内存条深度检测 (SMBIOS Type 17 + SPD 唯一序列号与通道/频率核查)
# ============================================================================

Write-Host "[4/6] 正在深度核验内存条 SPD 档案与固态/硬盘底层 SMART (0E/03)..." -ForegroundColor Gray

$smbiosType17List = @()
try {
    $rawSmbios = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\mssmbios\Data" -ErrorAction Stop).SMBiosData
    if ($rawSmbios -and $rawSmbios.Length -gt 16) {
        $idx = 8
        while ($idx -lt ($rawSmbios.Length - 4)) {
            $t = [int]$rawSmbios[$idx]; $l = [int]$rawSmbios[$idx + 1]
            if ($l -lt 4 -or ($idx + $l) -gt $rawSmbios.Length) { break }
            $strPos = $idx + $l; $strs = @()
            if ($strPos -lt ($rawSmbios.Length - 1) -and $rawSmbios[$strPos] -eq 0 -and $rawSmbios[$strPos + 1] -eq 0) {
                $strPos += 2
            } else {
                while ($strPos -lt $rawSmbios.Length) {
                    $sBegin = $strPos
                    while ($strPos -lt $rawSmbios.Length -and $rawSmbios[$strPos] -ne 0) { $strPos++ }
                    if ($strPos -gt $sBegin) { $strs += [System.Text.Encoding]::ASCII.GetString($rawSmbios, $sBegin, $strPos - $sBegin) } else { $strs += "" }
                    $strPos++
                    if ($strPos -lt $rawSmbios.Length -and $rawSmbios[$strPos] -eq 0) { $strPos++; break }
                }
            }
            if ($t -eq 17 -and $l -ge 28) {
                $sizeWord = [BitConverter]::ToUInt16($rawSmbios, $idx + 12)
                if ($sizeWord -gt 0 -and $sizeWord -ne 0xFFFF) {
                    $devLocIdx = [int]$rawSmbios[$idx + 16]; $bankLocIdx = [int]$rawSmbios[$idx + 17]
                    $ranks = ([int]$rawSmbios[$idx + 27]) -band 0x0F
                    $modMfgHex = if ($l -ge 42) { "{0:X2}{1:X2}" -f $rawSmbios[$idx + 40], $rawSmbios[$idx + 41] } else { "" }
                    $dramMfgHex = if ($l -ge 78) { "{0:X2}{1:X2}" -f $rawSmbios[$idx + 76], $rawSmbios[$idx + 77] } else { "" }
                    $devLocStr = if ($devLocIdx -ge 1 -and $devLocIdx -le $strs.Count) { $strs[$devLocIdx - 1] } else { "" }
                    $bankLocStr = if ($bankLocIdx -ge 1 -and $bankLocIdx -le $strs.Count) { $strs[$bankLocIdx - 1] } else { "" }
                    $smbiosType17List += [PSCustomObject]@{
                        DeviceLocator = $devLocStr.Trim(); BankLabel = $bankLocStr.Trim()
                        Ranks = $ranks; ModMfgHex = $modMfgHex; DramMfgHex = $dramMfgHex
                    }
                }
            }
            $idx = $strPos
        }
    }
} catch {}

$rawRamSticks = @(Get-SafeCim -ClassName "Win32_PhysicalMemory")
$memTypeMap = @{ 20 = "DDR"; 21 = "DDR2"; 24 = "DDR3"; 26 = "DDR4"; 29 = "LPDDR3"; 30 = "LPDDR4 / LPDDR4X"; 34 = "DDR5"; 35 = "LPDDR5 / LPDDR5X" }
$formFactorMap = @{ 8 = "DIMM (台式机插槽)"; 12 = "SODIMM (笔记本插槽)"; 13 = "板载颗粒 (Row of chips)"; 15 = "板载裸片"; 16 = "BGA 板载焊死" }

$RamResults = @()
$stickIndex = 0
foreach ($st in $rawRamSticks) {
    $stickIndex++
    $devLoc  = if ($st.DeviceLocator) { ([string]$st.DeviceLocator).Trim() } else { "Slot #$stickIndex" }
    $bankLbl = if ($st.BankLabel)     { ([string]$st.BankLabel).Trim() }     else { "" }
    $mfgTrim = if ($null -ne $st.Manufacturer) { ([string]$st.Manufacturer).Trim() } else { "" }
    $pnTrim  = if ($null -ne $st.PartNumber)   { ([string]$st.PartNumber).Trim() }   else { "" }
    $snTrim  = if ($null -ne $st.SerialNumber) { ([string]$st.SerialNumber).Trim() } else { "" }

    $t17 = $smbiosType17List | Where-Object { $_.DeviceLocator -eq $devLoc -and ($bankLbl -eq "" -or $_.BankLabel -eq $bankLbl) } | Select-Object -First 1
    if (-not $t17 -and $stickIndex -le $smbiosType17List.Count) { $t17 = $smbiosType17List[$stickIndex - 1] }
    $rankText = if ($t17 -and $t17.Ranks -gt 0) { "$($t17.Ranks)R" } else { "-" }
    $jedecHex = if ($t17 -and $t17.ModMfgHex -and $t17.ModMfgHex -ne "0000") { $t17.ModMfgHex } else { "" }

    $memTypeCode = if ($st.SMBIOSMemoryType) { [int]$st.SMBIOSMemoryType } elseif ($st.MemoryType) { [int]$st.MemoryType } else { 0 }
    $memTypeStr  = if ($memTypeMap.ContainsKey($memTypeCode)) { $memTypeMap[$memTypeCode] } else { "DRAM (Type $memTypeCode)" }
    $ffCode      = if ($st.FormFactor) { [int]$st.FormFactor } else { 0 }
    $ffStr       = if ($formFactorMap.ContainsKey($ffCode)) { $formFactorMap[$ffCode] } else { "FormFactor $ffCode" }

    $isSoldered = $false
    if (@(29, 30, 35) -contains $memTypeCode -or @(13, 15, 16) -contains $ffCode -or "$devLoc $bankLbl" -match "Onboard|Soldered|BGA|Row of chips|System Board Memory|Package") {
        $isSoldered = $true
    } elseif ($IsArmPlatform -and $cpuName -notmatch "Ampere|Altra") {
        $isSoldered = $true
    } elseif ($isHandheld) {
        $isSoldered = $true
    }

    $brandInfo  = Get-MemoryBrandInfo -ManufacturerRaw $mfgTrim -PartNumberRaw $pnTrim -JedecHex $jedecHex
    if (-not $brandInfo.IsKnown -and $brandInfo.Tier -ne 3 -and -not $IsVirtualMachine) {
        Add-Unrecognized -Category "内存条 (RAM)" -Name "$mfgTrim $pnTrim" -Identifiers "Manufacturer=$mfgTrim; PartNumber=$pnTrim; JEDEC=$jedecHex; Type=$memTypeCode" -Missing "内存厂商/料号未收录于品牌库"
    }
    $ratedSpeed = if ($st.Speed) { [int]$st.Speed } else { 0 }
    $currSpeed  = if ($st.ConfiguredClockSpeed) { [int]$st.ConfiguredClockSpeed } else { $ratedSpeed }
    $voltMv     = if ($st.ConfiguredVoltage) { [int]$st.ConfiguredVoltage } else { 0 }
    $voltStr    = if ($voltMv -gt 0 -and $voltMv -lt 5000) { "$([Math]::Round($voltMv / 1000.0, 2)) V" } else { "-" }

    $RamResults += [PSCustomObject]@{
        Index           = $stickIndex
        Slot            = "$bankLbl / $devLoc".Trim(" /")
        BankLabel       = $bankLbl
        DeviceLocator   = $devLoc
        CapacityBytes   = [double]$st.Capacity
        CapacityText    = Format-RamSize -Bytes ([double]$st.Capacity)
        MemoryType      = $memTypeStr
        FormFactor      = $ffStr
        IsSoldered      = $isSoldered
        Ranks           = $rankText
        RatedSpeed      = $ratedSpeed
        CurrentSpeed    = $currSpeed
        Voltage         = $voltStr
        ManufacturerRaw = if ([string]::IsNullOrWhiteSpace($mfgTrim)) { "(空)" } else { $mfgTrim }
        PartNumberRaw   = if ([string]::IsNullOrWhiteSpace($pnTrim))  { "(空白 - 未烧录料号)" } else { $pnTrim }
        SerialNumberRaw = if ([string]::IsNullOrWhiteSpace($snTrim))  { "(空白)" } else { $snTrim }
        BrandDisplay    = $brandInfo.DisplayBrand
        BrandTier       = $brandInfo.Tier
        BrandIsKnown    = $brandInfo.IsKnown
        Flags           = New-Object System.Collections.Generic.List[string]
        StickVerdict    = "靠谱"
        StickLevel      = "GOOD"
    }
}

$removableSticks = @($RamResults | Where-Object { (-not $_.IsSoldered) -and (-not $IsVirtualMachine) })
$serialGroups = @{}
foreach ($rs in $removableSticks) {
    $s = $rs.SerialNumberRaw
    if ($s -ne "(空白)" -and $s -notmatch "^(0+|F+|None|Unknown|Not Specified|SerNum\d*|12345678\d*)$") {
        if (-not $serialGroups.ContainsKey($s)) { $serialGroups[$s] = 0 }
        $serialGroups[$s] = $serialGroups[$s] + 1
    }
}

$RamOverallLevel = "GOOD"
$RamOverallTitle = "靠谱 (正规品牌内存)"
$RamFindings = New-Object System.Collections.Generic.List[string]
$RamAdvices  = New-Object System.Collections.Generic.List[string]

if ($RamResults.Count -eq 0) {
    $totMemText = if ($csObj -and $csObj.TotalPhysicalMemory) { Format-RamSize -Bytes ([double]$csObj.TotalPhysicalMemory) } else { "未知" }
    if ($IsVirtualMachine) {
        $RamOverallTitle = "虚拟化分配内存 ($totMemText)"
        $RamFindings.Add("当前为虚拟机环境，分配物理内存约 $totMemText。")
    } elseif ($IsArmPlatform -and $csObj -and $csObj.TotalPhysicalMemory -gt 0) {
        $RamOverallTitle = "正常 (ARM 板载/封装集成内存 $totMemText)"
        $RamFindings.Add("当前为 Windows on ARM 设备 ($cpuName)，总物理内存 $totMemText；ARM 固件未生成传统插槽 SMBIOS Type 17 表，属板载集成正常架构。")
    } else {
        $RamOverallLevel = "WARN"
        $RamOverallTitle = "未能读取到物理内存 SPD 信息 (系统总内存 $totMemText)"
        $RamFindings.Add("WMI 未返回 Win32_PhysicalMemory 记录。")
    }
} else {
    foreach ($r in $RamResults) {
        if ($IsVirtualMachine) {
            $r.StickVerdict = "虚拟机内存"; $r.Flags.Add("虚拟化平台分配的内存块。"); continue
        }
        if ($r.IsSoldered) {
            $r.Flags.Add("板载焊死 / SoC 封装内存 (LPDDR/BGA)，主板原厂贴片设计，无独立 SPD 序列号属正常现象。")
            if ($r.BrandTier -eq 3) { $r.StickVerdict = "正常 (板载集成内存)"; $r.StickLevel = "GOOD" }
            continue
        }

        $hasBlankMfg = ($r.ManufacturerRaw -match "^(\(空\)|Unknown|Undefined|Not Specified|0000|FFFF)$")
        $hasBlankPn  = ($r.PartNumberRaw -match "^\(空白|^Undefined|^Not Specified|^Unknown|^DDR[345]$")
        $isDupSn     = ($serialGroups.ContainsKey($r.SerialNumberRaw) -and $serialGroups[$r.SerialNumberRaw] -ge 2)
        $isDummySn   = ($r.SerialNumberRaw -eq "(空白)" -or $r.SerialNumberRaw -match "^(0+|F+|12345678\d*|SerNum\d*|None|Unknown)$")

        if ($isDupSn) {
            $r.Flags.Add("严重异常：与另一根内存拥有完全相同的序列号 ($($r.SerialNumberRaw))！正规内存每根序列号唯一，这是小厂用同一 SPD 模板批量克隆刷写的典型「寨条」特征。")
            $r.StickLevel = "BAD"
        }
        if ($hasBlankMfg) {
            $r.Flags.Add("异常：SPD 未写入正规 JEDEC 制造商代码 (显示为 $($r.ManufacturerRaw))。")
            if ($r.StickLevel -ne "BAD") { $r.StickLevel = "WARN" }
        }
        if ($hasBlankPn) {
            $r.Flags.Add("异常：SPD 部件型号 (Part Number) 为空白或无效占位符。")
            if ($r.StickLevel -ne "BAD") { $r.StickLevel = "WARN" }
        }
        if ($hasBlankMfg -and $hasBlankPn) { $r.StickLevel = "BAD" }
        if ($isDummySn) {
            if ($r.BrandIsKnown -and -not $hasBlankPn) {
                $r.Flags.Add("提示：未烧录独立序列号 ($($r.SerialNumberRaw))，但品牌与型号完整（部分国产/二线正规批次常见做法）。")
            } else {
                $r.Flags.Add("异常：序列号为空或默认占位符 ($($r.SerialNumberRaw))，且缺乏正规品牌与料号信息。")
                $r.StickLevel = "BAD"
            }
        }

        if ($r.StickLevel -eq "BAD") { $r.StickVerdict = "不靠谱 (典型白牌 / 寨条特征)" }
        elseif ($r.StickLevel -eq "WARN" -or $r.BrandTier -ge 3) { $r.StickLevel = "WARN"; $r.StickVerdict = "存疑 / 小众品牌 (需核对实物标签)" }
        elseif ($r.BrandTier -eq 2) { $r.StickVerdict = "较靠谱 (主流国产/二线正规品牌)" }
        else { $r.StickVerdict = "靠谱 (一线原厂 / 知名大厂)" }

        if ($r.Flags.Count -eq 0) { $r.Flags.Add("SPD 厂商、型号与唯一序列号均规范完整。") }
    }

    $badRamCount  = @($RamResults | Where-Object { $_.StickLevel -eq "BAD" }).Count
    $warnRamCount = @($RamResults | Where-Object { $_.StickLevel -eq "WARN" }).Count
    if ($badRamCount -gt 0) {
        $RamOverallLevel = "BAD"
        $RamOverallTitle = "不靠谱 (检出三无 SPD / 克隆序列号「寨条」特征)"
        $RamFindings.Add("共有 $badRamCount 根内存条存在「无正规厂商 + 无部件料号 + 克隆重号/占位序列号」特征，属于典型的白牌贴牌条、华强北寨条或整机缩水定制条。")
        $RamAdvices.Add("若属于新购整机且配置单承诺一线品牌内存，建议截图报告直接找商家退换维权；若日常无蓝屏闪退可暂用，并用 TestMem5 跑稳定性测试。")
    } elseif ($warnRamCount -gt 0) {
        $RamOverallLevel = "WARN"
        $RamOverallTitle = "一般 / 存疑 (部分 SPD 信息缺失或冷门品牌)"
        $RamFindings.Add("共有 $warnRamCount 根内存条缺少部分 SPD 标准字段或属于冷门厂商。")
    } else {
        $RamFindings.Add("所有物理内存记录档案正常，未发现山寨克隆刷写痕迹。")
    }

    if (-not $IsVirtualMachine) {
        $totalGiB = [Math]::Round((($RamResults | Measure-Object -Property CapacityBytes -Sum).Sum) / 1073741824.0, 1)
        if ($RamResults.Count -eq 1 -and -not $RamResults[0].IsSoldered) {
            $RamFindings.Add("通道提示：当前仅插入 1 根内存 (${totalGiB} GB 单通道)，核显性能与部分网游帧率会受单通道带宽限制。")
        } elseif ($RamResults.Count -eq 2 -and -not $RamResults[0].IsSoldered) {
            $b0 = $RamResults[0].BankLabel; $b1 = $RamResults[1].BankLabel
            if ($b0 -and $b1 -and $b0 -eq $b1 -and $b0 -match "CHANNEL [AB01]") {
                $RamFindings.Add("插槽警告：两根内存插在了同一通道 ($b0)！请改插主板 A2 + B2 插槽以启用双通道。")
            }
        }
        foreach ($r in $RamResults) {
            if ($r.CurrentSpeed -gt 0 -and $r.RatedSpeed -gt $r.CurrentSpeed) {
                $RamFindings.Add("频率提示：[$($r.Slot)] 标称 $($r.RatedSpeed) MT/s，当前仅运行在 $($r.CurrentSpeed) MT/s（可能未在 BIOS 开启 XMP/EXPO）。")
            } elseif (-not $r.IsSoldered -and $r.MemoryType -eq "DDR4" -and $r.CurrentSpeed -eq 2133) {
                $RamFindings.Add("频率提示：[$($r.Slot)] 当前运行在 DDR4 默频 2133 MT/s，若购买的是高频条请进 BIOS 开启 XMP / DOCP。")
            } elseif (-not $r.IsSoldered -and $r.MemoryType -eq "DDR5" -and $r.CurrentSpeed -eq 4800) {
                $RamFindings.Add("频率提示：[$($r.Slot)] 当前运行在 DDR5 默频 4800 MT/s，若购买的是高频条请进 BIOS 开启 EXPO / XMP。")
            }
        }
    }
}

$memWhea = @($WheaEvents | Where-Object { $_.Message -match "Memory|内存" })
if ($memWhea.Count -gt 0) {
    $RamFindings.Add("严重硬件报错：近 90 天内记录到 $($memWhea.Count) 条涉及内存的 WHEA 底层硬件错误！")
    if ($RamOverallLevel -eq "GOOD") { $RamOverallLevel = "WARN" }
}
foreach ($md in $MemDiagEvents) {
    if ($md.Message -match "错误|硬件问题|error|problem") {
        $RamFindings.Add("历史诊断报警：Windows 内存诊断曾检出内存硬件故障 ($($md.Time))！")
        $RamOverallLevel = "BAD"
    }
}

# ============================================================================
# 模块 6：固态硬盘、机械硬盘与 UFS/eMMC 存储子系统深度体检
# ============================================================================

$pciNvmeControllers = $null
$wmiSmartMap = @{}
if ($IsAdmin) {
    try {
        foreach ($pd in @(Get-SafeCim -Namespace "root\wmi" -ClassName "MSStorageDriver_FailurePredictData")) {
            if ($pd.InstanceName -and $pd.VendorSpecific) {
                $vs = [byte[]]$pd.VendorSpecific; $attrs = @{}
                for ($off = 2; ($off + 11) -lt $vs.Length -and $off -lt 362; $off += 12) {
                    $aid = [int]$vs[$off]
                    if ($aid -gt 0 -and $aid -lt 255) {
                        $attrs[$aid] = [PSCustomObject]@{ Id = $aid; Current = [int]$vs[$off + 3]; Worst = [int]$vs[$off + 4]; Raw = [BitConverter]::ToUInt32($vs, $off + 5) }
                    }
                }
                $wmiSmartMap[$pd.InstanceName.ToUpper()] = $attrs
            }
        }
    } catch {}
}

$physDisks = @()
try { $physDisks = @(Get-PhysicalDisk -ErrorAction Stop) } catch {}
$wmiDisks = @(Get-SafeCim -ClassName "Win32_DiskDrive")
$DiskResults = @()
$diskIndices = if ($wmiDisks.Count -gt 0) { @($wmiDisks | Sort-Object Index | ForEach-Object { [int]$_.Index }) }
               elseif ($physDisks.Count -gt 0) { @($physDisks | Sort-Object { [int]$_.DeviceId } | ForEach-Object { [int]$_.DeviceId }) }
               else { @() }

foreach ($dIdx in $diskIndices) {
    $wd = $wmiDisks  | Where-Object { [int]$_.Index -eq $dIdx }       | Select-Object -First 1
    $pd = $physDisks | Where-Object { "$($_.DeviceId)" -eq "$dIdx" }  | Select-Object -First 1

    $model = if ($pd -and $pd.FriendlyName) { ([string]$pd.FriendlyName).Trim() }
             elseif ($pd -and $pd.Model)    { ([string]$pd.Model).Trim() }
             elseif ($wd -and $wd.Model)    { ([string]$wd.Model).Trim() }
             else { "Disk #$dIdx" }
    $fwVer = if ($pd -and $pd.FirmwareVersion)  { ([string]$pd.FirmwareVersion).Trim() }
             elseif ($wd -and $wd.FirmwareRevision) { ([string]$wd.FirmwareRevision).Trim() }
             else { "未知" }
    $winSn = if ($pd -and $pd.SerialNumber)     { ([string]$pd.SerialNumber).Trim() }
             elseif ($wd -and $wd.SerialNumber) { ([string]$wd.SerialNumber).Trim() }
             else { "未知" }
    $busType = if ($pd -and $pd.BusType) { [string]$pd.BusType }
               elseif ($wd -and $wd.InterfaceType) { [string]$wd.InterfaceType }
               else { "Unknown" }
    if ($wd -and $wd.PNPDeviceID -match "VEN_NVME" -and $busType -eq "SCSI") { $busType = "NVMe" }
    if ($wd -and $wd.InterfaceType -eq "USB") { $busType = "USB" }
    $mediaType = if ($pd -and $pd.MediaType -and $pd.MediaType -ne "Unspecified") { [string]$pd.MediaType } elseif ($busType -eq "NVMe") { "SSD" } else { "SSD/HDD" }
    $sizeBytes = if ($pd -and $pd.Size) { [double]$pd.Size } elseif ($wd -and $wd.Size) { [double]$wd.Size } else { 0 }
    $pnpId     = if ($wd -and $wd.PNPDeviceID) { [string]$wd.PNPDeviceID } else { "" }
    $scsiPort  = if ($wd -and $null -ne $wd.SCSIPort) { [int]$wd.SCSIPort } else { -1 }
    $isUsb     = ($busType -eq "USB" -or $pnpId -match "^USBSTOR\\")

    $parentPciId = ""; $parentService = ""; $pcieLinkText = "-"; $pcieLaneDrop = $false; $pcieSlotGenLimit = $false
    if ($pnpId -and (Get-Command Get-PnpDeviceProperty -ErrorAction SilentlyContinue)) {
        try {
            $parentProp = Get-PnpDeviceProperty -InstanceId $pnpId -KeyName "DEVPKEY_Device_Parent" -ErrorAction SilentlyContinue
            if ($parentProp -and $parentProp.Data) { $parentPciId = [string]$parentProp.Data }
            if ($parentPciId) {
                $svcProp = Get-PnpDeviceProperty -InstanceId $parentPciId -KeyName "{a45c254e-df1c-4efd-8020-67d146a850e0} 6" -ErrorAction SilentlyContinue
                if ($svcProp -and $svcProp.Data) { $parentService = [string]$svcProp.Data }
            }
        } catch {}
    }
    if (-not $parentPciId -and $busType -eq "NVMe") {
        if ($null -eq $pciNvmeControllers) {
            $pciNvmeControllers = @()
            try {
                foreach ($devKey in @(Get-ChildItem -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Enum\PCI" -ErrorAction SilentlyContinue)) {
                    foreach ($ik in @(Get-ChildItem -LiteralPath $devKey.PSPath -ErrorAction SilentlyContinue)) {
                        $ip = Get-ItemProperty -LiteralPath $ik.PSPath -ErrorAction SilentlyContinue
                        if ($ip -and $ip.Service -eq "stornvme") { $pciNvmeControllers += [PSCustomObject]@{ InstanceId = "PCI\$($devKey.PSChildName)\$($ik.PSChildName)" } }
                    }
                }
            } catch {}
        }
        if ($pciNvmeControllers.Count -eq 1) { $parentPciId = $pciNvmeControllers[0].InstanceId }
    }

    $venHex = ""; $devHex = ""; $subsysHex = ""
    if ($parentPciId -match "VEN_([0-9A-Fa-f]{4})&DEV_([0-9A-Fa-f]{4})(?:&SUBSYS_([0-9A-Fa-f]{8}))?") {
        $venHex = $Matches[1].ToUpper(); $devHex = $Matches[2].ToUpper()
        if ($Matches[3]) { $subsysHex = $Matches[3].ToUpper() }
    }

    $isDirectNvmeParent = (-not $parentService -or $parentService -match "^(stornvme|nvme)$")
    if ($isDirectNvmeParent -and $parentPciId -match "^PCI\\" -and (Get-Command Get-PnpDeviceProperty -ErrorAction SilentlyContinue)) {
        try {
            $curSpd = (Get-PnpDeviceProperty -InstanceId $parentPciId -KeyName "{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 9" -ErrorAction SilentlyContinue).Data
            $curWid = (Get-PnpDeviceProperty -InstanceId $parentPciId -KeyName "{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 10" -ErrorAction SilentlyContinue).Data
            $maxSpd = (Get-PnpDeviceProperty -InstanceId $parentPciId -KeyName "{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 11" -ErrorAction SilentlyContinue).Data
            $maxWid = (Get-PnpDeviceProperty -InstanceId $parentPciId -KeyName "{3ab22e31-8264-4b4e-9af5-a8d2d8e33e62} 12" -ErrorAction SilentlyContinue).Data
            if ($curSpd -gt 0 -and $curWid -gt 0) {
                if ($maxSpd -gt 0 -and $maxWid -gt 0) {
                    $pcieLinkText = "当前 PCIe ${curSpd}.0 x${curWid} (盘体最高 PCIe ${maxSpd}.0 x${maxWid})"
                    if ([int]$curWid -lt [int]$maxWid -and [int]$maxWid -le 4) { $pcieLaneDrop = $true }
                    elseif ([int]$curSpd -lt [int]$maxSpd) { $pcieSlotGenLimit = $true }
                } else { $pcieLinkText = "当前 PCIe ${curSpd}.0 x${curWid}" }
            }
        } catch {}
    }

    $nvmeRealSn = ""; $nvmeVerText = ""; $hmbText = "-"; $smartSource = "无"
    $smartTempC = $null; $smartSparePct = $null; $smartSpareThresh = $null; $smartUsedPct = $null
    $smartReadGB = $null; $smartWriteGB = $null; $smartPoh = $null; $smartCycles = $null
    $smartUnsafe = $null; $smart0E = $null; $smart0F = $null; $smartCritWarn = 0
    $sataRealloc = $null; $sataPending = $null; $sataUncorr = $null; $sataCrcErr = $null

    if ($NvmeNativeReady -and (-not $isUsb) -and (-not $IsVirtualMachine)) {
        try {
            $idBytes = [HwInspectorV2.NvmeNative]::GetIdentifyController($dIdx)
            if ($idBytes) {
                $idVid = [BitConverter]::ToUInt16($idBytes, 0); $idSsvid = [BitConverter]::ToUInt16($idBytes, 2)
                if ((-not $venHex -or $parentService -match "iaStor|rcbottom") -and $idVid -gt 0) {
                    $venHex = "{0:X4}" -f $idVid
                    if ($idSsvid -gt 0) { $subsysHex = "0000{0:X4}" -f $idSsvid }
                }
                $nvmeRealSn = [System.Text.Encoding]::ASCII.GetString($idBytes, 4, 20).Trim()
                $verRaw = [BitConverter]::ToUInt32($idBytes, 80)
                if ($verRaw -gt 0) {
                    $nvmeVerText = "NVMe $(($verRaw -shr 16) -band 0xFFFF).$(($verRaw -shr 8) -band 0xFF)"
                }
                $hmpre = [BitConverter]::ToUInt32($idBytes, 272)
                if ($hmpre -gt 0) { $hmbText = "无独立 DRAM 缓存 (HMB 方案，申请主机内存 $([Math]::Round(($hmpre * 4.0) / 1024.0, 1)) MB)" }
                else { $hmbText = "未申请 HMB (配备独立 DRAM 缓存，或早期无 HMB 方案)" }
            }
            $hlBytes = [HwInspectorV2.NvmeNative]::GetSmartHealthLog($dIdx)
            if ($hlBytes) {
                $smartSource      = "NVMe 原生协议 SMART (02h)"
                $smartCritWarn    = [int]$hlBytes[0]
                $tempK            = [BitConverter]::ToUInt16($hlBytes, 1)
                if ($tempK -ge 200 -and $tempK -le 420) { $smartTempC = [int]$tempK - 273 }
                $smartSparePct    = [int]$hlBytes[3]; $smartSpareThresh = [int]$hlBytes[4]; $smartUsedPct = [int]$hlBytes[5]
                $smartReadGB      = [Math]::Round(([BitConverter]::ToUInt64($hlBytes, 32) * 512000.0) / 1000000000.0, 1)
                $smartWriteGB     = [Math]::Round(([BitConverter]::ToUInt64($hlBytes, 48) * 512000.0) / 1000000000.0, 1)
                $smartCycles      = [BitConverter]::ToUInt64($hlBytes, 112)
                $smartPoh         = [BitConverter]::ToUInt64($hlBytes, 128)
                $smartUnsafe      = [BitConverter]::ToUInt64($hlBytes, 144)
                $smart0E          = [BitConverter]::ToUInt64($hlBytes, 160)
                $smart0F          = [BitConverter]::ToUInt64($hlBytes, 176)
            }
        } catch {}
    }

    if ($smartSource -eq "无" -and $pd -and $IsAdmin) {
        try {
            $rc = $pd | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
            if ($rc) {
                $smartSource = "Windows 存储可靠性计数器"
                if ($null -ne $rc.Temperature -and $rc.Temperature -gt 0) { $smartTempC = [int]$rc.Temperature }
                if ($null -ne $rc.Wear) { $smartUsedPct = [int]$rc.Wear }
                if ($null -ne $rc.PowerOnHours) { $smartPoh = [uint64]$rc.PowerOnHours }
                if ($null -ne $rc.ReadErrorsUncorrected -or $null -ne $rc.WriteErrorsUncorrected) {
                    $re = if ($null -ne $rc.ReadErrorsUncorrected) { [uint64]$rc.ReadErrorsUncorrected } else { [uint64]0 }
                    $we = if ($null -ne $rc.WriteErrorsUncorrected) { [uint64]$rc.WriteErrorsUncorrected } else { [uint64]0 }
                    $smart0E = $re + $we
                }
            }
        } catch {}
    }

    if ($pnpId -and $wmiSmartMap.Count -gt 0) {
        $pnpUpper = $pnpId.ToUpper()
        foreach ($k in $wmiSmartMap.Keys) {
            if ($k.Contains($pnpUpper)) {
                $at = $wmiSmartMap[$k]
                if ($smartSource -eq "无") { $smartSource = "ATA/SATA WMI SMART" }
                if ($at.ContainsKey(5))   { $sataRealloc = $at[5].Raw }
                if ($at.ContainsKey(9)  -and $null -eq $smartPoh)    { $smartPoh = $at[9].Raw }
                if ($at.ContainsKey(12) -and $null -eq $smartCycles) { $smartCycles = $at[12].Raw }
                if ($at.ContainsKey(187)) { $sataUncorr = $at[187].Raw }
                if ($at.ContainsKey(194) -and $null -eq $smartTempC -and ($at[194].Raw -band 0xFF) -gt 0) { $smartTempC = [int]($at[194].Raw -band 0xFF) }
                if ($at.ContainsKey(197)) { $sataPending = $at[197].Raw }
                if ($at.ContainsKey(198) -and $null -eq $sataUncorr) { $sataUncorr = $at[198].Raw }
                if ($at.ContainsKey(199)) { $sataCrcErr = $at[199].Raw }
                break
            }
        }
    }

    $ctrlInfo = if ($venHex) { Get-NvmeControllerInfo -VenHex $venHex -DevHex $devHex -SubsysHex $subsysHex -DriverService $parentService } else { $null }
    $brandCls = Get-DiskBrandClassification -Model $model -BusType $busType -MediaType $mediaType -CtrlInfo $ctrlInfo -IsVm $IsVirtualMachine

    if ((-not $isUsb -or $IncludeUsb) -and -not $brandCls.IsVirtual -and -not $IsVirtualMachine) {
        $diskIds = "Model=$model; FW=$fwVer; Bus=$busType; PCI=VEN_$venHex DEV_$devHex SUBSYS_$subsysHex"
        if ($brandCls.IsUnknown) {
            Add-Unrecognized -Category "存储 (SSD/HDD)" -Name $model -Identifiers $diskIds -Missing "硬盘型号未收录于品牌梯队库"
        }
        if ($ctrlInfo -and $ctrlInfo.IsVendorKnown -eq $false) {
            Add-Unrecognized -Category "存储主控" -Name $model -Identifiers $diskIds -Missing "NVMe 主控厂商代码 0x$venHex 未收录"
        } elseif ($ctrlInfo -and $ctrlInfo.IsChipKnown -eq $false) {
            Add-Unrecognized -Category "存储主控" -Name $model -Identifiers $diskIds -Missing "主控厂商已知，但芯片型号代码 0x$devHex 未收录"
        }
    }

    $isUfsOrEmmc = ($busType -in @("UFS", "SD", "MMC", "SCM") -or $parentService -in @("ufs", "sdbus") -or $pnpId -match "\\UFS\\|VEN_UFS|SD\\DISK" -or $brandCls.Category -match "UFS/eMMC")
    if ($isUfsOrEmmc) { $mediaType = "UFS/eMMC"; if ($busType -in @("SCSI", "Unknown", "SCM")) { $busType = "UFS/eMMC 板载总线" } }
    if ($smartSource -match "NVMe") { $mediaType = "SSD"; $busType = "NVMe" }

    $driveResetEvents = @()
    if (-not $isUsb) {
        $candidatePorts = New-Object System.Collections.Generic.List[int]
        if ($scsiPort -ge 0) { $candidatePorts.Add($scsiPort) }
        foreach ($spEntry in $scsiPortMap.Values) {
            foreach ($tgt in $spEntry.Targets) {
                $snMatch  = ($winSn -and $winSn -ne "未知" -and $tgt.SerialNumber -eq $winSn)
                $mdlMatch = ($model -and $tgt.Identifier -and $tgt.Identifier.IndexOf($model, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
                if (($snMatch -or $mdlMatch) -and (-not $candidatePorts.Contains($spEntry.PortNumber))) { $candidatePorts.Add($spEntry.PortNumber) }
            }
        }
        foreach ($cp in $candidatePorts) {
            $cpInt = [int]$cp
            if ($RaidPortEvents.ContainsKey($cpInt)) { foreach ($evObj in $RaidPortEvents[$cpInt]) { $driveResetEvents += $evObj } }
        }
    }
    $driveIoEvents = @()
    $dIdxInt = [int]$dIdx
    if ($HarddiskEvents.ContainsKey($dIdxInt)) { foreach ($evObj in $HarddiskEvents[$dIdxInt]) { $driveIoEvents += $evObj } }

    $flags = New-Object System.Collections.Generic.List[string]
    $advices = New-Object System.Collections.Generic.List[string]
    $level = "GOOD"

    if ($isUsb -and -not $IncludeUsb) {
        $flags.Add("外置 USB 存储设备（默认不纳入本机内置存储评分；如需纳入请加 -IncludeUsb 参数）。")
        $verdictText = "外置 USB 设备 (跳过评分)"
    } elseif ($brandCls.IsVirtual) {
        $flags.Add("虚拟机虚拟磁盘设备。")
        $verdictText = "虚拟化磁盘 (正常)"
    } else {
        if ($brandCls.IsKnownBad) {
            $level = "BAD"
            $flags.Add("品牌/型号风险：识别为 [$($brandCls.BrandName)]，属于三线低价白牌或非主流贴牌阵营，普遍存在颗粒混用（白片/自封降级片）与固件维护缺失风险。")
        } elseif ($brandCls.IsUnknown) {
            $level = "WARN"
            $flags.Add("未收录型号：[$model] 暂未收录于品牌梯队库。「未收录」不等于「不靠谱」，请结合下方主控、序列号与 SMART 指标综合判断，并欢迎通过报告末尾的「未收录硬件反馈」提交该型号。")
        } elseif ($brandCls.Tier -eq 2) {
            $flags.Add("品牌定位：识别为 [$($brandCls.BrandName)]，属主流第三方模组正规品牌。")
        } else {
            $flags.Add("品牌定位：识别为 [$($brandCls.BrandName)]，属一线原厂或正规大厂 OEM 体系，品控靠谱。")
        }

        $effectiveSn = if ($nvmeRealSn) { $nvmeRealSn } else { $winSn }
        $isDummyDiskSn = ($winSn -match "^0000_0000_0000_000[012]\.?$" -or $effectiveSn -match "^(0+|F+|12345678\d*|AA000000.*|SSD\d+)$")
        if ($isDummyDiskSn -and $brandCls.Tier -ge 2) {
            $flags.Add("公版量产特征：系统序列号/EUI 为公版默认占位值 ($winSn)，未做规范单盘唯一标识。")
            if ($level -eq "GOOD") { $level = "WARN" }
        }

        if ($ctrlInfo) {
            if ($ctrlInfo.IsGenericSubsys -and $brandCls.Tier -ge 3) {
                $flags.Add("公版硬件 ID：主控为 [$($ctrlInfo.ChipName)]，PCIe 子系统 ID ($($ctrlInfo.SubsysHex)) 直接使用芯片厂公版默认量产参数，未做品牌定制。")
                $level = "BAD"
            }
            if ($ctrlInfo.VendorHex -eq "1E4B" -and $ctrlInfo.DeviceHex -eq "1602" -and $fwVer -eq "H221130a") {
                $flags.Add("高风险早期固件：检出 [联芸 MAP1602 + 早期公版固件 H221130a] 组合！该早期固件存在过热卡死、PCIe 节能唤醒超时重置、以及异常断电后掉速锁 1500MB/s 或突然掉盘隐患。")
                $level = "BAD"
            }
            if ($ctrlInfo.VendorHex -eq "1DBE" -and $ctrlInfo.DeviceHex -eq "5236") {
                $flags.Add("主控留意项：采用英韧 IG5236 主控，发热量较大，请确保散热马甲贴合良好。")
                if ($level -eq "GOOD") { $level = "WARN" }
            }
        }
        if ($model -match "Samsung SSD 980 PRO" -and $fwVer -match "^3B2QGXA7") {
            $flags.Add("重要固件提醒：三星 980 PRO 检出早期 3B2QGXA7 固件（存在 0E 隐患），请用 Samsung Magician 升级最新固件！")
            if ($level -eq "GOOD") { $level = "WARN" }
        }

        if ($pcieLaneDrop) {
            $flags.Add("通道降速异常：$pcieLinkText —— 实际通道数低于规格（可能 M.2 接触不良、主板共享通道被占或固件掉速 Bug）！")
            if ($level -eq "GOOD") { $level = "WARN" }
        } elseif ($pcieSlotGenLimit) {
            $flags.Add("主板接口提示：$pcieLinkText —— 安装在较低代数的 PCIe 插槽上（如 PCIe 4.0 盘装在 PCIe 3.0 主板），属正常向下兼容。")
        }

        if ($smartCritWarn -gt 0) {
            $flags.Add("SMART 致命警告：NVMe Critical Warning 标志位异常 (0x$("{0:X2}" -f $smartCritWarn))！")
            $level = "BAD"
        }
        if ($null -ne $smart0E -and $smart0E -gt 0) {
            $flags.Add("核心坏块报警：SMART [0E 媒体与数据完整性错误] = $smart0E（健康盘必须为 0）！说明闪存颗粒已出现不可纠正的数据读取/ECC 错误，随时可能损坏文件或掉盘！")
            $level = "BAD"
            $advices.Add("检测到 0E 媒体完整性错误不为 0 ($smart0E)，这是固态颗粒劣化坏块的核心信号，强烈建议立即备份重要数据并尽早更换硬盘！")
        }
        if ($null -ne $smartSparePct) {
            $thresh = if ($null -ne $smartSpareThresh -and $smartSpareThresh -gt 0) { $smartSpareThresh } else { 10 }
            if ($smartSparePct -le $thresh) {
                $flags.Add("备用块耗尽报警：SMART [03 可用备用空间] 仅剩 ${smartSparePct}%（跌破阈值 ${thresh}%）！")
                $level = "BAD"
            } elseif ($smartSparePct -lt 100) {
                $flags.Add("备用块消耗提示：SMART [03 可用备用空间] 为 ${smartSparePct}%（全新健康盘为 100%），说明已动用 $(100 - $smartSparePct)% 冗余备用块替换坏块！")
                if ($smartSparePct -le 95 -and $level -eq "GOOD") { $level = "WARN" }
            }
        }
        if ($null -ne $smartUsedPct -and $smartUsedPct -ge 90) {
            $flags.Add("寿命预警：SMART 已磨损 ${smartUsedPct}%，请做好数据备份。")
            if ($level -eq "GOOD") { $level = "WARN" }
        }
        if ($null -ne $smartTempC -and $smartTempC -ge 70) {
            $flags.Add("高温报警：当前温度高达 ${smartTempC}°C！请检查 M.2 散热马甲与导热垫。")
            if ($level -eq "GOOD") { $level = "WARN" }
        }
        if (($null -ne $sataRealloc -and $sataRealloc -gt 0) -or ($null -ne $sataPending -and $sataPending -gt 0) -or ($null -ne $sataUncorr -and $sataUncorr -gt 0)) {
            $flags.Add("SATA 坏道报警：重映射扇区(05)=$sataRealloc / 待映射扇区(C5)=$sataPending / 无法纠正=$sataUncorr，盘体已存在物理坏道！")
            $level = "BAD"
            $advices.Add("硬盘已出现物理坏道，请立即备份数据并更换硬盘。")
        }
        if ($null -ne $sataCrcErr -and $sataCrcErr -gt 50) {
            $flags.Add("SATA 线材警告：UltraDMA CRC 错误达 $sataCrcErr 次，建议更换 SATA 数据线。")
        }
        if ($null -ne $smartPoh) {
            $pohDays = [Math]::Round($smartPoh / 24.0, 1)
            $writeTB = if ($null -ne $smartWriteGB) { "$([Math]::Round($smartWriteGB / 1000.0, 2)) TB" } else { "未知" }
            $flags.Add("使用累计参考：累计通电 $smartPoh 小时 (约 $pohDays 天)，累计写入 $writeTB。（新购电脑若通电远超 30 小时，需警惕二手翻新/展示机！）")
        }

        if ($driveResetEvents.Count -gt 0) {
            $flags.Add("实锤掉盘前兆/卡死记录：近 90 天内系统日志记录到 $($driveResetEvents.Count) 次控制器超时强行重置 (如 stornvme 129，最近一次: $($driveResetEvents[0].Time))！表现为画面卡住几秒到几十秒，存在掉盘风险。")
            if ($brandCls.Tier -ge 3 -or ($null -ne $smart0E -and $smart0E -gt 0) -or $driveResetEvents.Count -ge 2) { $level = "BAD" }
            elseif ($level -eq "GOOD") { $level = "WARN" }
            if ($pciePowerSetting -notmatch "^已关闭") {
                $advices.Add("针对 stornvme 129 重置：建议在电源选项高级设置中将【PCI Express -> 链接状态电源管理】设为【关闭】，并检查散热。")
            }
        }
        $badDiskIo = @($driveIoEvents | Where-Object { $_.Id -in @(7, 153, 154) })
        if ($badDiskIo.Count -gt 0) {
            $flags.Add("系统磁盘错误日志：近 90 天内记录到 $($badDiskIo.Count) 条底层坏块或 I/O 重试/失败事件！")
            $level = "BAD"
        }

        if ($level -eq "BAD") {
            $verdictText = "不靠谱 / 高风险预警"
            if ($advices.Count -eq 0) { $advices.Add("切勿将唯一的重要资料仅存于该盘，请立即开启云同步或异地备份；主力系统盘建议更换为致态、铠侠、三星、西数、海力士等一线原厂固态。") }
        } elseif ($level -eq "WARN") {
            if ($brandCls.IsUnknown -and (-not $isDummyDiskSn) -and (-not $pcieLaneDrop) -and $driveResetEvents.Count -eq 0) {
                $verdictText = "待收录型号 (底层指标正常，欢迎反馈)"
            } else {
                $verdictText = "一般 / 存在需留意项"
            }
            if ($advices.Count -eq 0) { $advices.Add("建议定期备份重要数据并关注 SMART 状态。") }
        } else {
            $verdictText = "靠谱 (品牌正规且健康良好)"
            $advices.Add("当前品牌定位与底层健康指标均正常。")
        }
    }

    $ctrlSummary = if ($isUfsOrEmmc) { "SoC 板载 UFS / eMMC 主机控制器 (嵌入式闪存)" }
                   elseif ($ctrlInfo) { "$($ctrlInfo.ChipName) [$($ctrlInfo.VendorName) | PCI\VEN_$($ctrlInfo.VendorHex)&DEV_$($ctrlInfo.DeviceHex)]" }
                   elseif ($busType -eq "SATA") { "SATA 接口控制器 (AHCI)" }
                   elseif ($isUsb) { "USB 桥接芯片" }
                   else { "未知 / RAID 或虚拟机层隐藏" }

    $DiskResults += [PSCustomObject]@{
        Index           = $dIdx
        Model           = $model
        BrandName       = $brandCls.BrandName
        BrandTier       = $brandCls.Tier
        IsUsb           = $isUsb
        BusType         = if ($nvmeVerText) { "$busType ($nvmeVerText)" } else { $busType }
        MediaType       = $mediaType
        CapacityText    = Format-BytesHuman -Bytes $sizeBytes
        Firmware        = $fwVer
        SerialNumber    = if ($nvmeRealSn -and $nvmeRealSn -ne $winSn) { "$nvmeRealSn (系统映射: $winSn)" } else { $winSn }
        Controller      = $ctrlSummary
        SubsysHex       = if ($ctrlInfo -and $ctrlInfo.SubsysHex) { $ctrlInfo.SubsysHex } else { "-" }
        HmbArchitecture = $hmbText
        PcieLink        = $pcieLinkText
        SmartSource     = $smartSource
        TempC           = if ($null -ne $smartTempC) { "${smartTempC} °C" } else { "-" }
        HealthPct       = if ($null -ne $smartUsedPct) { "$([Math]::Max(0, 100 - $smartUsedPct))% (磨损 ${smartUsedPct}%)" } else { "-" }
        SparePct        = if ($null -ne $smartSparePct) { "${smartSparePct}% (阈值 ${smartSpareThresh}%)" } else { "-" }
        HostReads       = if ($null -ne $smartReadGB)  { if ($smartReadGB -ge 1000)  { "$([Math]::Round($smartReadGB / 1000.0, 2)) TB" }  else { "${smartReadGB} GB" } }  else { "-" }
        HostWrites      = if ($null -ne $smartWriteGB) { if ($smartWriteGB -ge 1000) { "$([Math]::Round($smartWriteGB / 1000.0, 2)) TB" } else { "${smartWriteGB} GB" } } else { "-" }
        PowerOnHours    = if ($null -ne $smartPoh) { "$smartPoh 小时 (约 $([Math]::Round($smartPoh / 24.0, 1)) 天)" } else { "-" }
        PowerCycles     = if ($null -ne $smartCycles) { "$smartCycles 次" } else { "-" }
        UnsafeShutdowns = if ($null -ne $smartUnsafe) { "$smartUnsafe 次" } else { "-" }
        MediaErrors0E   = if ($null -ne $smart0E) { "$smart0E" } elseif ($null -ne $sataRealloc) { "重映射=$sataRealloc / 待映射=$sataPending" } else { "-" }
        MediaErrorsRaw  = if ($null -ne $smart0E) { [int64]$smart0E } elseif ($null -ne $sataRealloc) { [int64]$sataRealloc } else { [int64]-1 }
        SpareRaw        = if ($null -ne $smartSparePct) { [int]$smartSparePct } else { -1 }
        ResetCount90d   = $driveResetEvents.Count
        LatestReset     = if ($driveResetEvents.Count -gt 0) { $driveResetEvents[0].Time } else { "-" }
        IoErrCount90d   = $driveIoEvents.Count
        RecentEvents    = @($driveResetEvents + $driveIoEvents | Select-Object -First 6)
        Flags           = $flags
        Advices         = $advices
        Level           = $level
        Verdict         = $verdictText
    }
}

$internalDisks = @($DiskResults | Where-Object { (-not $_.IsUsb) -or $IncludeUsb })
$DiskOverallLevel = if ($internalDisks.Count -eq 0) { "WARN" } else { Get-WorstLevel -Levels @($internalDisks | ForEach-Object { $_.Level }) }
$DiskOverallTitle = switch ($DiskOverallLevel) {
    "BAD"  { "不靠谱 / 存在高风险预警" }
    "WARN" { if ($internalDisks.Count -eq 0) { "未检出内置磁盘" } else { "一般 / 存在需留意项" } }
    default { "靠谱 (正规品牌且健康良好)" }
}

# ============================================================================
# 模块 7：网络通信子系统 (有线网卡防百兆缩水 + Wi-Fi 无线网卡梯队 + 蓝牙)
# ============================================================================

Write-Host "[5/6] 正在检测网卡/Wi-Fi/蓝牙、声卡芯片、雷电/USB4 总线、电池损耗与电源稳定性..." -ForegroundColor Gray

$rawNics = @(Get-SafeCim -ClassName "Win32_NetworkAdapter" | Where-Object {
    $_.PNPDeviceID -and $_.PNPDeviceID -match "^(PCI|USB|SD|ACPI|PCMCIA|VMBUS|XENVIF)\\"
} | Where-Object {
    $_.Name -notmatch "WAN Miniport|Virtual Adapter|VMware Network|VirtualBox Host-Only|TAP-Windows|WireGuard|Tailscale|ZeroTier|Loopback|Bluetooth Device \(Personal Area|Hyper-V Virtual Switch|Clash|Sing-box|Mihomo|Meta Tunnel|Wintun|vEthernet"
})

$NetworkResults = @()
foreach ($nic in $rawNics) {
    $nName = ([string]$nic.Name).Trim()
    $nPnp  = ([string]$nic.PNPDeviceID).ToUpper()
    $isConnected = ($nic.NetConnectionStatus -eq 2)
    $speedBps = if ($nic.Speed -and [double]$nic.Speed -gt 0 -and [double]$nic.Speed -lt 1e13) { [double]$nic.Speed } else { 0 }
    $speedMbps = if ($speedBps -gt 0) { [Math]::Round($speedBps / 1000000.0, 0) } else { 0 }
    $speedText = if ($isConnected -and $speedMbps -gt 0) {
        if ($speedMbps -ge 1000) { "已连接 ($([Math]::Round($speedMbps/1000.0, 1)) Gbps)" } else { "已连接 (${speedMbps} Mbps)" }
    } elseif ($isConnected) { "已连接" } else { "未连接网线/热点" }

    $isWifi = ($nName -match "Wi-Fi|Wireless|WLAN|802\.11|Centrino|Killer\(R\) Wi-Fi|FastConnect|RZ6\d\d|MT79\d\d|RTL88\d\d|AX2\d\d|BE20\d")
    $nType  = if ($isWifi) { "无线网卡 (Wi-Fi)" } else { "有线网卡 (Ethernet)" }
    $nLevel = "GOOD"
    $nNote  = "主流正规网络控制器。"

    if ($nName -match "VirtIO|Hyper-V|VMware|Parallels|E1000") {
        $nNote = "虚拟化网卡适配器。"
    } elseif ($isWifi) {
        if ($nName -match "BE20[012]|QCNCM865|FastConnect 7800|MT792[57]|RZ7\d\d|Wi-Fi 7") {
            $nNote = "新一代旗舰 Wi-Fi 7 无线网卡，规格领先且靠谱。"
        } elseif ($nName -match "AX200|AX201|AX210|AX211|AX411|FastConnect 6900|QCA6390|WCN685x") {
            $nNote = "一线标杆级 Wi-Fi 6 / 6E 无线网卡，稳定性与延迟表现优秀。"
        } elseif ($nName -match "MT7921|MT7922|RZ608|RZ616|MT7902") {
            $nNote = "联发科普及型 Wi-Fi 6/6E 网卡（部分早期驱动在游戏本上曾有休眠掉卡或断流反馈，建议保持最新驱动）。"
        } elseif ($nName -match "RTL8821C|RTL8822C|RTL8851B|RTL8852[ABC]") {
            $nNote = "瑞昱 (小螃蟹) 性价比入门 Wi-Fi 网卡（笔记本常见成本妥协方案，复杂信号环境下延迟表现一般）。"
        } elseif ($nName -match "802\.11n|RTL8188|RTL8192|MT7601") {
            $nLevel = "WARN"
            $nNote = "老旧低速 Wi-Fi 4 (2.4G 单频百兆级) 无线网卡，无法跑满高速宽带。"
        }
    } else {
        # 有线网卡
        if ($nName -match "FE Family|Fast Ethernet|RTL810[12356]E|10/100 ") {
            $nLevel = "WARN"
            $nNote = "防坑警告：检出老旧【百兆有线网卡 (最高 100Mbps)】！在千兆光纤宽带下测速会被死死卡在 10~11 MB/s，属于严重过时或缩水配置！"
        } elseif ($nName -match "I225-V") {
            $nNote = "Intel I225-V 2.5G 网卡（注：早期 B1/B2 步进曾有断流兼容性问题，建议保持新版网卡驱动）。"
        } elseif ($nName -match "I226-V|RTL8125|Killer E3100") {
            $nNote = "主流 2.5G 高速有线网卡，规格靠谱。"
        } elseif ($nName -match "RTL8126|AQC107|AQC113|X550|X710|ConnectX") {
            $nNote = "高端 5G / 10G 万兆高速有线网卡。"
        } elseif ($isConnected -and $speedMbps -eq 100 -and $nName -match "GbE|Gigabit|I219|RTL8111|RTL8168|2\.5G") {
            $nLevel = "WARN"
            $nNote = "网线/端口降速提示：千兆/2.5G 网卡当前仅协商在【100 Mbps 百兆模式】！通常是网线仅接通4芯（劣质网线/水晶头接触不良）或插在了百兆老路由器口上。"
        }
    }

    if ($nNote -eq "主流正规网络控制器。" -and -not $IsVirtualMachine -and
        $nName -notmatch "Realtek|Intel|Killer|Qualcomm|Atheros|MediaTek|Broadcom|Marvell|Aquantia|Mellanox|ASIX|Microsoft|Apple|Ralink|TP-Link|Netgear|D-Link|ASUS|Huawei|Xiaomi|Cypress|Samsung|Hyper-V|VirtIO") {
        $nicHwId = if ($nPnp -match "^[A-Z]+\\([^\\]+)") { $Matches[1] } else { $nPnp }
        Add-Unrecognized -Category "网卡 ($nType)" -Name $nName -Identifiers "HWID=$nicHwId" -Missing "网卡芯片厂商/型号未收录"
    }

    $NetworkResults += [PSCustomObject]@{
        Type   = $nType
        Name   = $nName
        Status = $speedText
        Level  = $nLevel
        Note   = $nNote
    }
}

# 蓝牙控制器
$btDevices = @($allPnp | Where-Object {
    $_.PNPClass -eq "Bluetooth" -and $_.PNPDeviceID -match "^(USB|PCI|ACPI|SD)\\" -and
    $_.Name -notmatch "Enumerator|枚举器|RFCOMM|Service|服务|Transport|LE Generic|Avrcp"
})
foreach ($bt in $btDevices) {
    $btSt = if ($bt.ConfigManagerErrorCode -eq 0) { "工作正常" } else { Get-PnpErrorDescription -Code ([int]$bt.ConfigManagerErrorCode) }
    $btLvl = if ($bt.ConfigManagerErrorCode -eq 0) { "GOOD" } else { "WARN" }
    $NetworkResults += [PSCustomObject]@{
        Type   = "蓝牙控制器 (Bluetooth)"
        Name   = ([string]$bt.Name).Trim()
        Status = $btSt
        Level  = $btLvl
        Note   = if ($bt.Name -match "Generic Bluetooth|CSR") { "通用免驱 USB 蓝牙接收器方案。" } else { "板载/配套无线蓝牙模块。" }
    }
}

# ============================================================================
# 模块 8：声卡真实 Codec 芯片解码、摄像头、Windows Hello 生物识别与雷电/USB4 总线
# ============================================================================

$AudioResults = @()
$audioPnps = @($allPnp | Where-Object {
    $_.PNPClass -eq "MEDIA" -and $_.Name -notmatch "Hands-Free|Avrcp|Virtual Audio|Oray|Steam Streaming|NVIDIA Broadcast"
})
foreach ($au in $audioPnps) {
    $auName = ([string]$au.Name).Trim()
    $auId   = ([string]$au.PNPDeviceID).ToUpper()
    $codecNote = "数字音频或外置音频设备"
    if ($auId -match "(?:HDAUDIO|INTELAUDIO).*VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})") {
        $ck = "$($Matches[1]):$($Matches[2])"
        $codecVen = $Matches[1]; $codecDev = $Matches[2]
        $codecVendorNames = @{ "14F1" = "Conexant / Synaptics"; "1013" = "Cirrus Logic"; "111D" = "IDT"; "8384" = "SigmaTel / IDT"; "1106" = "VIA"; "17AA" = "Lenovo OEM"; "1AEC" = "Wolfson"; "11D4" = "Analog Devices"; "434D" = "C-Media" }
        if ($HdaCodecMap.ContainsKey($ck)) {
            $codecNote = "解码真实声卡芯片：$($HdaCodecMap[$ck])"
        } elseif ($codecVen -eq "10EC") {
            $codecNote = "解码真实声卡芯片：Realtek ALC$($codecDev.TrimStart('0')) 系列板载声卡"
            Add-Unrecognized -Category "声卡芯片" -Name $auName -Identifiers "HDA VEN_$codecVen DEV_$codecDev" -Missing "Realtek Codec 型号代码未收录 (已按编号推测为 ALC$($codecDev.TrimStart('0')))"
        } elseif ($codecVen -in @("10DE", "1002", "8086")) {
            $codecNote = "显卡 HDMI / DisplayPort 数字音频输出通道"
        } elseif ($codecVendorNames.ContainsKey($codecVen)) {
            $codecNote = "解码真实声卡芯片：$($codecVendorNames[$codecVen]) Codec (DEV $codecDev)"
            Add-Unrecognized -Category "声卡芯片" -Name $auName -Identifiers "HDA VEN_$codecVen DEV_$codecDev" -Missing "Codec 具体型号未收录"
        } else {
            $codecNote = "HD Audio Codec ($ck)"
            Add-Unrecognized -Category "声卡芯片" -Name $auName -Identifiers "HDA VEN_$codecVen DEV_$codecDev" -Missing "Codec 厂商代码 0x$codecVen 未收录"
        }
    } elseif ($auId -match "^USB\\") {
        # 部分高端主板 (如 ALC4080/4082) 走内部 USB 总线
        if ($auId -match "VID_0BDA&PID_(4080|4082|4014|402E)") {
            $codecNote = "旗舰级板载 USB 架构声卡芯片 (Realtek ALC4080 / ALC4082 系列)"
        } else {
            $codecNote = "USB 声卡 / 耳机 DAC / 麦克风设备"
        }
    }
    $auSt = if ($au.ConfigManagerErrorCode -eq 0) { "正常" } else { Get-PnpErrorDescription -Code ([int]$au.ConfigManagerErrorCode) }
    $AudioResults += [PSCustomObject]@{
        Name   = $auName
        Detail = $codecNote
        Status = $auSt
    }
}

# 雷电 Thunderbolt / USB4 / 摄像头 / Windows Hello 生物识别 / 传感器清点
$tbUsb4 = @($allPnp | Where-Object { $_.Name -match "Thunderbolt|USB4|雷电" })
$cameras = @($allPnp | Where-Object { $_.PNPClass -in @("Camera", "Image") -and $_.Name -notmatch "Scanner|扫描仪" })
$biometrics = @($allPnp | Where-Object { $_.PNPClass -eq "Biometric" -or $_.Name -match "Fingerprint|Windows Hello|指纹" })
$sensors = @($allPnp | Where-Object { $_.PNPClass -eq "Sensor" })

$FeatureDevices = [PSCustomObject]@{
    Usb4Thunderbolt = if ($tbUsb4.Count -gt 0) { ($tbUsb4 | Select-Object -ExpandProperty Name -Unique) -join " ; " } else { "未检出 USB4 / 雷电控制器 (常规 USB 3.x / 2.0 架构)" }
    Cameras         = if ($cameras.Count -gt 0) { ($cameras | ForEach-Object { "$($_.Name) [$(if($_.ConfigManagerErrorCode -eq 0){'正常'}else{'异常 Code '+$_.ConfigManagerErrorCode})]" }) -join " ; " } else { "无内置/外接摄像头" }
    Biometrics      = if ($biometrics.Count -gt 0) { ($biometrics | ForEach-Object { "$($_.Name) [$(if($_.ConfigManagerErrorCode -eq 0){'正常'}else{'异常 Code '+$_.ConfigManagerErrorCode})]" }) -join " ; " } else { "无指纹 / Windows Hello 生物识别模块" }
    Sensors         = if ($sensors.Count -gt 0) { "检出 $($sensors.Count) 个传感器模块 (重力/陀螺仪/环境光等)" } else { "无移动传感器" }
}

# ============================================================================
# 模块 9：电池损耗/真伪 (笔记本/掌机/平板) 与台式机/整机电源散热稳定性审计
# ============================================================================

$BatteryResults = @()
try {
    $batStatic = @(Get-SafeCim -Namespace "root\wmi" -ClassName "BatteryStaticData")
    $batFull   = @(Get-SafeCim -Namespace "root\wmi" -ClassName "BatteryFullChargedCapacity")
    $batCycle  = @(Get-SafeCim -Namespace "root\wmi" -ClassName "BatteryCycleCount")
    $batStatus = @(Get-SafeCim -Namespace "root\wmi" -ClassName "BatteryStatus")

    for ($bi = 0; $bi -lt $batStatic.Count; $bi++) {
        $bs = $batStatic[$bi]
        $inst = $bs.InstanceName
        $bf = $batFull   | Where-Object { $_.InstanceName -eq $inst } | Select-Object -First 1
        $bc = $batCycle  | Where-Object { $_.InstanceName -eq $inst } | Select-Object -First 1
        $bt = $batStatus | Where-Object { $_.InstanceName -eq $inst } | Select-Object -First 1

        $designMwh = if ($bs.DesignedCapacity) { [double]$bs.DesignedCapacity } else { 0 }
        $fullMwh   = if ($bf -and $bf.FullChargedCapacity) { [double]$bf.FullChargedCapacity } else { 0 }
        $cycles    = if ($bc -and $null -ne $bc.CycleCount) { [int]$bc.CycleCount } else { -1 }
        $bMfg      = if ($bs.ManufactureName) { ([string]$bs.ManufactureName).Trim() } else { "未知电芯厂" }
        $bName     = if ($bs.DeviceName)      { ([string]$bs.DeviceName).Trim() }      else { "内置锂电池" }

        $healthPct = if ($designMwh -gt 0 -and $fullMwh -gt 0) { [Math]::Round(($fullMwh / $designMwh) * 100.0, 1) } else { 0 }
        $wearPct   = if ($healthPct -gt 0) { [Math]::Max(0.0, [Math]::Round(100.0 - $healthPct, 1)) } else { 0 }
        $stateStr  = if ($bt) {
            if ($bt.Charging) { "正在充电" } elseif ($bt.Discharging) { "电池放电使用中" } elseif ($bt.PowerOnline) { "已接通电源适配器" } else { "就绪" }
        } else { "-" }

        $bLvl = "GOOD"; $bNote = "电池容量与健康度状态良好。"
        if ($healthPct -gt 0 -and $healthPct -lt 70) {
            $bLvl = "BAD"
            $bNote = "电池严重老化预警：当前满充容量仅剩设计容量的 ${healthPct}%（已损耗 ${wearPct}%），续航大幅缩水且存在鼓包隐患，建议更换原装电池。"
        } elseif ($healthPct -gt 0 -and $healthPct -lt 82) {
            $bLvl = "WARN"
            $bNote = "电池中度损耗：当前健康度 ${healthPct}%（损耗 ${wearPct}%，循环 $(if($cycles -ge 0){$cycles}else{'未知'}) 次）。若为刚购买的「全新笔记本/掌机」，则明显属于二手翻新/展示机！"
        } elseif ($healthPct -gt 112) {
            $bLvl = "WARN"
            $bNote = "参数异常：满充容量 (${fullMwh} mWh) 异常超出设计容量 (${designMwh} mWh) 达 ${healthPct}%，部分第三方山寨副厂改装电池常见此固件虚标现象。"
        } elseif ($cycles -gt 30) {
            $bNote = "电池健康度 ${healthPct}%（损耗 ${wearPct}%），累计循环 $cycles 次。（注：全新未拆封新机循环次数通常为 0~5 次）。"
        }

        $BatteryResults += [PSCustomObject]@{
            Name           = "$bMfg $bName".Trim()
            DesignCap      = if ($designMwh -gt 0) { "$([Math]::Round($designMwh/1000.0, 1)) Wh ($designMwh mWh)" } else { "未知" }
            FullChargeCap  = if ($fullMwh -gt 0)   { "$([Math]::Round($fullMwh/1000.0, 1)) Wh ($fullMwh mWh)" }     else { "未知" }
            HealthText     = if ($healthPct -gt 0) { "健康度 ${healthPct}% (损耗 ${wearPct}%)" } else { "未知" }
            Cycles         = if ($cycles -ge 0)    { "$cycles 次" } else { "固件未上报" }
            PowerState     = $stateStr
            Level          = $bLvl
            Note           = $bNote
        }
    }
} catch {}

# 整机电源供电 (PSU) 与散热重启稳定性评估
$PowerStabilityLevel = "GOOD"
$PowerStabilityNotes = New-Object System.Collections.Generic.List[string]
if ($KernelPower41.Count -ge 5) {
    $PowerStabilityLevel = "WARN"
    $PowerStabilityNotes.Add("高频意外断电/死机警告：近 90 天内系统记录到 $($KernelPower41.Count) 次 Kernel-Power 41 意外断电强行重启（最近一次: $($KernelPower41[0])）！注：台式机电源 (PSU) 无数据线向系统汇报型号，若电脑在高负载游戏时直接黑屏重启且无蓝屏代码 ($BsodCount90d 次蓝屏)，头号嫌疑就是【虚标劣质电源供电不足触发断电保护】或 CPU/显卡严重过热！")
} elseif ($KernelPower41.Count -gt 0) {
    $PowerStabilityNotes.Add("近 90 天共有 $($KernelPower41.Count) 次非正常关机/断电重启记录 (Kernel-Power 41，最近: $($KernelPower41[0]))，少量出现多为停电或长按电源键强关。")
} else {
    $PowerStabilityNotes.Add("近 90 天内 0 次意外断电/黑屏强重启记录 (Kernel-Power 41 = 0)，整机电源供电与稳定性表现优秀。")
}
if (-not $isLaptop -and -not $IsVirtualMachine) {
    $PowerStabilityNotes.Add("台式机电源防坑提示：由于 ATX 电源不含通信芯片，纯软件无法读取电源品牌铭牌；若您购买的是电商整机且搭配中高端显卡（如 RTX 4070/4080/5070 及以上），请务必打开侧板肉眼核对电源是否为长城、振华、海韵、台达、航嘉、微星、华硕、酷冷等正规足瓦 80Plus 电源，严防杂牌虚标电源炸机损毁显卡硬盘！")
}

# ============================================================================
# 模块 10：设备管理器全局异常硬件雷达 (黄色感叹号 / 缺驱动 / Code 43) 与外设清点
# ============================================================================

Write-Host "[6/6] 正在执行设备管理器全局故障硬件排查并生成综合可视化体检报告..." -ForegroundColor Gray

$FaultyPnpDevices = @()
foreach ($dev in $allPnp) {
    $ec = if ($null -ne $dev.ConfigManagerErrorCode) { [int]$dev.ConfigManagerErrorCode } else { 0 }
    if ($ec -ne 0 -and $ec -ne 45) {
        $dName = if ($dev.Name) { ([string]$dev.Name).Trim() } elseif ($dev.Caption) { ([string]$dev.Caption).Trim() } else { "未知硬件设备" }
        $FaultyPnpDevices += [PSCustomObject]@{
            Name        = $dName
            Class       = if ($dev.PNPClass) { [string]$dev.PNPClass } else { "未分类/未知设备" }
            ErrorCode   = $ec
            Description = Get-PnpErrorDescription -Code $ec
            PnpId       = [string]$dev.PNPDeviceID
        }
    }
}

$keyboards = @($allPnp | Where-Object { $_.PNPClass -eq "Keyboard" })
$mice      = @($allPnp | Where-Object { $_.PNPClass -eq "Mouse" })
$gamepads  = @($allPnp | Where-Object { $_.Name -match "Xbox.*Controller|Gamepad|Wireless Controller|游戏控制器|DualSense|DualShock" })
$printers  = @($allPnp | Where-Object { $_.PNPClass -eq "Printer" -and $_.Name -notmatch "PDF|XPS|OneNote|Fax" })

$PeripheralSummary = "键盘接口 $($keyboards.Count) 个 | 鼠标/触控设备 $($mice.Count) 个 | 游戏手柄 $($gamepads.Count) 个 | 实体打印设备 $($printers.Count) 台"

# ============================================================================
# 全局综合评级汇总
# ============================================================================

$PnpFaultLevel = if (@($FaultyPnpDevices | Where-Object { $_.ErrorCode -notin @(22) }).Count -gt 0) {
    if (@($FaultyPnpDevices | Where-Object { $_.ErrorCode -eq 43 }).Count -gt 0) { "BAD" } else { "WARN" }
} else { "GOOD" }

$NetOverallLevel = Get-WorstLevel -Levels @($NetworkResults | ForEach-Object { $_.Level })
$BatOverallLevel = if ($BatteryResults.Count -gt 0) { Get-WorstLevel -Levels @($BatteryResults | ForEach-Object { $_.Level }) } else { "GOOD" }

$GlobalLevel = Get-WorstLevel -Levels @(
    $BoardLevel, $CpuLevel, $GpuOverallLevel, $RamOverallLevel,
    $DiskOverallLevel, $NetOverallLevel, $BatOverallLevel, $PowerStabilityLevel, $PnpFaultLevel
)

$PlatformSummary = [PSCustomObject]@{
    ComputerName   = $env:COMPUTERNAME
    InspectTime    = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    IsAdmin        = $IsAdmin
    Architecture   = $hostArch
    IsArm          = $IsArmPlatform
    IsVm           = $IsVirtualMachine
    DeviceForm     = $deviceFormText
    OS             = $osCaption
    SystemModel    = "$sysVendor $sysModel".Trim()
    Motherboard    = "$boardVendor $boardModel".Trim()
    BoardLevel     = $BoardLevel
    BoardVerdict   = $BoardVerdict
    BoardFindings  = $BoardFindings
    BIOS           = "$biosVer ($biosDate)".Trim()
    FirmwareMode   = $firmwareType
    SecureBoot     = $secureBootText
    TpmStatus      = $tpmText
    PciePowerState = $pciePowerSetting
}

# ============================================================================
# 未收录硬件反馈：生成脱敏反馈文本与预填 GitHub Issue 链接
# (仅包含型号/硬件 ID/固件等公开规格信息，不含序列号、主机名、用户名)
# ============================================================================

function ConvertTo-MdCell {
    param([AllowNull()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return "-" }
    return ($Text -replace "[\r\n]+", " " -replace "\|", "/").Trim()
}

function Build-FeedbackMarkdown {
    param([object[]]$Items, [int]$TotalCount, [string]$EnvLine)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("**运行环境**：$EnvLine")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("| # | 类别 | 设备名称 | 硬件标识 | 未命中原因 |")
    [void]$sb.AppendLine("|---|---|---|---|---|")
    $i = 0
    foreach ($it in $Items) {
        $i++
        [void]$sb.AppendLine("| $i | $(ConvertTo-MdCell $it.Category) | $(ConvertTo-MdCell $it.Name) | ``$(ConvertTo-MdCell $it.Identifiers)`` | $(ConvertTo-MdCell $it.Missing) |")
    }
    if ($Items.Count -lt $TotalCount) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("> 链接长度有限，仅预填前 $($Items.Count) / $TotalCount 项；完整清单请粘贴本地生成的「未收录硬件反馈_*.md」文件内容。")
    }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("> 由 $ToolName v$ToolVersion 自动生成，已脱敏：不含任何序列号、主机名或用户信息。")
    return $sb.ToString()
}

$FeedbackEnvLine  = "工具版本 v$ToolVersion | $osCaption | 架构 $hostArch | $deviceFormText"
$FeedbackText     = ""
$FeedbackIssueUrl = ""
if ($UnrecognizedItems.Count -gt 0) {
    $unrecArray = $UnrecognizedItems.ToArray()
    $FeedbackText = Build-FeedbackMarkdown -Items $unrecArray -TotalCount $unrecArray.Length -EnvLine $FeedbackEnvLine

    $firstItem = $unrecArray[0]
    $issueTitle = "[硬件库] $($firstItem.Category)：$($firstItem.Name)"
    if ($unrecArray.Length -gt 1) { $issueTitle += " 等 $($unrecArray.Length) 项" }
    if ($issueTitle.Length -gt 90) { $issueTitle = $issueTitle.Substring(0, 90) + "…" }

    # GitHub 对 URL 长度有限制 (约 8KB)，逐步减少预填条目直至长度合规
    $takeCount = $unrecArray.Length
    while ($takeCount -ge 1) {
        $bodyMd = Build-FeedbackMarkdown -Items @($unrecArray | Select-Object -First $takeCount) -TotalCount $unrecArray.Length -EnvLine $FeedbackEnvLine
        $candidate = "$RepoUrl/issues/new?template=hardware-unrecognized.yml" +
                     "&title=" + [Uri]::EscapeDataString($issueTitle) +
                     "&environment=" + [Uri]::EscapeDataString($FeedbackEnvLine) +
                     "&hardware=" + [Uri]::EscapeDataString($bodyMd)
        if ($candidate.Length -le 7000 -or $takeCount -eq 1) {
            $FeedbackIssueUrl = $candidate
            break
        }
        $takeCount--
    }
    if ($FeedbackIssueUrl.Length -gt 7000) {
        $FeedbackIssueUrl = "$RepoUrl/issues/new?template=hardware-unrecognized.yml&title=" + [Uri]::EscapeDataString($issueTitle)
    }
}

# ============================================================================
# 生成一键复制用的全机纯文本报告摘要
# ============================================================================

$sbText = New-Object System.Text.StringBuilder
[void]$sbText.AppendLine("【$ToolName v$ToolVersion —— Windows 全硬件真伪与靠谱度深度体检摘要】")
[void]$sbText.AppendLine("检测时间: $($PlatformSummary.InspectTime) | 主机: $($PlatformSummary.ComputerName) | 形态: $($PlatformSummary.DeviceForm)")
[void]$sbText.AppendLine("操作系统: $($PlatformSummary.OS) | 启动/安全: $($PlatformSummary.FirmwareMode) / 安全启动 $($PlatformSummary.SecureBoot) / $($PlatformSummary.TpmStatus)")
[void]$sbText.AppendLine("------------------------------------------------------------")
[void]$sbText.AppendLine("▶ 1. 主板与平台: $($PlatformSummary.Motherboard) | BIOS: $($PlatformSummary.BIOS) => $($PlatformSummary.BoardVerdict)")
[void]$sbText.AppendLine("▶ 2. 处理器/NPU: $($CpuSummaryObj.Name) ($($CpuSummaryObj.Cores)核$($CpuSummaryObj.Threads)线程 | 微码 $($CpuSummaryObj.Microcode)) => $($CpuSummaryObj.Verdict)")
[void]$sbText.AppendLine("     AI NPU算力: $($CpuSummaryObj.Npu)")
[void]$sbText.AppendLine("▶ 3. 显卡 (GPU): $GpuOverallTitle")
foreach ($g in $GpuResults) {
    [void]$sbText.AppendLine("     - $($g.Name) | 显存: $($g.VramText) | 板卡品牌: $($g.BoardPartner) | 输出: $($g.OutputMode) => $($g.Verdict)")
}
if ($MonitorResults.Count -gt 0) {
    [void]$sbText.AppendLine("▶ 4. 显示器/屏幕面板:")
    foreach ($m in $MonitorResults) {
        [void]$sbText.AppendLine("     - $($m.Name) | 面板/厂商: $($m.Vendor) | 面板代码: $($m.PanelCode) | $($m.SizeText) | 出厂: $($m.MfgDate)")
    }
}
[void]$sbText.AppendLine("▶ 5. 内存条总评: $RamOverallTitle")
foreach ($r in $RamResults) {
    [void]$sbText.AppendLine("     - [$($r.Slot)] $($r.CapacityText) $($r.MemoryType)-$($r.CurrentSpeed) | 品牌: $($r.BrandDisplay) | 原始厂商: $($r.ManufacturerRaw) | 料号: $($r.PartNumberRaw) | S/N: $($r.SerialNumberRaw) => $($r.StickVerdict)")
}
[void]$sbText.AppendLine("▶ 6. 固态与存储总评: $DiskOverallTitle")
foreach ($d in $DiskResults) {
    [void]$sbText.AppendLine("     - [磁盘 #$($d.Index)] $($d.Model) ($($d.CapacityText)) | 主控: $($d.Controller) | 固件: $($d.Firmware)")
    [void]$sbText.AppendLine("       SMART: 温度 $($d.TempC) | 寿命 $($d.HealthPct) | 03备用块 $($d.SparePct) | 0E媒体错误 $($d.MediaErrors0E) | 通电 $($d.PowerOnHours) | 写入 $($d.HostWrites) | 90天重置 $($d.ResetCount90d) 次 => $($d.Verdict)")
}
[void]$sbText.AppendLine("▶ 7. 网络/声卡/外设:")
foreach ($n in $NetworkResults) { [void]$sbText.AppendLine("     - [$($n.Type)] $($n.Name) ($($n.Status))") }
foreach ($a in $AudioResults)   { [void]$sbText.AppendLine("     - [声卡] $($a.Name) ($($a.Detail))") }
if ($BatteryResults.Count -gt 0) {
    foreach ($b in $BatteryResults) { [void]$sbText.AppendLine("▶ 8. 电池健康度: $($b.Name) | 设计 $($b.DesignCap) / 满充 $($b.FullChargeCap) | $($b.HealthText) | 循环 $($b.Cycles)") }
}
[void]$sbText.AppendLine("▶ 9. 供电稳定性与设备管理器异常: 近90天意外断电(ID 41) $($KernelPower41.Count) 次 | 蓝屏 $BsodCount90d 次 | 设备管理器异常硬件 $($FaultyPnpDevices.Count) 个")
[void]$sbText.AppendLine("▶ 10. 未收录硬件: $($UnrecognizedItems.Count) 项$(if ($UnrecognizedItems.Count -gt 0) { ' (已生成脱敏反馈清单，欢迎提交至 ' + $RepoUrl + '/issues)' } else { ' (全部硬件均已被信息库识别)' })")
$PlainSummaryText = $sbText.ToString()

# ============================================================================
# 控制台精炼全模块彩色输出
# ============================================================================

function Get-ConsoleColor([string]$Lvl) {
    switch ($Lvl) { "BAD" { return "Red" } "WARN" { return "Yellow" } default { return "Green" } }
}

Write-Host ""
Write-Host "────────────────── 【1. 整机平台、主板与安全固件】 ──────────────────" -ForegroundColor Cyan
Write-Host "  系统/形态 : $($PlatformSummary.OS) | $($PlatformSummary.DeviceForm)"
Write-Host "  主板型号  : $($PlatformSummary.Motherboard)  -->  $($PlatformSummary.BoardVerdict)" -ForegroundColor (Get-ConsoleColor $PlatformSummary.BoardLevel)
Write-Host "  BIOS/安全 : $($PlatformSummary.BIOS) | $($PlatformSummary.FirmwareMode) | 安全启动: $($PlatformSummary.SecureBoot)"
Write-Host "  TPM 芯片  : $($PlatformSummary.TpmStatus)"
foreach ($bf in $PlatformSummary.BoardFindings) { Write-Host "    - $bf" -ForegroundColor Gray }

Write-Host ""
Write-Host "────────────────── 【2. 处理器 (CPU) 与 AI NPU】 ────────────────────" -ForegroundColor Cyan
Write-Host "  处理器    : $($CpuSummaryObj.Name)  -->  $($CpuSummaryObj.Verdict)" -ForegroundColor (Get-ConsoleColor $CpuSummaryObj.Level)
Write-Host "  核心/微码 : $($CpuSummaryObj.Cores) 核 $($CpuSummaryObj.Threads) 线程 (主频上限 $($CpuSummaryObj.MaxClock)) | $($CpuSummaryObj.Cache) | 微码: $($CpuSummaryObj.Microcode)"
Write-Host "  AI NPU    : $($CpuSummaryObj.Npu)"
foreach ($cf in $CpuSummaryObj.Findings) { Write-Host "    - $cf" -ForegroundColor Gray }

Write-Host ""
Write-Host "────────────────── 【3. 显卡 (GPU) 与屏幕面板】 ─────────────────────" -ForegroundColor Cyan
Write-Host "  显卡总评  : $GpuOverallTitle" -ForegroundColor (Get-ConsoleColor $GpuOverallLevel)
foreach ($g in $GpuResults) {
    Write-Host "  [GPU #$($g.Index)] $($g.Name) (真实显存: $($g.VramText))  -->  $($g.Verdict)" -ForegroundColor (Get-ConsoleColor $g.Level)
    Write-Host "    板卡溯源: $($g.BoardPartner)"
    Write-Host "    驱动输出: $($g.DriverVer) | $($g.OutputMode)"
    foreach ($gf in $g.Flags) { Write-Host "    - $gf" -ForegroundColor Gray }
}
if ($MonitorResults.Count -gt 0) {
    Write-Host ""
    foreach ($m in $MonitorResults) {
        Write-Host "  [屏幕 #$($m.Index)] $($m.Name) | 面板/品牌: $($m.Vendor) | 工程代码: $($m.PanelCode) | $($m.SizeText) (出厂: $($m.MfgDate))" -ForegroundColor White
    }
}

Write-Host ""
Write-Host "────────────────── 【4. 内存条 (RAM) 深度体检】 ─────────────────────" -ForegroundColor Cyan
Write-Host "  内存总评  : $RamOverallTitle" -ForegroundColor (Get-ConsoleColor $RamOverallLevel)
foreach ($r in $RamResults) {
    Write-Host "  [$($r.Slot)] $($r.CapacityText) $($r.MemoryType)-$($r.CurrentSpeed) ($($r.Ranks), $($r.Voltage))  -->  $($r.StickVerdict)" -ForegroundColor (Get-ConsoleColor $r.StickLevel)
    Write-Host "    品牌: $($r.BrandDisplay) | SPD厂商: $($r.ManufacturerRaw) | 料号: $($r.PartNumberRaw) | 序列号: $($r.SerialNumberRaw)"
    foreach ($flg in $r.Flags) { Write-Host "    - $flg" -ForegroundColor Gray }
}
foreach ($rf in $RamFindings) { Write-Host "    * $rf" -ForegroundColor (Get-ConsoleColor $RamOverallLevel) }

Write-Host ""
Write-Host "────────────────── 【5. 固态与硬盘存储深度体检】 ────────────────────" -ForegroundColor Cyan
Write-Host "  存储总评  : $DiskOverallTitle" -ForegroundColor (Get-ConsoleColor $DiskOverallLevel)
foreach ($d in $DiskResults) {
    $dc = if ($d.IsUsb -and -not $IncludeUsb) { "DarkGray" } else { Get-ConsoleColor $d.Level }
    Write-Host "  [磁盘 #$($d.Index)] $($d.Model) ($($d.CapacityText))  -->  $($d.Verdict)" -ForegroundColor $dc
    Write-Host "    品牌/固件: $($d.BrandName) | 接口: $($d.BusType) | 固件: $($d.Firmware) | S/N: $($d.SerialNumber)"
    Write-Host "    主控方案 : $($d.Controller)"
    if ($d.PcieLink -ne "-") { Write-Host "    通道/缓存: $($d.PcieLink) | $($d.HmbArchitecture)" }
    if ($d.SmartSource -ne "无") {
        $ec = if ($d.MediaErrorsRaw -gt 0 -or ($d.SpareRaw -ge 0 -and $d.SpareRaw -lt 100)) { "Red" } else { "Gray" }
        Write-Host "    SMART状态: 温度 $($d.TempC) | 寿命 $($d.HealthPct) | 03备用块 $($d.SparePct) | 0E媒体错误 $($d.MediaErrors0E) | 通电 $($d.PowerOnHours) | 写入 $($d.HostWrites)" -ForegroundColor $ec
    }
    if (-not $d.IsUsb) {
        $evc = if ($d.ResetCount90d -gt 0 -or $d.IoErrCount90d -gt 0) { "Red" } else { "Gray" }
        Write-Host "    系统日志 : 近90天控制器超时重置 $($d.ResetCount90d) 次 (最近: $($d.LatestReset)) | 磁盘I/O报错 $($d.IoErrCount90d) 次" -ForegroundColor $evc
    }
    foreach ($df in $d.Flags) {
        $fc = if ($df -match "报警|严重|高风险|实锤|异常|三线") { "Yellow" } else { "Gray" }
        Write-Host "    - $df" -ForegroundColor $fc
    }
}

Write-Host ""
Write-Host "────────────────── 【6. 网络、声卡、外设、电池与供电】 ──────────────" -ForegroundColor Cyan
foreach ($n in $NetworkResults) {
    Write-Host "  [$($n.Type)] $($n.Name) ($($n.Status))" -ForegroundColor (Get-ConsoleColor $n.Level)
    Write-Host "    - $($n.Note)" -ForegroundColor Gray
}
foreach ($a in $AudioResults) {
    Write-Host "  [声卡设备] $($a.Name) [$($a.Status)] -> $($a.Detail)" -ForegroundColor White
}
Write-Host "  [高速总线] $($FeatureDevices.Usb4Thunderbolt)" -ForegroundColor Gray
if ($isLaptop -or $cameras.Count -gt 0 -or $biometrics.Count -gt 0) {
    Write-Host "  [摄像/生物] 摄像头: $($FeatureDevices.Cameras) | 生物识别: $($FeatureDevices.Biometrics)" -ForegroundColor Gray
}
foreach ($b in $BatteryResults) {
    Write-Host "  [电池健康] $($b.Name): 设计 $($b.DesignCap) -> 当前满充 $($b.FullChargeCap) | $($b.HealthText) | 循环 $($b.Cycles)" -ForegroundColor (Get-ConsoleColor $b.Level)
    Write-Host "    - $($b.Note)" -ForegroundColor Gray
}
foreach ($pn in $PowerStabilityNotes) {
    Write-Host "  [电源/稳定] $pn" -ForegroundColor (Get-ConsoleColor $PowerStabilityLevel)
}
Write-Host "  [外设清点] $PeripheralSummary" -ForegroundColor Gray

if ($FaultyPnpDevices.Count -gt 0) {
    Write-Host ""
    Write-Host "  [⚠️ 设备管理器异常硬件报警 (共 $($FaultyPnpDevices.Count) 项)]:" -ForegroundColor Yellow
    foreach ($fp in $FaultyPnpDevices) {
        $fpc = if ($fp.ErrorCode -eq 43) { "Red" } elseif ($fp.ErrorCode -eq 22) { "DarkGray" } else { "Yellow" }
        Write-Host "    ! [$($fp.Class)] $($fp.Name) -> $($fp.Description)" -ForegroundColor $fpc
    }
} else {
    Write-Host "  [设备管理器] 全机所有 PnP 硬件驱动状态均正常 (0 个感叹号 / 0 个未知设备)" -ForegroundColor Green
}

if (-not $NoFeedback) {
    Write-Host ""
    Write-Host "────────────────── 【7. 未收录硬件反馈 (帮助更新信息库)】 ──────────────" -ForegroundColor Cyan
    if ($UnrecognizedItems.Count -gt 0) {
        Write-Host "  检出 $($UnrecognizedItems.Count) 项新型或暂未收录的硬件标识（「未收录」≠「不靠谱」，多为新上市型号或冷门 OEM 料号）：" -ForegroundColor Yellow
        $ui = 0
        foreach ($u in $UnrecognizedItems) {
            $ui++
            Write-Host "    $ui. [$($u.Category)] $($u.Name)" -ForegroundColor White
            Write-Host "       标识: $($u.Identifiers)" -ForegroundColor Gray
            Write-Host "       原因: $($u.Missing)" -ForegroundColor Gray
        }
        Write-Host "  反馈方式: 在即将打开的 HTML 报告第 8 节点击「一键提交到 GitHub Issue (自动预填脱敏信息)」或复制反馈文本提交至 $RepoUrl/issues" -ForegroundColor Cyan
    } else {
        Write-Host "  全部核心硬件均已命中内置特征库 (v$ToolVersion / KB $KbDate)，无需额外反馈。" -ForegroundColor Green
    }
}

# ============================================================================
# 导出 JSON 与全硬件交互式离线 HTML 仪表盘报告
# ============================================================================

$timestampTag = (Get-Date).ToString("yyyyMMdd_HHmmss")
$safeHost = ($env:COMPUTERNAME -replace '[^\w\-]', '_')

if ($ExportJson) {
    $jsonFile = Join-Path $OutputDir "HardwareReport_${safeHost}_${timestampTag}.json"
    $exportObj = [PSCustomObject]@{
        Version          = $ToolVersion
        Tool             = $ToolName
        Repository       = $RepoUrl
        GlobalLevel      = $GlobalLevel
        Platform         = $PlatformSummary
        Processor        = $CpuSummaryObj
        Graphics         = $GpuResults
        Monitors         = $MonitorResults
        MemoryVerdict    = $RamOverallTitle
        MemoryModules    = $RamResults
        StorageVerdict   = $DiskOverallTitle
        StorageDrives    = $DiskResults
        Network          = $NetworkResults
        Audio            = $AudioResults
        Features         = $FeatureDevices
        Batteries        = $BatteryResults
        FaultyPnpDevices = $FaultyPnpDevices
        Unrecognized     = $UnrecognizedItems.ToArray()
        PowerAndEvents   = [PSCustomObject]@{
            EventLogReadable = $EventReadOk
            KernelPower41_90d= $KernelPower41.Count
            GpuTdr4101_90d   = $GpuTdrEvents.Count
            WheaErrors_90d   = $WheaEvents.Count
            BsodCount_90d    = $BsodCount90d
            Notes            = $PowerStabilityNotes
        }
    }
    try {
        [System.IO.File]::WriteAllText($jsonFile, ($exportObj | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($true)))
        Write-Host ""
        Write-Host "[JSON 导出] 已保存全硬件结构化数据: $jsonFile" -ForegroundColor Green
    } catch {
        Write-Host "[JSON 导出失败] $($_.Exception.Message)" -ForegroundColor Red
    }
}

if (-not $NoHtml) {
    $htmlFile = Join-Path $OutputDir "HardwareReport_${safeHost}_${timestampTag}.html"

    function Get-BadgeClass([string]$lvl) {
        switch ($lvl) { "BAD" { return "badge-bad" } "WARN" { return "badge-warn" } default { return "badge-good" } }
    }

    $globalBannerText = switch ($GlobalLevel) {
        "BAD"  { "检出高风险/不靠谱配件或实质性硬件故障预警！请重点核查下方标红模块并立即备份重要数据" }
        "WARN" { "整机主体可用，但部分硬件存在需留意项（如缺驱动、网线降速、矿卡高发型号或轻微日志警告）" }
        default { "全机深度体检通过！各大核心配件品牌正宗、驱动齐全、底层 SMART 与系统稳定性日志均表现优秀" }
    }
    $globalCls = Get-BadgeClass $GlobalLevel

    # 构建 GPU HTML
    $gpuHtml = New-Object System.Text.StringBuilder
    foreach ($g in $GpuResults) {
        $gc = Get-BadgeClass $g.Level
        $gLis = ($g.Flags | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""
        [void]$gpuHtml.AppendLine(@"
        <div class="sub-card">
            <div class="disk-header">
                <div><span class="disk-idx">GPU #$($g.Index)</span><span class="disk-title">$(ConvertTo-HtmlSafe $g.Name)</span><span class="disk-cap">显存：$(ConvertTo-HtmlSafe $g.VramText)</span></div>
                <span class="badge $gc">$(ConvertTo-HtmlSafe $g.Verdict)</span>
            </div>
            <div class="grid-2">
                <div class="kv"><span class="k">图形芯片厂商</span><span class="v">$(ConvertTo-HtmlSafe $g.ChipVendor)</span></div>
                <div class="kv"><span class="k">板卡品牌溯源 (SUBSYS)</span><span class="v"><strong>$(ConvertTo-HtmlSafe $g.BoardPartner)</strong></span></div>
                <div class="kv"><span class="k">驱动程序版本</span><span class="v"><code>$(ConvertTo-HtmlSafe $g.DriverVer)</code> ($(ConvertTo-HtmlSafe $g.DriverDate))</span></div>
                <div class="kv"><span class="k">当前活动输出</span><span class="v">$(ConvertTo-HtmlSafe $g.OutputMode)</span></div>
            </div>
            <div class="notes-box"><ul>$gLis</ul></div>
        </div>
"@)
    }

    # 构建显示器 HTML
    $monHtml = ""
    if ($MonitorResults.Count -gt 0) {
        $mRows = ($MonitorResults | ForEach-Object {
            "<tr><td><strong>屏幕 #$($_.Index)：$(ConvertTo-HtmlSafe $_.Name)</strong></td><td>$(ConvertTo-HtmlSafe $_.Vendor)</td><td><code>$(ConvertTo-HtmlSafe $_.PanelCode)</code></td><td>$(ConvertTo-HtmlSafe $_.SizeText)</td><td>$(ConvertTo-HtmlSafe $_.MfgDate)</td><td><code>$(ConvertTo-HtmlSafe $_.Serial)</code></td></tr>"
        }) -join ""
        $monHtml = @"
        <div class="card" style="margin-top:12px; padding:0; overflow-x:auto;">
            <table>
                <thead><tr><th>当前活动显示器 / 内屏名称</th><th>面板/显示器制造商 (EDID)</th><th>底层面板工程代号</th><th>估算物理尺寸</th><th>出厂周/年</th><th>EDID 序列号</th></tr></thead>
                <tbody>$mRows</tbody>
            </table>
        </div>
"@
    }

    # 构建内存 HTML
    $ramRowsHtml = ($RamResults | ForEach-Object {
        $rc = Get-BadgeClass $_.StickLevel
        $rLis = ($_.Flags | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""
        @"
        <tr>
            <td><strong>$(ConvertTo-HtmlSafe $_.Slot)</strong><div class="sub">$(ConvertTo-HtmlSafe $_.FormFactor)</div></td>
            <td><strong>$(ConvertTo-HtmlSafe $_.CapacityText)</strong><div class="sub">$(ConvertTo-HtmlSafe $_.MemoryType) ($($_.Ranks))</div></td>
            <td><strong>$($_.CurrentSpeed) MT/s</strong><div class="sub">标称 $($_.RatedSpeed) | $($_.Voltage)</div></td>
            <td><strong>$(ConvertTo-HtmlSafe $_.BrandDisplay)</strong><div class="sub">SPD: <code>$(ConvertTo-HtmlSafe $_.ManufacturerRaw)</code></div></td>
            <td><code>$(ConvertTo-HtmlSafe $_.PartNumberRaw)</code></td>
            <td><code>$(ConvertTo-HtmlSafe $_.SerialNumberRaw)</code></td>
            <td><span class="badge $rc">$(ConvertTo-HtmlSafe $_.StickVerdict)</span><ul class="flag-list">$rLis</ul></td>
        </tr>
"@
    }) -join ""
    $ramNotesHtml = if ($RamFindings.Count -gt 0 -or $RamAdvices.Count -gt 0) {
        $fItems = ($RamFindings | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""
        $aItems = ($RamAdvices  | ForEach-Object { "<li class='advice-li'><strong>建议：</strong>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""
        "<div class='notes-box'><ul>${fItems}${aItems}</ul></div>"
    } else { "" }

    # 构建磁盘 HTML
    $diskCardsHtml = New-Object System.Text.StringBuilder
    foreach ($d in $DiskResults) {
        $dCls = if ($d.IsUsb -and -not $IncludeUsb) { "badge-neutral" } else { Get-BadgeClass $d.Level }
        $err0EStyle = if ($d.MediaErrorsRaw -gt 0) { " class='val-danger'" } else { "" }
        $spareStyle = if ($d.SpareRaw -ge 0 -and $d.SpareRaw -lt 100) { " class='val-warn'" } else { "" }
        $rstStyle   = if ($d.ResetCount90d -gt 0 -or $d.IoErrCount90d -gt 0) { " class='val-danger'" } else { "" }
        $dFlagsHtml = ($d.Flags | ForEach-Object {
            $cls = if ($_ -match "报警|严重|高风险|实锤|异常|三线") { " class='li-warn'" } else { "" }
            "<li$cls>$(ConvertTo-HtmlSafe $_)</li>"
        }) -join ""
        $dAdvHtml = ($d.Advices | ForEach-Object { "<li class='advice-li'><strong>处置建议：</strong>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""
        $evTableHtml = ""
        if ($d.RecentEvents.Count -gt 0) {
            $evRows = ($d.RecentEvents | ForEach-Object {
                "<tr><td>$(ConvertTo-HtmlSafe $_.Time)</td><td><code>$(ConvertTo-HtmlSafe $_.Provider) (ID $($_.Id))</code></td><td>$(ConvertTo-HtmlSafe $_.Message)</td></tr>"
            }) -join ""
            $evTableHtml = "<div class='ev-section'><div class='ev-title'>近期关联的底层硬件警告日志：</div><table class='mini-table'><thead><tr><th style='width:165px'>时间</th><th style='width:155px'>来源</th><th>详情</th></tr></thead><tbody>$evRows</tbody></table></div>"
        }
        [void]$diskCardsHtml.AppendLine(@"
        <div class="sub-card">
            <div class="disk-header">
                <div><span class="disk-idx">磁盘 #$($d.Index)</span><span class="disk-title">$(ConvertTo-HtmlSafe $d.Model)</span><span class="disk-cap">$(ConvertTo-HtmlSafe $d.CapacityText)</span></div>
                <span class="badge $dCls">$(ConvertTo-HtmlSafe $d.Verdict)</span>
            </div>
            <div class="grid-2">
                <div class="kv-box">
                    <div class="box-subtitle">硬件身份与主控溯源</div>
                    <div class="kv"><span class="k">品牌归属</span><span class="v"><strong>$(ConvertTo-HtmlSafe $d.BrandName)</strong></span></div>
                    <div class="kv"><span class="k">接口与协议</span><span class="v">$(ConvertTo-HtmlSafe $d.BusType) [$(ConvertTo-HtmlSafe $d.MediaType)]</span></div>
                    <div class="kv"><span class="k">主控方案</span><span class="v">$(ConvertTo-HtmlSafe $d.Controller)</span></div>
                    <div class="kv"><span class="k">固件与子系统</span><span class="v"><code>$(ConvertTo-HtmlSafe $d.Firmware)</code> (<code>$(ConvertTo-HtmlSafe $d.SubsysHex)</code>)</span></div>
                    <div class="kv"><span class="k">序列号</span><span class="v"><code>$(ConvertTo-HtmlSafe $d.SerialNumber)</code></span></div>
                    <div class="kv"><span class="k">PCIe 链路速率</span><span class="v">$(ConvertTo-HtmlSafe $d.PcieLink)</span></div>
                    <div class="kv"><span class="k">缓存架构</span><span class="v">$(ConvertTo-HtmlSafe $d.HmbArchitecture)</span></div>
                </div>
                <div class="kv-box">
                    <div class="box-subtitle">SMART 健康度与系统日志 ($(ConvertTo-HtmlSafe $d.SmartSource))</div>
                    <div class="kv"><span class="k">当前温度</span><span class="v">$(ConvertTo-HtmlSafe $d.TempC)</span></div>
                    <div class="kv"><span class="k">剩余健康度 (05)</span><span class="v">$(ConvertTo-HtmlSafe $d.HealthPct)</span></div>
                    <div class="kv"><span class="k">03 可用备用空间</span><span class="v"$spareStyle>$(ConvertTo-HtmlSafe $d.SparePct)</span></div>
                    <div class="kv"><span class="k">0E 媒体完整性错误</span><span class="v"$err0EStyle>$(ConvertTo-HtmlSafe $d.MediaErrors0E)</span></div>
                    <div class="kv"><span class="k">通电时间 / 次数</span><span class="v">$(ConvertTo-HtmlSafe $d.PowerOnHours) | $(ConvertTo-HtmlSafe $d.PowerCycles)</span></div>
                    <div class="kv"><span class="k">累计读取 / 写入</span><span class="v">读 $(ConvertTo-HtmlSafe $d.HostReads) / 写 $(ConvertTo-HtmlSafe $d.HostWrites)</span></div>
                    <div class="kv"><span class="k">不安全关机 (0D)</span><span class="v">$(ConvertTo-HtmlSafe $d.UnsafeShutdowns)</span></div>
                    <div class="kv"><span class="k">近90天重置/I/O错误</span><span class="v"$rstStyle>重置 $($d.ResetCount90d) 次 (最近: $(ConvertTo-HtmlSafe $d.LatestReset)) | I/O错误 $($d.IoErrCount90d) 次</span></div>
                </div>
            </div>
            <div class="notes-box"><ul>${dFlagsHtml}${dAdvHtml}</ul></div>
            $evTableHtml
        </div>
"@)
    }

    # 构建网络、声卡、外设、电池与故障设备 HTML
    $netRows = ($NetworkResults | ForEach-Object {
        $nc = Get-BadgeClass $_.Level
        "<tr><td><strong>$(ConvertTo-HtmlSafe $_.Type)</strong></td><td>$(ConvertTo-HtmlSafe $_.Name)</td><td><span class='badge $nc'>$(ConvertTo-HtmlSafe $_.Status)</span></td><td>$(ConvertTo-HtmlSafe $_.Note)</td></tr>"
    }) -join ""

    $audRows = ($AudioResults | ForEach-Object {
        "<tr><td><strong>$(ConvertTo-HtmlSafe $_.Name)</strong></td><td>$(ConvertTo-HtmlSafe $_.Detail)</td><td>$(ConvertTo-HtmlSafe $_.Status)</td></tr>"
    }) -join ""

    $batSectionHtml = ""
    if ($BatteryResults.Count -gt 0) {
        $bRows = ($BatteryResults | ForEach-Object {
            $bc = Get-BadgeClass $_.Level
            "<tr><td><strong>$(ConvertTo-HtmlSafe $_.Name)</strong></td><td>$(ConvertTo-HtmlSafe $_.DesignCap)</td><td>$(ConvertTo-HtmlSafe $_.FullChargeCap)</td><td><span class='badge $bc'>$(ConvertTo-HtmlSafe $_.HealthText)</span></td><td>$(ConvertTo-HtmlSafe $_.Cycles)</td><td>$(ConvertTo-HtmlSafe $_.Note)</td></tr>"
        }) -join ""
        $batSectionHtml = @"
        <div class="card" style="margin-bottom:14px; padding:0; overflow-x:auto;">
            <table>
                <thead><tr><th>电池名称 / 电芯厂</th><th>出厂设计容量</th><th>当前满充容量</th><th>实测健康度与损耗</th><th>循环次数</th><th>诊断评估</th></tr></thead>
                <tbody>$bRows</tbody>
            </table>
        </div>
"@
    }

    $pnpSectionHtml = if ($FaultyPnpDevices.Count -gt 0) {
        $pRows = ($FaultyPnpDevices | ForEach-Object {
            $pc = if ($_.ErrorCode -eq 43) { "badge-bad" } elseif ($_.ErrorCode -eq 22) { "badge-neutral" } else { "badge-warn" }
            "<tr><td>$(ConvertTo-HtmlSafe $_.Class)</td><td><strong>$(ConvertTo-HtmlSafe $_.Name)</strong><div class='sub'><code>$(ConvertTo-HtmlSafe $_.PnpId)</code></div></td><td><span class='badge $pc'>Code $($_.ErrorCode)</span></td><td>$(ConvertTo-HtmlSafe $_.Description)</td></tr>"
        }) -join ""
        "<div class='card' style='padding:0; overflow-x:auto;'><table><thead><tr><th>设备类别</th><th>异常硬件名称与 ID</th><th>错误码</th><th>故障原因诊断</th></tr></thead><tbody>$pRows</tbody></table></div>"
    } else {
        "<div class='card'><span class='badge badge-good'>全机零异常</span> &nbsp;设备管理器中所有硬件驱动均工作正常（0 个感叹号、0 个未知设备、0 个 Code 43 硬件报错）。</div>"
    }

    $boardLis = ($PlatformSummary.BoardFindings | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""
    $cpuLis   = ($CpuSummaryObj.Findings | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""
    $pwrLis   = ($PowerStabilityNotes | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join ""

    # 构建全机脱敏硬件特征快照 (不含任何序列号、主机名与用户名，供提交新型号或修正误判)
    $fpSb = New-Object System.Text.StringBuilder
    [void]$fpSb.AppendLine("### 脱敏硬件特征码快照 ($ToolName v$ToolVersion / KB $KbDate)")
    [void]$fpSb.AppendLine("- **系统与架构**: $($PlatformSummary.OS) | $($PlatformSummary.DeviceForm)")
    [void]$fpSb.AppendLine("- **主板与整机**: Board=$($PlatformSummary.Motherboard) | System=$($PlatformSummary.SystemModel) | BIOS=$($PlatformSummary.BIOS)")
    [void]$fpSb.AppendLine("- **处理器/NPU**: CPU=$($CpuSummaryObj.Name) (Microcode=$($CpuSummaryObj.Microcode)) | NPU=$($CpuSummaryObj.Npu)")
    foreach ($g in $GpuResults) {
        $gHwShort = if ($g.PnpId -match "(VEN_[0-9A-F]{4}&DEV_[0-9A-F]{4}(?:&SUBSYS_[0-9A-F]{8})?)") { $Matches[1] } else { $g.PnpId }
        [void]$fpSb.AppendLine("- **显卡 #$($g.Index)**: $($g.Name) | VRAM=$($g.VramText) | PCI=$gHwShort")
    }
    foreach ($m in $MonitorResults) {
        [void]$fpSb.AppendLine("- **显示器 #$($m.Index)**: $($m.Name) | PanelCode=$($m.PanelCode) | Vendor=$($m.Vendor)")
    }
    foreach ($r in $RamResults) {
        [void]$fpSb.AppendLine("- **内存 [$($r.Slot)]**: $($r.CapacityText) $($r.MemoryType)-$($r.CurrentSpeed) | Mfg=$($r.ManufacturerRaw) | PN=$($r.PartNumberRaw)")
    }
    foreach ($d in $DiskResults) {
        [void]$fpSb.AppendLine("- **存储 #$($d.Index)**: Model=$($d.Model) | Bus=$($d.BusType) | FW=$($d.Firmware) | Subsys=$($d.SubsysHex) | Ctrl=$($d.Controller)")
    }
    foreach ($n in $NetworkResults) {
        [void]$fpSb.AppendLine("- **网络 [$($n.Type)]**: $($n.Name)")
    }
    foreach ($a in $AudioResults) {
        [void]$fpSb.AppendLine("- **音频**: $($a.Name) | $($a.Detail)")
    }
    $FullFingerprintText = $fpSb.ToString()

    $feedbackNavHtml = ""
    $feedbackSectionHtml = ""
    if (-not $NoFeedback) {
        $feedbackNavHtml = "<a class='nav-pill' href='#sec-feedback'>8. 新硬件反馈 ($($UnrecognizedItems.Count))</a>"
        $manualIssueUrl = "$RepoUrl/issues/new?template=hardware-unrecognized.yml&environment=" + [Uri]::EscapeDataString($FeedbackEnvLine)
        if ($UnrecognizedItems.Count -gt 0) {
            $uRows = ""
            $uIdx = 0
            foreach ($u in $UnrecognizedItems) {
                $uIdx++
                $uRows += "<tr><td>$uIdx</td><td><strong>$(ConvertTo-HtmlSafe $u.Category)</strong></td><td>$(ConvertTo-HtmlSafe $u.Name)</td><td><code>$(ConvertTo-HtmlSafe $u.Identifiers)</code></td><td>$(ConvertTo-HtmlSafe $u.Missing)</td></tr>"
            }
            $feedbackSectionHtml = @"
    <div id="sec-feedback" class="section-title"><span>八、未收录/新型硬件识别与信息库更新反馈</span><span class="badge badge-info">待收录 $($UnrecognizedItems.Count) 项</span></div>
    <div class="card">
        <div class="info-box">
            <strong>重要说明：「未收录」不代表「山寨或不靠谱」！</strong><br>
            硬件市场持续迭代，新近发布的处理器/显卡/主控芯片、企业级部件或品牌机专属 OEM 料号可能尚未录入当前本地特征库（v$(ConvertTo-HtmlSafe $ToolVersion) / KB $(ConvertTo-HtmlSafe $KbDate)）。请结合各模块的底层健康指标（如 SMART <code>0E=0</code>、唯一序列号、零报错日志）判断实际品质，并欢迎一键提交脱敏特征码帮助我们更新题库！
        </div>
        <div style="overflow-x:auto; margin-top:12px;">
            <table>
                <thead><tr><th style="width:45px">#</th><th style="width:140px">硬件类别</th><th>检测到的设备名称</th><th>底层硬件标识 (已脱敏)</th><th>未命中原因</th></tr></thead>
                <tbody>$uRows</tbody>
            </table>
        </div>
        <div class="action-row">
            <a class="action-btn primary" href="$(ConvertTo-HtmlSafe $FeedbackIssueUrl)" target="_blank" rel="noopener">一键提交到 GitHub Issue（自动预填脱敏信息）</a>
            <button class="action-btn" onclick="copyById('unrecFeedbackMd', this, '已复制脱敏反馈 Markdown！')">复制未收录硬件反馈 Markdown</button>
            <button class="action-btn" onclick="copyById('fullFingerprintMd', this, '已复制全机脱敏特征快照！')">复制全机脱敏硬件特征快照</button>
        </div>
    </div>
"@
        } else {
            $feedbackSectionHtml = @"
    <div id="sec-feedback" class="section-title"><span>八、未收录/新型硬件识别与信息库更新反馈</span><span class="badge badge-good">100% 已识别</span></div>
    <div class="card">
        <div>当前内置硬件特征库（<strong>v$(ConvertTo-HtmlSafe $ToolVersion) / KB $(ConvertTo-HtmlSafe $KbDate)</strong>）已全部识别本机核心硬件品牌与主控，无未知新型号。若未来在新款电脑上遇到未收录硬件，此处会自动生成脱敏特征清单；如发现某型号归类有误，也可展开下方脱敏特征码提交修正：</div>
        <details style="margin-top:10px;">
            <summary style="cursor:pointer; font-weight:600; color:#1d4ed8; font-size:13px;">展开本机脱敏硬件特征码快照（不含序列号与主机名，供反馈修正或扩充题库）</summary>
            <pre class="fp-pre">$(ConvertTo-HtmlSafe $FullFingerprintText)</pre>
            <div class="action-row">
                <a class="action-btn primary" href="$(ConvertTo-HtmlSafe $manualIssueUrl)" target="_blank" rel="noopener">前往 GitHub Issues 提交信息库补充/修正</a>
                <button class="action-btn" onclick="copyById('fullFingerprintMd', this, '已复制全机脱敏特征快照！')">复制脱敏硬件特征快照</button>
            </div>
        </details>
    </div>
"@
        }
    }

    $htmlContent = @"
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>$(ConvertTo-HtmlSafe $ToolName) v$(ConvertTo-HtmlSafe $ToolVersion) 硬件深度体检报告 - $(ConvertTo-HtmlSafe $PlatformSummary.ComputerName)</title>
<style>
    :root {
        --bg: #f1f5f9; --card: #ffffff; --text: #0f172a; --muted: #64748b; --border: #e2e8f0;
        --good-bg: #dcfce7; --good-fg: #166534; --good-bd: #86efac;
        --warn-bg: #fef9c3; --warn-fg: #854d0e; --warn-bd: #fde047;
        --bad-bg:  #fee2e2; --bad-fg:  #991b1b; --bad-bd:  #fca5a5;
        --info-bg: #dbeafe; --info-fg: #1e40af; --info-bd: #93c5fd;
    }
    * { box-sizing: border-box; }
    body { margin: 0; padding: 20px 14px 50px; font-family: -apple-system, BlinkMacSystemFont, "Microsoft YaHei", sans-serif; background: var(--bg); color: var(--text); line-height: 1.55; }
    .container { max-width: 1180px; margin: 0 auto; }
    .header { background: linear-gradient(135deg, #0f172a, #1d4ed8); color: #fff; border-radius: 14px; padding: 22px 26px; display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 14px; box-shadow: 0 8px 24px rgba(15,23,42,0.14); }
    .header h1 { margin: 0 0 5px; font-size: 21px; }
    .header .meta { font-size: 13px; color: #cbd5e1; }
    .copy-btn { background: #fff; color: #0f172a; border: none; border-radius: 8px; padding: 10px 16px; font-size: 13px; font-weight: 700; cursor: pointer; box-shadow: 0 2px 6px rgba(0,0,0,0.15); }
    .copy-btn:hover { background: #eff6ff; }
    .nav-bar { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 14px; }
    .nav-pill { background: #fff; border: 1px solid var(--border); border-radius: 999px; padding: 5px 13px; font-size: 12.5px; font-weight: 600; color: #334155; text-decoration: none; }
    .nav-pill:hover { border-color: #2563eb; color: #2563eb; }
    .banner { margin-top: 14px; padding: 13px 18px; border-radius: 10px; font-weight: 700; font-size: 14.5px; border: 1px solid transparent; }
    .badge { display: inline-block; padding: 3px 10px; border-radius: 999px; font-size: 12px; font-weight: 700; border: 1px solid transparent; }
    .badge-good, .banner.badge-good { background: var(--good-bg); color: var(--good-fg); border-color: var(--good-bd); }
    .badge-warn, .banner.badge-warn { background: var(--warn-bg); color: var(--warn-fg); border-color: var(--warn-bd); }
    .badge-bad,  .banner.badge-bad  { background: var(--bad-bg);  color: var(--bad-fg);  border-color: var(--bad-bd); }
    .badge-info  { background: var(--info-bg); color: var(--info-fg); border-color: var(--info-bd); }
    .badge-neutral { background: #f1f5f9; color: #475569; border-color: #cbd5e1; }
    .info-box { background: #eff6ff; border: 1px solid #bfdbfe; color: #1e3a8a; border-radius: 8px; padding: 11px 15px; font-size: 13px; }
    .action-row { display: flex; flex-wrap: wrap; gap: 10px; margin-top: 14px; }
    .action-btn { display: inline-block; background: #f8fafc; color: #0f172a; border: 1px solid #cbd5e1; border-radius: 8px; padding: 8px 14px; font-size: 12.8px; font-weight: 600; cursor: pointer; text-decoration: none; }
    .action-btn:hover { background: #e2e8f0; }
    .action-btn.primary { background: #2563eb; color: #fff; border-color: #1d4ed8; }
    .action-btn.primary:hover { background: #1d4ed8; }
    .fp-pre { background: #f8fafc; border: 1px solid var(--border); border-radius: 8px; padding: 10px 12px; font-size: 12px; overflow-x: auto; white-space: pre-wrap; margin: 10px 0 4px; }
    .overview-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 10px; margin-top: 14px; }
    .ov-card { background: var(--card); border: 1px solid var(--border); border-radius: 10px; padding: 12px 14px; }
    .ov-lbl { font-size: 12px; color: var(--muted); font-weight: 600; margin-bottom: 5px; }
    .ov-val { font-size: 13.5px; font-weight: 700; }
    .section-title { margin: 26px 0 10px; font-size: 17.5px; font-weight: 700; display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; padding-left: 10px; border-left: 4px solid #2563eb; }
    .card, .sub-card { background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 18px; margin-bottom: 12px; box-shadow: 0 1px 3px rgba(0,0,0,0.03); }
    .grid-2 { display: grid; grid-template-columns: repeat(auto-fit, minmax(330px, 1fr)); gap: 12px; }
    .kv-box { background: #f8fafc; border: 1px solid var(--border); border-radius: 8px; padding: 11px 13px; }
    .box-subtitle { font-size: 12.5px; font-weight: 700; color: #334155; margin-bottom: 7px; padding-bottom: 4px; border-bottom: 1px dashed #cbd5e1; }
    .kv { display: flex; justify-content: space-between; gap: 10px; font-size: 13px; padding: 3.5px 0; }
    .kv .k { color: var(--muted); flex-shrink: 0; }
    .kv .v { text-align: right; word-break: break-all; }
    table { width: 100%; border-collapse: collapse; font-size: 13px; }
    th, td { text-align: left; padding: 10px 12px; border-bottom: 1px solid var(--border); vertical-align: top; }
    th { background: #f8fafc; color: #334155; font-weight: 700; font-size: 12px; }
    .sub { font-size: 11.5px; color: var(--muted); margin-top: 2px; }
    code { background: #f1f5f9; padding: 2px 5px; border-radius: 4px; font-family: Consolas, monospace; font-size: 12px; }
    .disk-header { display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px; padding-bottom: 12px; border-bottom: 1px solid var(--border); margin-bottom: 12px; }
    .disk-idx { background: #0f172a; color: #fff; font-size: 11.5px; font-weight: 700; padding: 3px 8px; border-radius: 5px; margin-right: 8px; }
    .disk-title { font-size: 16px; font-weight: 700; margin-right: 8px; }
    .disk-cap { font-size: 12.5px; color: var(--muted); }
    .val-danger { color: #dc2626; font-weight: 700; background: #fee2e2; padding: 1px 6px; border-radius: 4px; }
    .val-warn   { color: #b45309; font-weight: 700; background: #fef3c7; padding: 1px 6px; border-radius: 4px; }
    .notes-box { margin-top: 12px; background: #fffbeb; border: 1px solid #fde68a; border-radius: 8px; padding: 9px 14px; font-size: 12.8px; }
    .notes-box ul, .flag-list { margin: 4px 0; padding-left: 18px; }
    .notes-box li { margin: 3px 0; }
    .li-warn { color: #991b1b !important; font-weight: 600; }
    .advice-li { color: #1d4ed8 !important; }
    .ev-section { margin-top: 10px; }
    .ev-title { font-size: 12px; font-weight: 700; color: #991b1b; margin-bottom: 4px; }
    .mini-table th, .mini-table td { padding: 5px 8px; font-size: 11.8px; }
    .footer { margin-top: 26px; text-align: center; font-size: 12px; color: var(--muted); }
    textarea.hidden-copy { position: fixed; left: -9999px; top: -9999px; }
</style>
</head>
<body>
<div class="container">
    <div class="header">
        <div>
            <h1>$(ConvertTo-HtmlSafe $ToolName) v$(ConvertTo-HtmlSafe $ToolVersion) —— 全硬件真伪与靠谱度深度体检报告</h1>
            <div class="meta">主机：$(ConvertTo-HtmlSafe $PlatformSummary.ComputerName) &nbsp;|&nbsp; 形态：$(ConvertTo-HtmlSafe $PlatformSummary.DeviceForm) &nbsp;|&nbsp; 时间：$(ConvertTo-HtmlSafe $PlatformSummary.InspectTime) &nbsp;|&nbsp; $(if($IsAdmin){'管理员完整模式'}else{'标准用户模式'}) &nbsp;|&nbsp; 特征库：KB $(ConvertTo-HtmlSafe $KbDate)</div>
        </div>
        <button class="copy-btn" onclick="copyById('plainSummary', this, '已复制全机体检摘要！')">一键复制全机体检摘要（发帖 / 维权）</button>
    </div>

    <div class="nav-bar">
        <a class="nav-pill" href="#sec-board">1. 主板与CPU/NPU</a>
        <a class="nav-pill" href="#sec-gpu">2. 显卡与显示器</a>
        <a class="nav-pill" href="#sec-ram">3. 内存条</a>
        <a class="nav-pill" href="#sec-disk">4. 固态与硬盘</a>
        <a class="nav-pill" href="#sec-net">5. 网卡与声卡</a>
        <a class="nav-pill" href="#sec-pwr">6. 电池与电源稳定性</a>
        <a class="nav-pill" href="#sec-pnp">7. 设备管理器异常雷达</a>
        $feedbackNavHtml
    </div>

    <div class="banner $globalCls">综合体检结论：$globalBannerText</div>

    <div class="overview-grid">
        <div class="ov-card"><div class="ov-lbl">主板与固件</div><div class="ov-val"><span class="badge $(Get-BadgeClass $BoardLevel)">$(ConvertTo-HtmlSafe $BoardVerdict)</span></div></div>
        <div class="ov-card"><div class="ov-lbl">处理器与 NPU</div><div class="ov-val"><span class="badge $(Get-BadgeClass $CpuLevel)">$(ConvertTo-HtmlSafe $CpuVerdict)</span></div></div>
        <div class="ov-card"><div class="ov-lbl">显卡与图形</div><div class="ov-val"><span class="badge $(Get-BadgeClass $GpuOverallLevel)">$(ConvertTo-HtmlSafe $GpuOverallTitle)</span></div></div>
        <div class="ov-card"><div class="ov-lbl">内存条 (SPD)</div><div class="ov-val"><span class="badge $(Get-BadgeClass $RamOverallLevel)">$(ConvertTo-HtmlSafe $RamOverallTitle)</span></div></div>
        <div class="ov-card"><div class="ov-lbl">固态与存储</div><div class="ov-val"><span class="badge $(Get-BadgeClass $DiskOverallLevel)">$(ConvertTo-HtmlSafe $DiskOverallTitle)</span></div></div>
        <div class="ov-card"><div class="ov-lbl">设备异常 / 断电日志</div><div class="ov-val"><span class="badge $(Get-BadgeClass (Get-WorstLevel @($PnpFaultLevel, $PowerStabilityLevel)))">异常 $($FaultyPnpDevices.Count) 项 | 断电 $($KernelPower41.Count) 次</span></div></div>
    </div>

    <div id="sec-board" class="section-title"><span>一、整机平台、主板梯队、处理器 (CPU) 与 AI NPU</span></div>
    <div class="grid-2">
        <div class="card" style="margin-bottom:0;">
            <div class="box-subtitle">主板、BIOS 与安全固件 &nbsp;<span class="badge $(Get-BadgeClass $BoardLevel)">$(ConvertTo-HtmlSafe $BoardVerdict)</span></div>
            <div class="kv"><span class="k">操作系统</span><span class="v">$(ConvertTo-HtmlSafe $PlatformSummary.OS)</span></div>
            <div class="kv"><span class="k">整机型号</span><span class="v">$(ConvertTo-HtmlSafe $PlatformSummary.SystemModel)</span></div>
            <div class="kv"><span class="k">主板厂商与型号</span><span class="v"><strong>$(ConvertTo-HtmlSafe $PlatformSummary.Motherboard)</strong></span></div>
            <div class="kv"><span class="k">BIOS 版本/日期</span><span class="v"><code>$(ConvertTo-HtmlSafe $PlatformSummary.BIOS)</code></span></div>
            <div class="kv"><span class="k">启动与安全启动</span><span class="v">$(ConvertTo-HtmlSafe $PlatformSummary.FirmwareMode) | 安全启动: $(ConvertTo-HtmlSafe $PlatformSummary.SecureBoot)</span></div>
            <div class="kv"><span class="k">TPM 安全芯片</span><span class="v">$(ConvertTo-HtmlSafe $PlatformSummary.TpmStatus)</span></div>
            <div class="kv"><span class="k">PCIe 节能策略</span><span class="v">$(ConvertTo-HtmlSafe $PlatformSummary.PciePowerState)</span></div>
            <div class="notes-box"><ul>$boardLis</ul></div>
        </div>
        <div class="card" style="margin-bottom:0;">
            <div class="box-subtitle">处理器 (CPU) 与 AI NPU &nbsp;<span class="badge $(Get-BadgeClass $CpuLevel)">$(ConvertTo-HtmlSafe $CpuVerdict)</span></div>
            <div class="kv"><span class="k">处理器型号</span><span class="v"><strong>$(ConvertTo-HtmlSafe $CpuSummaryObj.Name)</strong></span></div>
            <div class="kv"><span class="k">架构与厂商</span><span class="v">$(ConvertTo-HtmlSafe $CpuSummaryObj.Brand) [$(ConvertTo-HtmlSafe $PlatformSummary.Architecture)]</span></div>
            <div class="kv"><span class="k">核心 / 线程规格</span><span class="v">$($CpuSummaryObj.Sockets) 路 | $($CpuSummaryObj.Cores) 核心 / $($CpuSummaryObj.Threads) 线程</span></div>
            <div class="kv"><span class="k">频率上限与缓存</span><span class="v">$(ConvertTo-HtmlSafe $CpuSummaryObj.MaxClock) | $(ConvertTo-HtmlSafe $CpuSummaryObj.Cache)</span></div>
            <div class="kv"><span class="k">微码与虚拟化</span><span class="v">微码 <code>$(ConvertTo-HtmlSafe $CpuSummaryObj.Microcode)</code> | 虚拟化: $(ConvertTo-HtmlSafe $CpuSummaryObj.Virtualization)</span></div>
            <div class="kv"><span class="k">AI NPU 加速器</span><span class="v">$(ConvertTo-HtmlSafe $CpuSummaryObj.Npu)</span></div>
            <div class="notes-box"><ul>$cpuLis</ul></div>
        </div>
    </div>

    <div id="sec-gpu" class="section-title"><span>二、显卡 (GPU 板卡品牌溯源 / 真实显存) 与显示器面板 EDID</span><span class="badge $(Get-BadgeClass $GpuOverallLevel)">$(ConvertTo-HtmlSafe $GpuOverallTitle)</span></div>
    $($gpuHtml.ToString())
    $monHtml

    <div id="sec-ram" class="section-title"><span>三、内存条深度体检 (SPD 档案 / 克隆重号寨条核查 / 通道频率)</span><span class="badge $(Get-BadgeClass $RamOverallLevel)">$(ConvertTo-HtmlSafe $RamOverallTitle)</span></div>
    <div class="card" style="padding:0; overflow-x:auto;">
        <table>
            <thead><tr><th>插槽位置</th><th>容量 / 规格</th><th>运行频率</th><th>品牌识别</th><th>部件料号 (Part Number)</th><th>物理序列号 (S/N)</th><th>单项评估与依据</th></tr></thead>
            <tbody>$ramRowsHtml</tbody>
        </table>
    </div>
    $ramNotesHtml

    <div id="sec-disk" class="section-title"><span>四、固态硬盘、机械盘与 UFS/eMMC 存储体检 (主控 / 0E 坏块 / 掉盘重置日志)</span><span class="badge $(Get-BadgeClass $DiskOverallLevel)">$(ConvertTo-HtmlSafe $DiskOverallTitle)</span></div>
    $($diskCardsHtml.ToString())

    <div id="sec-net" class="section-title"><span>五、网络通信 (有线 / Wi-Fi / 蓝牙)、声卡芯片解码与多媒体总线</span></div>
    <div class="card" style="padding:0; overflow-x:auto;">
        <table>
            <thead><tr><th style="width:160px">网络模块类型</th><th>设备名称</th><th style="width:170px">连接状态/协商速率</th><th>规格与防坑评估</th></tr></thead>
            <tbody>$netRows</tbody>
        </table>
    </div>
    <div class="card" style="padding:0; overflow-x:auto;">
        <table>
            <thead><tr><th>声卡与音频终端</th><th>底层芯片解码详情</th><th style="width:120px">状态</th></tr></thead>
            <tbody>$audRows</tbody>
        </table>
    </div>
    <div class="card">
        <div class="kv"><span class="k">雷电 / USB4 高速控制器</span><span class="v">$(ConvertTo-HtmlSafe $FeatureDevices.Usb4Thunderbolt)</span></div>
        <div class="kv"><span class="k">摄像头模块</span><span class="v">$(ConvertTo-HtmlSafe $FeatureDevices.Cameras)</span></div>
        <div class="kv"><span class="k">Windows Hello 生物识别</span><span class="v">$(ConvertTo-HtmlSafe $FeatureDevices.Biometrics)</span></div>
        <div class="kv"><span class="k">传感器与连接外设</span><span class="v">$(ConvertTo-HtmlSafe $FeatureDevices.Sensors) &nbsp;|&nbsp; $(ConvertTo-HtmlSafe $PeripheralSummary)</span></div>
    </div>

    <div id="sec-pwr" class="section-title"><span>六、电池损耗真伪与整机电源供电/散热稳定性审计</span></div>
    $batSectionHtml
    <div class="card">
        <div class="kv"><span class="k">近 90 天意外断电强重启 (Kernel-Power 41)</span><span class="v"><strong>$($KernelPower41.Count) 次</strong></span></div>
        <div class="kv"><span class="k">近 90 天系统蓝屏记录 (BugCheck 1001)</span><span class="v"><strong>$BsodCount90d 次</strong></span></div>
        <div class="kv"><span class="k">近 90 天显卡掉驱动恢复 (Display 4101)</span><span class="v"><strong>$($GpuTdrEvents.Count) 次</strong></span></div>
        <div class="kv"><span class="k">近 90 天 WHEA 底层硬件错误</span><span class="v"><strong>$($WheaEvents.Count) 次</strong></span></div>
        <div class="notes-box"><ul>$pwrLis</ul></div>
    </div>

    <div id="sec-pnp" class="section-title"><span>七、设备管理器全局故障与感叹号硬件雷达</span></div>
    $pnpSectionHtml

    $feedbackSectionHtml

    <div class="footer">
        $(ConvertTo-HtmlSafe $ToolName) v$(ConvertTo-HtmlSafe $ToolVersion) (KB $(ConvertTo-HtmlSafe $KbDate)) · 纯本地离线生成 · 零后台上传 · 兼容 Windows 10 / Windows 11 (x86 / x64 / ARM64) · <a href="$(ConvertTo-HtmlSafe $RepoUrl)" target="_blank" rel="noopener" style="color:#2563eb;text-decoration:none;">GitHub 项目主页</a>
    </div>
</div>
<textarea id="plainSummary" class="hidden-copy">$(ConvertTo-HtmlSafe $PlainSummaryText)</textarea>
<textarea id="unrecFeedbackMd" class="hidden-copy">$(ConvertTo-HtmlSafe $FeedbackText)</textarea>
<textarea id="fullFingerprintMd" class="hidden-copy">$(ConvertTo-HtmlSafe $FullFingerprintText)</textarea>
<script>
function copyById(id, btn, okMsg) {
    var ta = document.getElementById(id);
    if (!ta) return;
    ta.select();
    try {
        if (navigator.clipboard && navigator.clipboard.writeText) { navigator.clipboard.writeText(ta.value); }
        else { document.execCommand('copy'); }
        var old = btn.innerText; btn.innerText = okMsg || '已复制！';
        setTimeout(function(){ btn.innerText = old; }, 2200);
    } catch (e) { alert('复制失败，请手动复制'); }
}
</script>
</body>
</html>
"@

    try {
        [System.IO.File]::WriteAllText($htmlFile, $htmlContent, (New-Object System.Text.UTF8Encoding($true)))
        Write-Host ""
        Write-Host "========================================================================" -ForegroundColor Green
        Write-Host "  [全硬件体检完成] 已生成可视化交互式报告：" -ForegroundColor Green
        Write-Host "  $htmlFile" -ForegroundColor White
        Write-Host "========================================================================" -ForegroundColor Green
        if (-not $NoOpen) {
            try { Start-Process -FilePath $htmlFile | Out-Null } catch {}
        }
    } catch {
        Write-Host "[HTML 报告保存失败] $($_.Exception.Message)" -ForegroundColor Red
    }
}

if (-not $NoPause) {
    Write-Host ""
    Write-Host "按回车键退出窗口..." -ForegroundColor Gray
    try { [void][Console]::ReadLine() } catch {}
}
