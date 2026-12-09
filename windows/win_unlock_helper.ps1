<#
.SYNOPSIS
    rtx-sweetspot-kit (Windows) - Safe wrapper for upstream physicsdolphin/nv-uefi-unlocker
.DESCRIPTION
    MIT License (this wrapper script).
    Upstream project: https://github.com/physicsdolphin/nv-uefi-unlocker (GPL-2.0-only).
    - Performs read-only hardware/UEFI/Secure Boot/BitLocker preflight safety checks.
    - Downloads official upstream releases directly from GitHub and verifies SHA-256 checksums.
    - Launches upstream make-usbroot.ps1 to prepare a FAT32 UEFI boot USB (no internal ESP edits).
    - Pairs cleanly with windows\rtx_power_sweetspot_win.bat for official nvidia-smi -pl power limits.
#>
[CmdletBinding()]
param(
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$ScriptDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$UpstreamRepo = 'physicsdolphin/nv-uefi-unlocker'
$PinnedTag    = 'v2.2.1'
$PinnedZip    = 'nv-uefi-unlocker-v2.2.1.zip'
$PinnedZipSha = '581fb4106a884c38f5a3b5049dab4aef88f32c3c396c35744068806eac19584e'
$PinnedDiag   = 'ssdiag-x86_64-windows-0.8.24.exe'
$PinnedDiagSha= '38efa4da231ebbd38c39fd0c4a79857f1b1a3b18f0484a58ec39ddb69ccd32de'
$WorkDir      = Join-Path $ScriptDir 'nv-uefi-unlocker'
$DownloadDir  = Join-Path $ScriptDir 'downloads'

function Write-Banner {
    param([switch]$NoClear)
    if (-not $NoClear) { Clear-Host }
    Write-Host '========================================================================' -ForegroundColor Cyan
    Write-Host '  rtx-sweetspot-kit (Windows) · Tensor Core 算力解锁助手' -ForegroundColor White
    Write-Host '  封装上游开源项目: physicsdolphin/nv-uefi-unlocker (GPL-2.0-only)' -ForegroundColor Gray
    Write-Host '  原理: FAT32 U 盘预驱动 UEFI 引导 · 不刷 VBIOS · 不改系统 ESP · 断电还原' -ForegroundColor DarkCyan
    Write-Host '========================================================================' -ForegroundColor Cyan
}

function Find-NvidiaSmi {
    $cmd = Get-Command nvidia-smi -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $fallback = 'C:\Program Files\NVIDIA Corporation\NVSMI\nvidia-smi.exe'
    if (Test-Path $fallback) { return $fallback }
    return $null
}

function Test-IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p  = New-Object Security.Principal.WindowsPrincipal($id)
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Classify-GpuName {
    param([string]$GpuName)
    if ($GpuName -match 'RTX\s*50\d{2}|Blackwell') {
        return @{ Eligible = $false; Family = 'RTX 50 (Blackwell)'; Note = '不支持 fmla32 算力解锁（仅支持官方功耗墙调节）' }
    }
    if ($GpuName -match 'RTX\s*40\d{2}') {
        return @{ Eligible = $true; Family = '40'; Note = 'RTX 40 系 (Ada) · 上游 nv-uefi-unlocker 支持' }
    }
    if ($GpuName -match 'RTX\s*30\d{2}') {
        return @{ Eligible = $true; Family = '30'; Note = 'RTX 30 系 (Ampere) · 上游 nv-uefi-unlocker 支持' }
    }
    if ($GpuName -match 'RTX\s*20\d{2}|GTX\s*16\d{2}|TITAN\s*RTX') {
        return @{ Eligible = $true; Family = '20'; Note = 'RTX 20 / GTX 16 系 (Turing) · 上游 nv-uefi-unlocker 支持' }
    }
    if ($GpuName -match 'RTX\s*(6000|5000|4000|A\d{4})|L40|H100|A100|Quadro') {
        return @{ Eligible = $false; Family = 'Workstation / DC'; Note = '专业卡/计算卡出厂通常已全速，无需解锁' }
    }
    return @{ Eligible = $false; Family = 'Unknown'; Note = '未在 GeForce 16/20/30/40 常见列表中，请先核对上游兼容性矩阵' }
}

function Run-PreflightCheck {
    Write-Host ''
    Write-Host '[1/4] 显卡型号与驱动体检' -ForegroundColor Yellow
    $nvsmi = Find-NvidiaSmi
    $anyEligible = $false
    $hasBlocked50 = $false
    if (-not $nvsmi) {
        Write-Host '  [警告] 未检测到 nvidia-smi，请确认已安装 NVIDIA 官方驱动。' -ForegroundColor Red
    } else {
        $lines = & $nvsmi --query-gpu=index,name,driver_version,pci.bus_id,power.default_limit --format=csv,noheader 2>$null
        foreach ($line in $lines) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = $line -split ','
            $idx = $parts[0].Trim()
            $name = $parts[1].Trim()
            $drv = $parts[2].Trim()
            $bus = $parts[3].Trim()
            $pld = $parts[4].Trim()
            $cls = Classify-GpuName -GpuName $name
            Write-Host ("  GPU {0}: {1} | 驱动 {2} | PCI {3} | 默认功耗墙 {4}" -f $idx, $name, $drv, $bus, $pld) -ForegroundColor White
            if ($cls.Eligible) {
                $anyEligible = $true
                Write-Host ("         -> [支持] {0}" -f $cls.Note) -ForegroundColor Green
            } else {
                if ($cls.Family -like 'RTX 50*') { $hasBlocked50 = $true }
                Write-Host ("         -> [不适用] {0}" -f $cls.Note) -ForegroundColor Red
            }
        }
    }

    Write-Host ''
    Write-Host '[2/4] 主板引导模式 (UEFI) 检查' -ForegroundColor Yellow
    $fw = $env:firmware_type
    if ($fw -eq 'UEFI') {
        Write-Host '  [正常] 当前系统为 UEFI 引导模式。' -ForegroundColor Green
    } elseif ([string]::IsNullOrWhiteSpace($fw)) {
        Write-Host '  [提示] 未读取到 firmware_type 环境变量，请确认主板已开启 UEFI 并关闭 CSM。' -ForegroundColor Yellow
    } else {
        Write-Host ("  [警告] 检测到引导模式为 {0}，nv-uefi-unlocker 仅支持 UEFI 模式。" -f $fw) -ForegroundColor Red
    }

    Write-Host ''
    Write-Host '[3/4] Secure Boot (安全启动) 检查' -ForegroundColor Yellow
    try {
        $sb = Confirm-SecureBootUEFI
        if ($sb) {
            Write-Host '  [注意] Secure Boot 当前处于开启 (ON) 状态。' -ForegroundColor Yellow
            Write-Host '         使用 U 盘 UEFI 解锁前，二选一：' -ForegroundColor Gray
            Write-Host '         (A) 在 BIOS 中临时关闭 Secure Boot（务必先备份 BitLocker 恢复密钥）；' -ForegroundColor Gray
            Write-Host '         (B) 或使用上游发布的 make-secureboot-cert.ps1 为 BOOTX64.EFI 自签并信任证书。' -ForegroundColor Gray
        } else {
            Write-Host '  [就绪] Secure Boot 当前已关闭 (OFF)，可直接从 FAT32 U 盘一次引导。' -ForegroundColor Green
        }
    } catch {
        Write-Host '  [提示] 无法读取 Secure Boot 状态（可能未以管理员运行或非 UEFI 平台）。' -ForegroundColor DarkYellow
    }

    Write-Host ''
    Write-Host '[4/4] BitLocker 磁盘加密与安全提醒' -ForegroundColor Yellow
    $isAdmin = Test-IsAdmin
    if ($isAdmin) {
        try {
            $bdeOut = & manage-bde -status C: 2>$null | Out-String
            if ($bdeOut -match 'Protection On|保护已打开|已加密|Percentage Encrypted:\s*[1-9]') {
                Write-Host '  [高危提醒] 检测到系统盘 C: 启用了 BitLocker 加密！' -ForegroundColor Red
                Write-Host '             改动 Secure Boot 或 UEFI 引导前，务必先导出/确认 48 位 BitLocker 恢复密钥，' -ForegroundColor Red
                Write-Host '             否则可能触发开机蓝屏恢复锁定！' -ForegroundColor Red
            } else {
                Write-Host '  [正常] 系统盘 C: 未开启 BitLocker 保护。' -ForegroundColor Green
            }
        } catch {
            Write-Host '  [提示] 未能查询 BitLocker 状态，请自行在“控制面板 -> BitLocker”确认。' -ForegroundColor DarkYellow
        }
    } else {
        Write-Host '  [提示] 当前为普通用户权限，跳过 BitLocker 自动检测。改动 BIOS/Secure Boot 前请务必确认是否开启 BitLocker。' -ForegroundColor DarkYellow
    }

    Write-Host ''
    Write-Host '------------------------------------------------------------------------' -ForegroundColor DarkGray
    Write-Host '  [使用边界与防坑须知]' -ForegroundColor Cyan
    Write-Host '  1. 本仓库 RTX 4090 48GB 实测数据采自 Ubuntu 24.04；Windows 端采用上游高星' -ForegroundColor Gray
    Write-Host '     nv-uefi-unlocker（U 盘引导），不刷 VBIOS、不改系统 ESP 分区。' -ForegroundColor Gray
    Write-Host '  2. 打游戏（尤其含内核反作弊游戏，如瓦罗兰特/FACEIT/EAC 等）前：' -ForegroundColor Gray
    Write-Host '     请拔掉解锁 U 盘并执行彻底关机断电，再按原厂状态开机，避免反作弊冲突。' -ForegroundColor Gray
    Write-Host '  3. 解锁后强烈建议配合 windows\rtx_power_sweetspot_win.bat 设定甜点功耗墙。' -ForegroundColor Gray
    Write-Host '------------------------------------------------------------------------' -ForegroundColor DarkGray

    return @{ AnyEligible = $anyEligible; HasBlocked50 = $hasBlocked50 }
}

