# PC Hardware Inspector

**Windows 全硬件真伪鉴别、健康度评估与靠谱度一键深度体检工具**

[![CI](https://github.com/minwiki7456/pc-hardware-inspector/actions/workflows/ci.yml/badge.svg)](https://github.com/minwiki7456/pc-hardware-inspector/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/minwiki7456/pc-hardware-inspector?label=Release)](https://github.com/minwiki7456/pc-hardware-inspector/releases/latest)
[![Platform](https://img.shields.io/badge/Windows-10%20%7C%2011%20%7C%20Server-0078D6)](https://github.com/minwiki7456/pc-hardware-inspector)
[![Arch](https://img.shields.io/badge/Arch-x64%20%7C%20x86%20%7C%20ARM64-success)](https://github.com/minwiki7456/pc-hardware-inspector)

**PC Hardware Inspector** 是一套**零第三方依赖、不加载任何第三方内核态驱动（`.sys`）、纯本地运行**的 Windows 硬件深度体检与防坑工具。专为**新装机验收、二手电脑/笔记本/掌机排查、电商整机防缩水维权，以及蓝屏/假死/掉盘/掉驱动故障溯源**而设计，3~5 秒内即可输出终端彩色结论与离线可视化 HTML 交互式报告。

---

## 目录

1. [快速操作使用指南（在线 `irm | iex` 与离线便携版）](#一快速操作使用指南在线-irm--iex-与离线便携版)
2. [体检报告阅读理解与科学判读方法（必读）](#二体检报告阅读理解与科学判读方法必读)
3. [技术栈与架构设计](#三技术栈与架构设计)
4. [十大硬件模块底层检测原理](#四十大硬件模块底层检测原理)
5. [编译、打包与 GitHub Actions 发布机制](#五编译打包与-github-actions-发布机制)
6. [未收录新硬件提示与信息库更新指南](#六未收录新硬件提示与信息库更新指南)
7. [许可证](#七许可证)

---

## 一、快速操作使用指南（在线 `irm | iex` 与离线便携版）

本工具参考 [Microsoft-Activation-Scripts (MAS)](https://github.com/massgravel/Microsoft-Activation-Scripts) 的分发体验，同时提供 **PowerShell 一行命令在线运行** 与 **Release 独立单文件离线双击运行** 两种零门槛方式。

### 方法 1：PowerShell 在线一键运行（推荐有网环境，免手动下载）

1. 在 Windows 10 或 Windows 11 上右键点击「开始」按钮，选择 **终端 (Terminal)** 或 **Windows PowerShell**。
2. 复制粘贴以下命令并按回车：

```powershell
irm https://raw.githubusercontent.com/minwiki7456/pc-hardware-inspector/main/get.ps1 | iex
```

> **提示**：
> - 脚本会自动弹出 UAC 请求管理员权限以解锁完整检测项；若当前电脑无管理员密码或在受限账户下点击了「否」，工具**不会闪退**，会自动降级为标准用户权限继续完成检测。
> - 检测完成后，离线 HTML 可视化报告默认保存在**桌面**（或当前非系统工作目录）并自动调用浏览器打开。
> - **早期 Windows 10（如 1507~1809 未默认启用 TLS 1.2）兼容命令**：
>   ```powershell
>   [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072; irm https://raw.githubusercontent.com/minwiki7456/pc-hardware-inspector/main/get.ps1 | iex
>   ```
> - **在线带参数运行（如同时导出 JSON、不自动弹窗）**：
>   ```powershell
>   & ([ScriptBlock]::Create((irm https://raw.githubusercontent.com/minwiki7456/pc-hardware-inspector/main/get.ps1))) -ExportJson -IncludeUsb
>   ```

### 方法 2：下载 Release 单文件便携版（推荐装机 U 盘 / 无网离线环境）

前往 [**GitHub Releases 最新版本页面**](https://github.com/minwiki7456/pc-hardware-inspector/releases/latest) 下载便携产物：

| 发布文件名 | 适用场景与操作方式 |
| :--- | :--- |
| **`PC-Hardware-Inspector-Portable.cmd`** | **最推荐**：真正独立的单文件便携版，拷入 U 盘或通过聊天工具发到目标电脑上**直接双击**即可运行，报告生成在同一目录（若 U 盘只读则自动保存到桌面）。 |
| **`PC-Hardware-Inspector-v1.0.1.zip`** | 完整离线压缩包，内含单文件版 `PC-Hardware-Inspector-Portable.cmd`、模块化 `Run-Inspector.bat` + `HardwareInspector.ps1`、`get.ps1`、完整说明文档 `README.md` 与 `LICENSE`。 |
| **`HardwareInspector.ps1`** | 独立 PowerShell 核心引擎脚本，供 `get.ps1` 在线加速拉取及命令行批量自动化调用。 |
| **`SHA256SUMS.txt`** | 所有发布产物的 SHA-256 校验值，可通过 `Get-FileHash <文件> -Algorithm SHA256` 校验完整性。 |

> **U 盘验机贴心设计**：工具默认会自动识别并跳过外置 USB 移动存储设备的靠谱度评分，因此直接插着体检 U 盘双击运行，**不会把你自己的 U 盘误算进被测电脑的硬盘评分中**（如需一并检测外置移动固态，可加 `-IncludeUsb` 参数）。

### 方法 3：命令行参数与批量自动化调用

针对装机店批量验收、企业 IT 资产巡检或 CI 调用，可直接执行 `HardwareInspector.ps1`：

```powershell
# 静默批量体检：指定报告目录，同时导出 HTML 与 JSON 结构化数据，不弹浏览器、不等待按键
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\HardwareInspector.ps1 -OutputDir "D:\验收存档" -ExportJson -NoOpen -NoPause

# 查询当前工具与硬件特征库版本
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\HardwareInspector.ps1 -Version
```

| 命令行参数 | 等效环境变量（供单文件 `.cmd` 使用） | 功能说明 |
| :--- | :--- | :--- |
| `-OutputDir <路径>` | `INSPECTOR_BASE_DIR=<路径>` | 指定 HTML 与 JSON 报告输出目录 |
| `-ExportJson` | `HWI_EXPORT_JSON=1` | 额外导出 `HardwareReport_<Host>_<Time>.json` 结构化数据 |
| `-IncludeUsb` | — | 将外置 USB 存储设备纳入存储模块主评分 |
| `-NoHtml` | — | 仅在终端输出检测结果，不生成 HTML 文件 |
| `-NoOpen` | `HWI_NO_OPEN=1` | 生成 HTML 报告后不自动启动浏览器 |
| `-NoPause` | `HWI_NO_PAUSE=1` | 运行结束后不等待回车确认，立即退出进程 |
| `-NoFeedback` | `HWI_NO_FEEDBACK=1` | 隐藏未收录新硬件收集与反馈提示模块 |
| `-Version` | — | 输出当前语义化版本号与特征库日期并退出 |

---

## 二、体检报告阅读理解与科学判读方法（必读）

硬件体检不是跑分娱乐，理解每个结论背后的**工程逻辑与概率边界**，才能既不被奸商忽悠，也不因正常现象自己吓自己。

### 1. 四类状态标签的准确含义

- **绿色 `靠谱 / 正常`**：品牌属于一线原厂、主流正规模组大厂或正规品牌机 OEM 供应链，且底层健康指标、驱动状态与近 90 天系统日志均无异常。
- **黄色 `一般 / 需留意`**：硬件主体可用，但存在需要人工知晓或优化的细节——例如：高频内存忘了进 BIOS 开 `XMP/EXPO`、千兆网卡被劣质四芯网线拖慢到 `100 Mbps`、购买了历史上矿卡翻新率较高的显卡型号需烤机复核、电池中度损耗，或某新型号暂未收录进本地字典。
- **红色 `不靠谱 / 高风险预警`**：检出了**明确的劣质山寨特征**（如内存三无 SPD + 多根克隆相同序列号、华强北翻新 `X79/X99` 寨板、ES 工程测试版 CPU、刷 BIOS 假显卡）或**实质性硬件劣化/故障证据**（如固态 `0E > 0` 坏块、`stornvme 129` 频繁卡死重置、设备管理器 `Code 43` 核心报错）。
- **蓝色 `待收录 X 项`（第八节新硬件反馈）**：设备拥有规范的硬件 ID 与型号，仅因属于新上市硬件、企业级部件或小众 OEM 料号而尚未录入当前本地特征库。

### 2. 三条核心判读原则

1. **「不靠谱 ≠ 立刻暴毙，靠谱 ≠ 永不损坏」**：
   - 白牌寨条或三线公版固态（无品牌定制固件、多用降级白片）的问题在于**品控下限极低、无预警掉盘率远高于一线原厂**。内存不靠谱顶多蓝屏重启，平时稳定可凑合用；**固态硬盘一旦掉盘则直接毁灭数据**，因此检出高风险固态时，第一反应永远是**开启云同步或异地备份重要资料**。
   - 就算是一线大厂旗舰盘，只要出现 `0E > 0` 或重映射坏道，同样必须立刻备份换盘。
2. **「未收录 ≠ 山寨杂牌」**：
   - 真正的山寨三无配件通常表现为**连标准协议字段都懒得写或批量克隆**（如内存 `Manufacturer: Unknown` + 料号全空白 + 两根序列号一模一样；固态序列号为 `0000_0000_0000_0002.` + 未定制公版子系统 ID）。
   - 而未来新发布的正规硬件即便提示「未收录」，也会具备清晰的厂商字符串、唯一序列号以及健康的底层 SMART 数据（`0E = 0`、`03 = 100%`、零重置日志）。
3. **「新机验翻新看累计指标，老机排故障看错误计数与日志」**：
   - **验收全新电脑/全新硬盘**：重点盯固态的 **`0C` 通电时间**（全新机通常少于 10~30 小时）、**`07` 累计写入量**（全新机通常仅系统出厂封装写入数十至数百 GB）以及笔记本电池的**充放电循环次数**（新机通常 0~5 次）。若刚拆封的「全新机」硬盘已通电上千小时或写入几十 TB，必为二手退货机、展示机或矿盘翻新。
   - **排查卡顿/死机/蓝屏老电脑**：重点盯固态 **`0E` 媒体完整性错误**、**近 90 天 `stornvme 129` 重置次数**、显卡 **`Display 4101` 掉驱动次数**、**`WHEA` 底层硬件错误**、**`Kernel-Power 41` 意外断电次数**与设备管理器 **`Code 43` 故障项**。

### 3. 重点硬件关键指标速查表

| 硬件模块 | 最核心的「一票否决/高危」指标 | 常见「正常现象（勿误判）」 |
| :--- | :--- | :--- |
| **固态硬盘 (SSD)** | • **`0E` 媒体与数据完整性错误 > 0**（颗粒已出不可纠正坏块）<br>• **`03` 可用备用空间 < 100%**（已动用冗余块填补坏块，跌近阈值即寿终）<br>• **`stornvme 129` 控制器重置**（读写卡死超时，掉盘前兆）<br>• SATA 盘 **`05` 重映射 / `C5` 待映射扇区 > 0** | • **PCIe 4.0 盘跑在 PCIe 3.0 x4**：装在 B450/B560 等老主板插槽上的正常向下兼容（只有 `x4` 掉到 `x2/x1` 才是接触不良或掉速 Bug）<br>• **板载 UFS/eMMC 无 SMART**：Windows 原生 `ufs.sys` 驱动不开放 SMART 寄存器 |
| **内存条 (RAM)** | • **两根及以上插槽内存物理序列号完全相同**（作坊用同一 SPD 模板批量刷写的寨条铁证）<br>• 台式机/插槽本内存 `Unknown` 厂商 + 空白料号 | • **轻薄本 / 掌机 / 骁龙 ARM 本无序列号或 Unknown**：板载焊死 `LPDDR4X/5X` 或 SoC 封装内存无独立 SPD 芯片，工具已自动豁免 |
| **显卡 (GPU)** | • 设备管理器报 **`Code 43`**（核心/显存虚焊损坏，或魔改矿卡/假卡驱动拦截）<br>• 标称 GTX 1050Ti/1060 但核心代号为老旧费米架构或显存仅 1GB（刷 BIOS 假卡） | • 任务管理器或传统软件显示 RTX 4080/4090 显存仅 `4GB`：那是旧式 32 位 WMI 溢出 Bug，本工具读取注册表 64 位 `qwMemorySize` 显示真实 16G/24G/32G |
| **主板 / CPU / 电源** | • 主板显示 `Intel Corporation X79/X99/B75` + 老至强 `E5`（典型洋垃圾翻新寨板整机）<br>• CPU 名称含 `0000%@` 或 `AMD Eng Sample`（ES 测试版）<br>• 高负载黑屏重启且 `Kernel-Power 41` 频发但 `0` 蓝屏（高度指向虚标劣质电源断电保护） | • 酷睿 11~14 代笔记本固态主控显示「VMD/RAID 托管」：品牌机 BIOS 默认开启了 Intel VMD，物理主控 PCIe ID 被虚拟层隐藏属正常设置 |

### 4. 纯软件免驱动方案的四个客观物理边界

为确保在任何 Win10/Win11（含开启 HVCI 内核隔离及 ARM64 设备）上 **100% 安全运行、绝不引发蓝屏或报毒**，本工具不加载第三方内核驱动、不向硬盘发送主控厂未公开的私有指令，因此以下约 5% 的极端场景存在客观物理边界：

1. **台式机 ATX 电源 (PSU) 与散热器品牌**：传统台式机电源没有任何数据线连接主板汇报自身型号，世上任何软件都读不出电源铭牌。购买整机（尤其搭配 RTX 4070/5070 及以上中高端显卡）请务必打开机箱侧板肉眼核对电源品牌与额定功率。
2. **高仿完整套牌假内存 & 具体超频颗粒 Die 步进**：若造假者把假金士顿 SPD 按正品完整克隆（真厂商码 + 真料号 + 每根递增不同序列号），或超频玩家需确认海力士 `A-die` / 三星 `B-die`，免驱动的 SMBIOS 层无法穿透，需拆马甲看颗粒丝印或使用走内核 `SMBus` 驱动的专用工具。
3. **同主控下的「原厂正片 vs 第三方自封白片」底层晶圆 Flash ID**：标准 NVMe 协议不汇报闪存晶圆封测等级（需主控厂专有 `nvme_flash_id` 私有指令工具）。
4. **企业级硬件阵列卡 / 不支持透传的外置 USB 硬盘盒**：会屏蔽底层物理磁盘 SMART 直读。

---

## 三、技术栈与架构设计

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│                         分发与启动层 (Zero-Install)                          │
│  • 在线引导: get.ps1 (纯 7-bit ASCII, TLS 1.2, UTF-8 字节解码, 防劫持验签)   │
│  • 离线单文件: PC-Hardware-Inspector-Portable.cmd (ASCII 批处理 + UTF-8 载荷)│
│  • 模块化入口: Run-Inspector.bat ──► HardwareInspector.ps1 (UTF-8 with BOM)  │
└───────────────────────────────────────┬──────────────────────────────────────┘
                                        ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│                  核心采集与硬件解码层 (Windows 原生内置组件)                 │
│  • PowerShell 5.1 / 7+ 引擎 (兼容 Win10 1507+ / Win11 | x86 / x64 / ARM64)   │
│  • 运行时编译 C# P/Invoke (Add-Type -> kernel32.dll DeviceIoControl)         │
│  • CIM / WMI 双通道容错查询 (root\cimv2 + root\wmi + Security\MicrosoftTpm)  │
│  • 注册表底层二进制直读 (SMBiosData / EDID / qwMemorySize / CentralProcessor)│
│  • Windows 事件日志高速哈希路由 (System Level 1..3 近 90 天硬件故障回溯)     │
└───────────────────────────────────────┬──────────────────────────────────────┘
                                        ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│                    规则判定、脱敏反馈与多端报告输出层                        │
│  • 品牌梯队与防坑知识库 + 未收录新硬件自动收集器 (零序列号/零主机名脱敏)     │
│  • 终端彩色分级摘要 + 离线零外部依赖 HTML5 交互式报告 + JSON 结构化导出      │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 核心架构选型理由

- **Windows PowerShell 5.1 + `.NET` `Add-Type` 内联 C#**：每一台原版 Windows 10、Windows 11 及 Windows Server 均出厂内置 PowerShell 5.1 与 `.NET Framework 4.x` C# 编译器，无需用户安装 Python、Node.js 或 VC++ 运行库，单文件体积仅约 180 KB。
- **零内核驱动（Driverless）跨架构安全模型**：传统硬件检测软件常捆绑 `WinRing0.sys` 等老旧内核驱动，在 **Windows on ARM (`ARM64`)** 上因驱动无法跨架构仿真而直接失效，在开启「内存完整性（HVCI）」的 Win11 或安装反作弊系统的电脑上常被拦截甚至蓝屏。本工具全部走用户态标准 Win32 IOCTL、WMI 与系统注册表，原生通吃 `x86`、`x64` 与 `ARM64`。
- **Polyglot 单文件与纯 ASCII 文件命名规范**：
  - **全仓库文件名及生成的报告文件名（`HardwareReport_<Host>_<Time>.html` / `.json`）均采用纯 7-bit ASCII 英文命名**，彻底规避英文/日文 Windows、WinPE、Git 八进制转义、ZIP 跨平台解压及 GitHub Releases 附件清洗带来的文件名乱码问题；同时保留 **100% 中文交互终端、中文可视化 HTML 报告与中文反馈表单**。
  - Windows `cmd.exe` 若遇到文件头含 UTF-8 BOM（`EF BB BF`）会在第一行报错；而 Windows PowerShell 5.1 若读取**不含** UTF-8 BOM 的 `.ps1` 文件，则会按系统本地 ANSI 代码页（中文系统为 GBK，英文系统为 Windows-1252）错误解码中文字符串。
  - 单文件便携版 `.cmd` 前 22 行采用**无 BOM 纯 ASCII** 批处理脚本负责 UAC 提权与自定位，在 `exit /b` 之后存放明文 UTF-8 PowerShell 源码；运行时由引导命令按 `Encoding::UTF8` 精确切片并以 **UTF-8 with BOM** 写入临时 `.ps1` 执行，既彻底根除跨语言系统乱码，又避免 Base64 编码命令触发杀毒软件 AMSI 误报。

---

## 四、十大硬件模块底层检测原理

1. **平台架构、形态与主板/固件安全**：
   - 通过 `$env:PROCESSOR_ARCHITEW6432` 与 `Win32_Processor.Architecture`（`12 = ARM64`、`9 = x64`、`0 = x86`）穿透 WOW64 仿真层识别真实宿主架构；综合 `Win32_SystemEnclosure.ChassisTypes`、DMI 特征与 Hypervisor 标识自动区分台式机、笔记本、二合一平板、Windows 游戏掌机、迷你主机、服务器及各类虚拟机。
   - 检查 `HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State` 与 `Win32_Tpm` / `SecurityDevices` 判定 UEFI 模式、安全启动与 TPM 2.0 状态。
2. **处理器 (CPU) 微码与 AI NPU**：
   - 解析 `HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0` 中的二进制 `Update Revision` 获取底层 CPU 微码版本（如核验 Intel 13/14 代带 K 桌面处理器是否升级至 `0x12B` 及以上防过压微码）；通过正则表达式匹配工程样品（ES）特征与退役服务器洋垃圾型号。
   - 扫描 PnP `ComputeAccelerator` 设备类（GUID `{f01a9d53-3ff6-48d2-9f97-c8a7004be10c}`）识别 Intel AI Boost、AMD Ryzen AI (XDNA) 与高通 Hexagon NPU。
3. **显卡 (GPU) 64 位显存与板卡品牌溯源**：
   - `Win32_VideoController.AdapterRAM` 为 32 位无符号整数，显存超过 4 GB 时会发生截断溢出。工具直接读取 `HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\000*` 下的 64 位 `HardwareInformation.qwMemorySize` 获取精确显存容量。
   - 解析 `PCI\VEN_xxxx&DEV_xxxx&SUBSYS_DDDDVVVV` 中的后 4 位小端序子系统厂商 ID（`VVVV`），免拆机映射出华硕（`1043`）、微星（`1462`）、技嘉（`1458`）、七彩虹（`7377`）、蓝宝石（`1DA2`）等具体 AIC/AIB 板卡出品方。
4. **显示器与笔记本内屏 EDID 解码**：
   - 通过 `root\wmi` 的 `WmiMonitorID` 锁定当前真正通电激活的显示器（过滤注册表历史插拔残影），并结合 `HKLM:\SYSTEM\CurrentControlSet\Enum\DISPLAY\...\Device Parameters\EDID` 的原始 128 字节二进制数据，扫描偏移 `54 / 72 / 90 / 108` 处的 18 字节描述符块（Tag `0xFC` / `0xFE`），提取液晶面板真实工程料号与物理尺寸。
5. **内存条 SMBIOS Type 17 双源核验**：
   - 联合 `Win32_PhysicalMemory` 与 `HKLM:\SYSTEM\CurrentControlSet\Services\mssmbios\Data` 中的 `SMBiosData` 原始字节流，按 SMBIOS 规范逐结构解码 Type 17（提取第 27 字节低 4 位 Rank 数及 SMBIOS 3.2+ 偏移 `40..41` 处的原始双字节 JEDEC 模组厂商 ID），跨插槽比对非零物理序列号是否重复克隆。
6. **固态硬盘免管理员原生 NVMe SMART 直读与主控溯源**：
   - 内嵌 C# 调用 `CreateFile("\\\\.\\PhysicalDriveN", dwDesiredAccess: 0, ...)` —— 因为 `IOCTL_STORAGE_QUERY_PROPERTY (0x002D1400)` 定义为 `FILE_ANY_ACCESS`，传入 `dwDesiredAccess = 0`（仅元数据查询访问，不请求扇区读写权限）可在**无需管理员提权**的标准用户模式下直接发送 `STORAGE_PROTOCOL_SPECIFIC_DATA (ProtocolTypeNvme = 3)`：
     - 请求 `NVMeDataTypeIdentify (CNS = 1)` 读取 4096 字节控制器标识结构（提取真实 20 位盘体序列号、NVMe 版本及偏移 `272` 处的 `HMPRE` 主机内存缓冲大小以硬件级实锤是否有独立 DRAM 缓存）。
     - 请求 `NVMeDataTypeLogPage (LogId = 0x02)` 读取 512 字节 SMART / Health 日志（精确解析开尔文温度、`03` 可用备用空间、`05` 已用寿命、`06/07` 主机读写数据单位、`0B/0C/0D` 通电与不安全关机、**`0E` 媒体与数据完整性错误**）。
   - 通过 `DEVPKEY_Device_Parent` 追溯父级 PCIe 控制器 `VEN/DEV/SUBSYS` 与 `DEVPKEY_PciDevice_CurrentLinkWidth` 协商带宽，并通过 `DEVPKEY_Device_Service` 识别隔离 `iaStorVD`（Intel VMD）等虚拟 RAID 控制器，防止将 VMD 托管下的第三方杂牌盘误判为 Intel 原厂盘；SATA 盘在管理员模式下回退解析 `MSStorageDriver_FailurePredictData` 的 30 项 12 字节 ATA SMART 属性表。
7. **网卡、声卡 Codec 芯片、电池损耗与全局故障雷达**：
   - **物理网卡筛选**：仅匹配 `PCI\ | USB\ | SD\ | ACPI\` 等真实总线前缀，自动滤除各类 VPN/TUN（如 Wintun / Clash / WireGuard）软件虚拟网卡。
   - **声卡芯片透视**：解析 `HDAUDIO\FUNC_01&VEN_xxxx&DEV_yyyy` 硬件 ID，将笼统的 `"Realtek High Definition Audio"` 还原为真实的 `ALC897`、`ALC892`、`ALC1220`、`ALC4080` 等具体芯片型号。
   - **电池健康度**：直读 `root\wmi` 的 `BatteryStaticData.DesignedCapacity`、`BatteryFullChargedCapacity` 与 `BatteryCycleCount` 计算实测损耗率。
   - **日志单次扫描路由**：单次拉取近 90 天 `System` 日志（`Level = 1, 2, 3`），先按哈希表过滤 `ProviderName` 再格式化消息文本，在 0.2 秒内完成 `stornvme 129`（通过 `DEVICEMAP\Scsi` `RaidPortN` 双向关联具体物理盘）、`disk 7/153/154`、`Display 4101`、`WHEA-Logger`、`Kernel-Power 41` 与 `BugCheck 1001` 的全量归因。

---

## 五、编译、打包与 GitHub Actions 发布机制

### 1. 本地编译与打包

本项目源码以 `HardwareInspector.ps1` 为单一事实来源（Single Source of Truth）。当你修改了 `HardwareInspector.ps1` 或 `get.ps1` 后，在仓库根目录运行构建脚本即可完成编码规范化、AST 语法静态检查并重新编译生成单文件便携版：

```powershell
# 1. 本地规范化编码 (UTF-8 BOM / 纯 ASCII) 并重新打包 PC-Hardware-Inspector-Portable.cmd
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-SingleFile.ps1

# 2. 执行 CI 级严格静态检查 (验证纯 ASCII 文件名、PS 5.1 AST 零错误、无弯引号隐患及单文件哈希同步)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-SingleFile.ps1 -Check

# 3. 编译生成完整的 GitHub Release 分发产物目录 (dist\) 与 SHA256SUMS.txt
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-SingleFile.ps1 -ReleaseOutDir dist
```

> **关于内联 C# 编译**：`HardwareInspector.ps1` 中的 `HwInspectorV2.NvmeNative` 原生通信类会在运行时通过 PowerShell 内置的 `Add-Type` 调用系统自带 `.NET` 编译器在内存中即时编译，无需在本地预先安装 Visual Studio 或 `.NET SDK`。

### 2. GitHub Actions 自动化流水线

仓库内置两条自动化工作流：

- **持续集成校验（[`.github/workflows/ci.yml`](./.github/workflows/ci.yml)）**：每次推送到 `main` 分支或提交 PR 时自动在 `windows-latest` 环境运行，分别使用 **Windows PowerShell 5.1** 与 **PowerShell 7** 执行 `Build-SingleFile.ps1 -Check` 语法编码校验，并对 `.ps1` 主脚本与编译出的单文件 `.cmd` 进行端到端冒烟实测，确保生成的 HTML 与 JSON 报告完整有效。
- **自动编译发布 Release（[`.github/workflows/release.yml`](./.github/workflows/release.yml)）**：当推送符合语义化版本规范的 Git 标签（如 `v1.0.0`）时自动触发：
  1. 校验 Git 标签号必须与 `HardwareInspector.ps1` 内的 `$ToolVersion` 严格一致；
  2. 调用 `Build-SingleFile.ps1 -ReleaseOutDir dist` 编译出独立单文件 `PC-Hardware-Inspector-Portable.cmd`、独立 `HardwareInspector.ps1`、完整 `PC-Hardware-Inspector-vX.Y.Z.zip` 压缩包及 `SHA256SUMS.txt`；
  3. 对编译产物执行无头冒烟测试，测试通过后自动创建 GitHub Release 并挂载全部便携文件与校验表。

发布新版本的标准流程：

```powershell
# 1. 更新 HardwareInspector.ps1 中的 $ToolVersion (例如 "1.1.0")
# 2. 重新编译同步单文件便携版并运行自检
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-SingleFile.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-SingleFile.ps1 -Check

# 3. 提交代码并推送语义化版本标签，GitHub Actions 将自动构建并发布 Release
git add .
git commit -m "release: v1.1.0"
git tag v1.1.0
git push origin main --tags
```

---

## 六、未收录新硬件提示与信息库更新指南

随着新一代处理器、显卡、PCIe 5.0/6.0 主控芯片及品牌机新款 OEM 料号不断上市，工具内置了**未收录硬件自动感知与零隐私反馈机制**：

1. **自动识别与友好提示**：当检测到某硬件拥有规范的硬件标识（非三无空白），但尚未命中内置品牌/主控/面板/声卡字典时，工具会在终端第七节与 **HTML 报告第八节「未收录/新型硬件识别与信息库更新反馈」** 中列出明细，不会将其草率误判为山寨劣质件。
2. **严格的隐私脱敏**：自动生成的反馈清单**仅提取公开规格特征**（如 `Model`、`Firmware`、`PCI VEN/DEV/SUBSYS`、`EDID` 厂商码、`HDAUDIO` 芯片码、系统版本与架构），**绝不包含任何硬件物理序列号（S/N）、计算机名称或个人账户名**。
3. **一键提交更新**：
   - 在 HTML 报告第八节点击 **「一键提交到 GitHub Issue（自动预填脱敏信息）」**，浏览器会直接打开本仓库的 [未收录新硬件反馈表单](./.github/ISSUE_TEMPLATE/hardware-unrecognized.yml) 并自动填好全部硬件标识；
   - 或点击 **「复制未收录硬件反馈 Markdown」** / **「复制脱敏硬件特征快照」** 粘贴提交至 [GitHub Issues](https://github.com/minwiki7456/pc-hardware-inspector/issues)。
4. **维护者扩充知识库位置速查**（均位于 `HardwareInspector.ps1` 顶部字典区）：
   - 显卡板卡/整机子系统品牌：`$PciSubsysVendorMap`
   - 显示器与笔记本屏幕面板厂：`$EdidVendorMap`
   - 板载声卡 Codec 芯片型号：`$HdaCodecMap`
   - 内存品牌与 JEDEC 编码：`Get-MemoryBrandInfo`
   - NVMe 主控芯片型号：`Get-NvmeControllerInfo`
   - 固态/机械/UFS 硬盘品牌梯队：`Get-DiskBrandClassification`

---

## 七、许可证

本项目遵循仓库根目录下的 [LICENSE](./LICENSE) 许可协议分发。
