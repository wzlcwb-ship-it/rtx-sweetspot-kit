# Windows 使用指南 / Windows Guide

本目录为 Windows 10 / 11 用户提供两套互补工具，无需再去别处翻找：

| 工具文件 | 功能 | 适用显卡 | 安全性与边界 |
| :--- | :--- | :--- | :--- |
| **`rtx_power_sweetspot_win.bat`** | **官方功耗墙甜点调节**（`nvidia-smi -pl` + 开机计划任务 + 实时监控） | 全系 **RTX 30 / 40 / 50** | 100% 官方接口、不刷 BIOS、不改引导、**完全不影响游戏反作弊** |
| **`rtx_unlock_win_helper.bat`**<br>（调用 `win_unlock_helper.ps1`） | **Windows 预驱动算力解锁助手**：只读安全体检 + 一键拉取并 SHA-256 校验上游 [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker)（`GPL-2.0-only`）+ 启动 U 盘制作脚本 | **GTX 16 / RTX 20 / 30 / 40**<br>（RTX 50 不支持，脚本自动拦截） | 经由独立 FAT32 U 盘 UEFI 引导生效，**不刷 VBIOS、不改系统 ESP、断电拔 U 盘即还原** |

---

## 一、如果你只想“降功耗、降温、护卡”（推荐所有玩家与游戏用户）

1. 右键 **`rtx_power_sweetspot_win.bat` → 以管理员身份运行**。
2. 工具自动识别显卡型号与允许功耗范围 `[MinW ~ MaxW]`：
   - **RTX 4090**：内置本机实测甜点档位（`380W / 390W / 400W`）；
   - **其余 18 款桌面 RTX 30/40/50**：内置公开实测参考档位；
   - **其他型号**：按 `[9]` 手动输入目标瓦数。
3. 可按需选择是否创建开机自动应用计划任务（随时按 `[8]` 一键删除）。

---

## 二、如果你想在 Windows 上体验“算力解锁 + 甜点功耗墙”

> **说明与风险边界（操作前必读）**：
> - 本仓库中的 RTX 4090 48GB 完整压测数据采自 **Ubuntu 24.04**；Windows 端算力解锁封装了社区高星开源方案 [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker)（`v2.2.1`，`GPL-2.0-only`），本仓库**不内置任何闭源驱动或未签名可执行文件**，运行时直接从上游官方 GitHub Releases 下载并强制执行 **SHA-256 逐字节校验**。
> - **BitLocker 提醒**：若系统盘启用了 BitLocker，**修改 Secure Boot 或 UEFI 启动项前务必先备份 48 位恢复密钥**。
> - **Secure Boot**：UEFI U 盘引导需关闭 Secure Boot，或按上游文档使用 `make-secureboot-cert.ps1` 自签并信任证书。
> - **内核反作弊游戏**：打含内核反作弊游戏（如 Valorant / FACEIT / EAC 等）前，**请拔掉解锁 U 盘并彻底关机断电**，恢复原厂状态后再开机。

### 四步上手流程

1. **双击运行 `rtx_unlock_win_helper.bat`**（或在 `rtx_power_sweetspot_win.bat` 菜单中输入 `6`）。
2. **先选 `[1]` 运行只读体检**：自动检测显卡是否在支持范围内、是否为 UEFI 引导、Secure Boot 与 BitLocker 状态。
3. **选 `[2]` 下载并校验上游 `nv-uefi-unlocker`（支持自定义 GitHub 镜像前缀，仍强制校验 SHA-256）**，完成后选 **`[3]` 启动上游 `make-usbroot.ps1`**：
   - 准备一个 **FAT32 格式空 U 盘**（先备份 U 盘原数据）；
   - 上游脚本自动识别显卡代际、本地拉取校验所需固件并生成 `usbroot/`（可一键复制到 U 盘，绝不写系统 ESP 分区）。
4. **从主板一次性启动菜单选择该 U 盘引导**：
   - 在版本屏按 **空格 / 回车**执行解锁（30 秒不操作自动放弃并正常进 Windows）；
   - 自动链回 Windows 后，可选菜单 `[4]` 运行上游 `ssdiag` 核验解锁状态，并立刻通过 **`[5]` 启动 `rtx_power_sweetspot_win.bat`** 设定甜点功耗墙（如 RTX 4090 推荐 `380W–400W`），避免长期顶着满功耗硬烤。

### 还原到 100% 原厂状态
- 拔掉 U 盘 → **彻底关机断电（非休眠/热重启）** → 正常开机即完全恢复原厂半速状态。

---

## English Summary

This folder provides a unified Windows 10/11 experience:

1. **`rtx_power_sweetspot_win.bat`** (MIT): Official `nvidia-smi -pl` power-limit tuning for RTX 30/40/50 with optional Task Scheduler persistence and live telemetry. Zero BIOS/EFI edits; safe for anti-cheat games.
2. **`rtx_unlock_win_helper.bat` / `win_unlock_helper.ps1`** (MIT wrapper):
   - Runs a read-only preflight check (GPU eligibility, UEFI mode, Secure Boot, BitLocker status; automatically blocks unsupported RTX 50 GPUs).
   - Downloads and SHA-256-verifies official releases of upstream [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker) (`GPL-2.0-only`, USB pre-driver UEFI unlocker for GTX 16 / RTX 20 / 30 / 40; no VBIOS flash, no internal Windows ESP modification).
   - Launches upstream `make-usbroot.ps1` to prepare a FAT32 bootable USB, optionally downloads/verifies `ssdiag`, and pairs directly with `rtx_power_sweetspot_win.bat` to cap steady-state power after unlocking.
   - **Safety**: Back up your 48-digit BitLocker recovery key before toggling Secure Boot; unplug the USB and perform a full cold power-off before launching kernel anti-cheat games.

### Upstream Credits & FAQ
- Upstream Windows UEFI unlocker: [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker) (`GPL-2.0-only`)
- Upstream FAQ & Troubleshooting: [`docs/faq.md`](https://github.com/physicsdolphin/nv-uefi-unlocker/blob/main/docs/faq.md) · [`docs/compatibility.md`](https://github.com/physicsdolphin/nv-uefi-unlocker/blob/main/docs/compatibility.md)