function Apply-ProxyUrl {
    param([string]$Url, [string]$ProxyPrefix)
    if ([string]::IsNullOrWhiteSpace($ProxyPrefix)) { return $Url }
    $p = $ProxyPrefix.TrimEnd('/')
    return "$p/$Url"
}

function Download-And-Verify {
    param(
        [string]$Url,
        [string]$OutFile,
        [string]$ExpectedSha256,
        [string]$ProxyPrefix = ''
    )
    $finalUrl = Apply-ProxyUrl -Url $Url -ProxyPrefix $ProxyPrefix
    Write-Host ("  正在下载: {0}" -f $finalUrl) -ForegroundColor Cyan
    $headers = @{ 'User-Agent' = 'rtx-sweetspot-kit-win-helper' }
    Invoke-WebRequest -Uri $finalUrl -OutFile $OutFile -Headers $headers -UseBasicParsing -TimeoutSec 120
    $actual = (Get-FileHash -Path $OutFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $expect = $ExpectedSha256.ToLowerInvariant()
    if ($actual -ne $expect) {
        Remove-Item -Path $OutFile -Force -ErrorAction SilentlyContinue
        throw ("SHA-256 校验失败！期望: {0}，实际: {1}。已删除可疑文件。" -f $expect, $actual)
    }
    Write-Host ("  [校验通过] SHA-256 逐字节一致: {0}" -f $actual) -ForegroundColor Green
}

function Get-UpstreamRelease {
    param([switch]$UseLatest)
    if (-not (Test-Path $DownloadDir)) { New-Item -ItemType Directory -Path $DownloadDir | Out-Null }

    $proxy = $env:GH_PROXY
    if ([string]::IsNullOrWhiteSpace($proxy)) {
        Write-Host ''
        Write-Host '  如需通过 GitHub 镜像加速下载，可输入镜像前缀（如 https://gh-proxy.com），' -ForegroundColor Gray
        Write-Host '  直接回车则直连 github.com（无论直连或镜像，均强制执行 SHA-256 校验）：' -ForegroundColor Gray
        $proxy = Read-Host '  镜像前缀 (可留空回车)'
    }

    $tag = $PinnedTag
    $zipName = $PinnedZip
    $zipSha = $PinnedZipSha

    if ($UseLatest) {
        Write-Host '  正在查询上游最新版本...' -ForegroundColor Cyan
        $apiUrl = "https://api.github.com/repos/$UpstreamRepo/releases/latest"
        $rel = Invoke-RestMethod -Uri $apiUrl -Headers @{ 'User-Agent' = 'rtx-sweetspot-kit-win-helper' } -TimeoutSec 20
        $tag = $rel.tag_name
        $zipAsset = $rel.assets | Where-Object { $_.name -match '^nv-uefi-unlocker-.*\.zip$' } | Select-Object -First 1
        $shaAsset = $rel.assets | Where-Object { $_.name -match '^SHA256SUMS' } | Select-Object -First 1
        if (-not $zipAsset -or -not $shaAsset) {
            throw "上游最新版本 $tag 未找到标准 zip 或 SHA256SUMS 资产，请改用内置稳定版本 $PinnedTag。"
        }
        $zipName = $zipAsset.name
        $shaTmp = Join-Path $DownloadDir $shaAsset.name
        $shaUrl = Apply-ProxyUrl -Url $shaAsset.browser_download_url -ProxyPrefix $proxy
        Invoke-WebRequest -Uri $shaUrl -OutFile $shaTmp -Headers @{ 'User-Agent' = 'rtx-sweetspot-kit-win-helper' } -UseBasicParsing -TimeoutSec 30
        $shaLine = Get-Content $shaTmp | Where-Object { $_ -match ([regex]::Escape($zipName) + '$') } | Select-Object -First 1
        if (-not $shaLine) { throw "在 $($shaAsset.name) 中未找到 $zipName 的哈希值。" }
        $zipSha = ($shaLine.Trim() -split '\s+')[0].ToLowerInvariant()
        Write-Host ("  检测到最新版本: {0} ({1})" -f $tag, $zipName) -ForegroundColor Green
    }

    $zipUrl = "https://github.com/$UpstreamRepo/releases/download/$tag/$zipName"
    $zipPath = Join-Path $DownloadDir $zipName

    if (Test-Path $zipPath) {
        $existingHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($existingHash -eq $zipSha.ToLowerInvariant()) {
            Write-Host ("  [缓存命中] 本地已存在通过 SHA-256 校验的 {0}" -f $zipName) -ForegroundColor Green
        } else {
            Download-And-Verify -Url $zipUrl -OutFile $zipPath -ExpectedSha256 $zipSha -ProxyPrefix $proxy
        }
    } else {
        Download-And-Verify -Url $zipUrl -OutFile $zipPath -ExpectedSha256 $zipSha -ProxyPrefix $proxy
    }

    if (Test-Path $WorkDir) {
        Write-Host ("  正在清理旧解压目录: {0}" -f $WorkDir) -ForegroundColor DarkGray
        Remove-Item -Path $WorkDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $WorkDir | Out-Null
    Write-Host ("  正在解压至: {0}" -f $WorkDir) -ForegroundColor Cyan
    Expand-Archive -Path $zipPath -DestinationPath $WorkDir -Force
    Write-Host ("  [完成] 上游 nv-uefi-unlocker ({0}) 已就绪！" -f $tag) -ForegroundColor Green
    Write-Host '  下一步请选择菜单 [3] 启动上游 make-usbroot.ps1 制作 FAT32 解锁 U 盘。' -ForegroundColor Yellow
}

function Find-MakeUsbRoot {
    if (-not (Test-Path $WorkDir)) { return $null }
    return Get-ChildItem -Path $WorkDir -Filter 'make-usbroot.ps1' -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
}

function Invoke-MakeUsbRoot {
    $script = Find-MakeUsbRoot
    if (-not $script) {
        Write-Host '  [提示] 尚未下载上游 nv-uefi-unlocker，请先运行菜单 [2] 下载并校验发布包。' -ForegroundColor Yellow
        return
    }
    Write-Host ''
    Write-Host '  即将启动上游官方脚本 make-usbroot.ps1：' -ForegroundColor Cyan
    Write-Host '  - 会自动识别本机显卡代际，并从官方源下载/校验对应固件生成 usbroot/；' -ForegroundColor Gray
    Write-Host '  - 绝不格式化 U 盘、绝不写入系统 ESP 分区；' -ForegroundColor Gray
    Write-Host '  - 生成完毕后把 usbroot/ 内的文件复制到 FAT32 U 盘根目录即可。' -ForegroundColor Gray
    Write-Host ''
    $confirm = Read-Host '  确认已阅读上述风险并启动制盘脚本？[y/N]'
    if ($confirm -ne 'y' -and $confirm -ne 'Y') { return }

    Push-Location $script.Directory.FullName
    try {
        & powershell -NoProfile -ExecutionPolicy Bypass -File $script.FullName
    } finally {
        Pop-Location
    }
}

function Invoke-SsdiagTool {
    if (-not (Test-Path $DownloadDir)) { New-Item -ItemType Directory -Path $DownloadDir | Out-Null }
    $diagPath = Join-Path $DownloadDir $PinnedDiag

    Write-Host ''
    Write-Host '  [说明] ssdiag 是上游提供的 Windows 状态诊断工具，用于检查是否已解锁。' -ForegroundColor Yellow
    Write-Host '  由于内含未签名硬件读回驱动，部分杀毒软件可能产生误报（见上游 FAQ #av-fp）。' -ForegroundColor DarkYellow
    Write-Host '  本工具仅在你明确确认后才从官方 GitHub Releases 下载并强制校验 SHA-256。' -ForegroundColor Gray

    if (-not (Test-Path $diagPath)) {
        $ans = Read-Host "  是否下载并校验 $PinnedDiag？[y/N]"
        if ($ans -ne 'y' -and $ans -ne 'Y') { return }
        $proxy = $env:GH_PROXY
        if ([string]::IsNullOrWhiteSpace($proxy)) {
            $proxy = Read-Host '  镜像前缀 (直连直接回车)'
        }
        $url = "https://github.com/$UpstreamRepo/releases/download/$PinnedTag/$PinnedDiag"
        Download-And-Verify -Url $url -OutFile $diagPath -ExpectedSha256 $PinnedDiagSha -ProxyPrefix $proxy
    } else {
        $actual = (Get-FileHash -Path $diagPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $PinnedDiagSha) {
            Write-Host '  [警告] 本地 ssdiag 校验不匹配，已跳过运行。请删除后重新下载。' -ForegroundColor Red
            return
        }
    }

    Write-Host ''
    Write-Host '  选择运行模式：' -ForegroundColor Cyan
    Write-Host '    [1] 只读环境体检 (--inventory，免管理员，检查显卡准入/驱动风险)'
    Write-Host '    [2] 完整解锁状态检测（检查当前是否处于 UNLOCKED 状态）'
    $mode = Read-Host '  请选择 [1/2]'
    if ($mode -eq '1') {
        & $diagPath --inventory
    } elseif ($mode -eq '2') {
        & $diagPath
    }
}

if ($CheckOnly) {
    Write-Banner -NoClear
    $null = Run-PreflightCheck
    exit 0
}

while ($true) {
    Write-Banner
    $hasPkg = (Find-MakeUsbRoot) -ne $null
    $pkgState = if ($hasPkg) { '已就绪 (windows\nv-uefi-unlocker)' } else { '未下载' }
    Write-Host ("  上游本地包状态: {0}" -f $pkgState) -ForegroundColor Gray
    Write-Host ("  内置校验版本  : {0} (SHA-256 强制校验)" -f $PinnedTag) -ForegroundColor Gray
    Write-Host '------------------------------------------------------------------------' -ForegroundColor DarkGray
    Write-Host '  [1] 运行只读硬件与安全体检（显卡支持判定 / UEFI / Secure Boot / BitLocker）'
    Write-Host ("  [2] 一键下载并校验上游 nv-uefi-unlocker ({0} 稳定校验版)" -f $PinnedTag)
    Write-Host '  [3] 启动上游 make-usbroot.ps1（生成固件并制作 FAT32 解锁 U 盘）'
    Write-Host '  [4] 下载/运行上游 ssdiag 诊断工具（只读体检或验证解锁状态，可选）'
    Write-Host '  [5] 启动官方功耗墙调节工具 (rtx_power_sweetspot_win.bat)'
    Write-Host '  [6] 检查并下载上游最新 GitHub Release（自动拉取对应 SHA256SUMS 校验）'
    Write-Host '  [7] 在浏览器打开上游官方文档与常见问题 FAQ'
    Write-Host '  [0] 返回 / 退出'
    Write-Host ''
    $choice = Read-Host '请输入编号'

    try {
        switch ($choice) {
            '1' {
                $null = Run-PreflightCheck
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '2' {
                $res = Run-PreflightCheck
                if ($res.HasBlocked50 -and -not $res.AnyEligible) {
                    Write-Host "`n[已拦截] 当前机器仅检测到不支持算力解锁的 RTX 50 系显卡，请使用 [5] 官方功耗墙工具。" -ForegroundColor Red
                } else {
                    Get-UpstreamRelease
                }
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '3' {
                Invoke-MakeUsbRoot
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '4' {
                Invoke-SsdiagTool
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '5' {
                $bat = Join-Path $ScriptDir 'rtx_power_sweetspot_win.bat'
                if (Test-Path $bat) {
                    Start-Process -FilePath $bat
                } else {
                    Write-Host "  [错误] 未找到 $bat" -ForegroundColor Red
                }
            }
            '6' {
                $res = Run-PreflightCheck
                if ($res.HasBlocked50 -and -not $res.AnyEligible) {
                    Write-Host "`n[已拦截] 当前机器仅检测到不支持算力解锁的 RTX 50 系显卡。" -ForegroundColor Red
                } else {
                    Get-UpstreamRelease -UseLatest
                }
                Read-Host "`n按回车返回主菜单" | Out-Null
            }
            '7' {
                Start-Process "https://github.com/$UpstreamRepo/blob/main/docs/faq.md"
            }
            '0' {
                exit 0
            }
        }
    } catch {
        Write-Host ("`n[错误] {0}" -f $_.Exception.Message) -ForegroundColor Red
        Read-Host '按回车返回主菜单' | Out-Null
    }
}
