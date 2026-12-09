# rtx-sweetspot-kit

<p align="center">
  <b>简体中文</b> | <b><a href="README_EN.md">English</a></b>
</p>

**面向 NVIDIA GeForce RTX 显卡的实用工具集：提供全系 RTX 30/40/50 官方功耗墙甜点调节（Linux / Windows），以及 Linux（Ubuntu/Debian）与 Windows（USB UEFI 预驱动）双端 `fmla32` 张量算力安全解锁封装。**

### 平台支持速查（Windows 与 Linux 均可一站式使用）

| 操作系统 | 官方功耗墙甜点调节 (`nvidia-smi -pl`) | `fmla32` 张量算力解锁（FP32 累加 ~2×） |
| :--- | :--- | :--- |
| **Windows 10 / 11** | **完整支持**（直接运行 `windows/rtx_power_sweetspot_win.bat`，内置 19 款 RTX 30/40/50，支持开机计划任务与实时监控；不改引导、不影响反作弊） | **一站式助手封装**（运行 `windows/rtx_unlock_win_helper.bat` 或详见 [`windows/README.md`](windows/README.md)：自动体检显卡/UEFI/Secure Boot/BitLocker，一键下载并 SHA-256 校验上游 [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker) 制作 FAT32 启动 U 盘；不刷 VBIOS、不改系统 ESP、拔 U 盘断电即还原） |
| **Ubuntu / Debian** | **完整支持**（`linux/rtx_sweetspot_kit.sh` 菜单 `[2]`，支持 systemd 开机自启） | **完整支持**（`linux/rtx_sweetspot_kit.sh` 封装 `JustAResearcher/gpu-unlock-ada`，RTX 30/40 分级单次安全解锁 + 可选 `[6]` 常驻切换） |

---

## 核心能力与适用范围

### 1. 解锁的“2× 算力”具体生效在哪里？
消费级 Ampere（RTX 30）与 Ada Lovelace（RTX 40）显卡出厂将 Tensor Core 的 **FP32 累加指令速率（`fmla32`）** 限制为半速。通过上游 [`JustAResearcher/gpu-unlock-ada`](https://github.com/JustAResearcher/gpu-unlock-ada)（`v1.1.1`）在驱动加载前切换为全速（`fmla32: 1 → 0`），以下精度路径的底层指令吞吐可提升至约 **2×**：

| 计算精度 / 指令路径 | 解锁后底层变化 | 典型适用场景 |
| :--- | :--- | :--- |
| **`BF16` 输入 + `FP32` 累加** | 理论指令速率 ~2×（RTX 4090 `~165 → ~331 TFLOPS`） | BF16 视频/图像扩散模型（ComfyUI、MiniMax H3、Wan、Flux）、PyTorch BF16 训练与 LoRA 微调 |
| **`FP16` 输入 + `FP32` 累加** | 理论指令速率 ~2×（RTX 4090 `~165 → ~331 TFLOPS`） | 混合精度训练、FP16 扩散推理（FP32 累加） |
| **`TF32` 输入 + `FP32` 累加** | 理论指令速率 ~2×（实测 `8192³` GEMM `+59.8%`） | PyTorch 默认 TF32 矩阵计算、科学计算 |
| **`FP8` 输入 + `FP32` 累加** | 指令级受控（实际收益取决于算子与功耗墙） | FP8 混合精度训练/推理（FP32 累加路径） |

### 2. 哪些场景**不推荐**解锁？
- **游戏场景（不推荐解锁）**：游戏渲染主要依赖 FP32 着色器、光栅化与 RT Core，不走 `fmla32` 路径，解锁对游戏帧率无提升。游戏用户仅需按需使用本工具的**官方功耗墙调节**功能以降低温度与整卡功耗。
- **低比特量化大模型推理（不推荐解锁）**：`llama.cpp` / Ollama 运行 GGUF `Q4 / Q8` 量化模型时，Decode 阶段受显存带宽限制，Prefill 阶段主要走 `INT8 / dp4a / MMQ` 整数路径，实测提速约 `0% ~ +5%`。
- **标量 FP32 / INT8 / INT4 / FP16-FP16 累加**：出厂即为全速，解锁无变化。
- **RTX 50 系（Blackwell）**：当前架构不支持此解锁方式，工具仅开放官方功耗墙调节。

---

## 功能清单

1. **官方功耗墙甜点调节（Linux & Windows）**
   - 调用 NVIDIA 官方 `nvidia-smi -pl`，遵循原厂 V/F 电压-频率曲线，不刷写 VBIOS、不改动系统引导。
   - 支持临时生效（重启自动恢复）或配置开机自启（Linux `systemd` / Windows 计划任务），可随时一键移除。
   - 预设数据严格区分来源：
     - **本机实测数据**：RTX 4090（`380W / 390W / 400W` 三档精确对比数据，原始 JSON 见 [`benchmarks/rtx4090_48g/`](benchmarks/rtx4090_48g/)）。
     - **公开评测参考**：其余 18 款主流桌面 RTX 型号（RTX 5090/5080/5070 Ti、4090 D/4080/4070/4060、3090/3080/3070/3060）整理自 ComputerBase、TechPowerUp、der8auer、Igor's LAB 公开测试。
     - **未收录型号**：不预设经验值，直接读取硬件官方 `[MinW ~ MaxW]` 范围供手动输入。
2. **Ubuntu / Debian `fmla32` 安全解锁封装**
   - 自动枚举多卡并探测真实 PCI 地址（`lspci -Dnn`）与设备 ID，不硬编码 `0000:01:00.0`。
   - **分级放行**：RTX 4090 (`10de:2684`) 与 37 个 RTX 30 系桌面设备 ID 为稳定支持；其他 RTX 40 实验型号需手动输入 `YES` 确认后自动附加对应内核参数；RTX 50 系自动拦截解锁。
   - **固件提取与校验**：仓库不包含任何 NVIDIA 闭源二进制文件；运行时自动拉取上游源码，并提供官方 NVIDIA CDN `.run --extract-only` 提取回退，与上游 SHA-256 逐字节比对。
   - **安全启动与回滚**：首次部署强制使用 GRUB 单次启动（`grub-reboot`），默认原厂启动项 `0` 保持不变；验真零 `Xid` 报错后，可通过菜单 `[6]` 切换为默认解锁启动（同时保留 5 秒原厂菜单项），菜单 `[5]` 支持一键卸载还原。

---

## RTX 4090 48GB 实测数据摘要

> **测试环境**：Ubuntu 24.04 · Kernel `7.0.0-44-generic` · RTX 4090 48GB (`10de:2684`, 默认功耗墙 `450W`) · NVIDIA Driver `595.112.07` · `0.5s` BAR0 寄存器采样（热点 `0x2046C`、GDDR6X 显存 `0xE2A8`）。

### 1. 解锁前后对比（默认 `450W`）

![Stock vs Unlocked Comparison](assets/stock_vs_unlock_comparison.png)

| 测试项 | 未解锁 Stock (`450W`) | 解锁 Unlocked (`450W`) | 变化 |
| :--- | :---: | :---: | :---: |
| **PyTorch BF16 (`12288³`, FP32 累加)** | `171.5 TFLOPS` | **`250.0 TFLOPS`** | `+45.8%` |
| **PyTorch TF32 (`8192³`, FP32 累加)** | `88.8 TFLOPS` | **`141.9 TFLOPS`** | `+59.8%` |
| **ComfyUI MiniMax H3 5s (BF16, `1344×768`)** | `8分05秒` (`485.0s`) | **`6分11秒`** (`370.8s`) | `+30.8%` (`-1分54秒`) |
| **ComfyUI MiniMax H3 10s (BF16, `1344×768`)** | `23分16秒` (`1,395.9s`) | **`17分00秒`** (`1,020.5s`) | `+36.8%` (`-6分15秒`) |
| **ComfyUI T8 双参考+超分 (BF16, `1376×768`)** | `5分29秒` (`328.7s`) | **`4分13秒`** (`252.6s`) | `+30.1%` (`-1分16秒`) |
| **Qwen4-35B-A3B `UD-Q8_K_XL` (`llama.cpp`, 64K + MTP)** | `107.5 tok/s` / 4路 `14.86s` | `109.5 tok/s` / 4路 `14.54s` | `0% ~ +5%` |

解锁后在 BF16 重负载下，`SW Power Cap` 触发比例由 `32%–55%` 上升至 `95%–99%`，受 450W 功耗墙限制核心频率回落约 `263–302 MHz`，因此端到端视频生成提速落在 `+30% ~ +37%`。

### 2. 五档功耗扫频与热稳态回归（T8 工作流 `1376×768 · 158f`）

![5-Point Power Sweep Scientific Analysis](assets/power_sweep_scientific_analysis.png)

| 功耗档位 | 执行耗时 | 相对原厂提速 | 稳态功耗 (`t≥120s`) | 精确耗电 (`Wh`) | 能效比 | 稳态热点均 / P95 | 稳态显存 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **原厂 Stock `450W`** | `5分29秒` (`329.4s`) | 基准 | `432.9 W` | `38.72 Wh` | 基准 | `79.5 / 84.0°C` | `53.9°C` |
| **解锁 `350W`** | `4分53秒` (`292.7s`) | `+12.6%` | `345.7 W` | `27.59 Wh` (`-28.7%`) | `+40.3%` | `70.2 / 75.0°C` | `53.8°C` |
| **解锁 `380W`** | `4分30秒` (`270.2s`) | `+21.9%` | `373.9 W` | **`27.37 Wh`** (`-29.3%`) | **`+41.5%`** | `72.7 / 79.0°C` | `53.5°C` |
| **解锁 `390W`** | `4分25秒` (`264.7s`) | `+24.5%` | `383.6 W` | `27.45 Wh` (`-29.1%`) | `+41.1%` | `74.0 / 80.0°C` | `53.7°C` |
| **解锁 `400W`** | `4分20秒` (`260.2s`) | **`+26.6%`** | `393.2 W` | `27.85 Wh` (`-28.1%`) | `+39.0%` | `75.5 / 81.0°C` | `54.7°C` |
| **解锁 `450W`** | `4分13秒` (`253.1s`) | `+30.2%` | `434.9 W` | `29.72 Wh` (`-23.2%`) | `+30.3%` | `80.9 / 86.0°C` | `57.8°C` |

- 热稳态热点 P95 与稳态功耗呈线性关系（$R^2 = 0.997$，斜率 `+1.22°C / 10W`）；`400W → 450W` 区间额外增加 `41.7W` 功耗、稳态热点升高 `5.4°C`，耗时仅减少 `7.2s`（边际省时效率由 `0.46 s/W` 降至 `0.17 s/W`）。
- 推荐区间：**`380W`（最低单位任务能耗与低温长跑）**、**`390W`（温度与速度折中）**、**`400W`（兼顾高吞吐与明显降温，且对本地量化大模型无性能影响）**。

---

## 快速使用

### Ubuntu / Debian
```bash
git clone https://github.com/wzlcwb-ship-it/rtx-sweetspot-kit.git
cd rtx-sweetspot-kit
chmod +x linux/rtx_sweetspot_kit.sh
bash linux/rtx_sweetspot_kit.sh
```
只读诊断命令：`bash linux/rtx_sweetspot_kit.sh --check`（硬件体检）｜ `bash linux/rtx_sweetspot_kit.sh --verify`（解锁状态核验）。

### Windows 10 / 11（功耗墙调节 + 算力解锁一站式入口）
1. **仅需降功耗 / 降温 / 护卡（全系 RTX 30/40/50，游戏反作弊安全）**：
   - 下载仓库并右键以**管理员身份运行** `windows\rtx_power_sweetspot_win.bat`，选择预设档位或自定义瓦数即可。
2. **需要 Windows 算力解锁（GTX 16 / RTX 20 / 30 / 40，U 盘 UEFI 引导）**：
   - 双击运行 `windows\rtx_unlock_win_helper.bat`（或在功耗工具菜单中选 `[6]`），按菜单依次完成：**`[1]` 只读硬件/Secure Boot/BitLocker 体检 → `[2]` 一键下载并 SHA-256 校验上游 [`nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker) (`v2.2.1`) → `[3]` 启动上游 `make-usbroot.ps1` 制作 FAT32 启动 U 盘 → 重启从 U 盘引导解锁 → `[5]` 搭配甜点功耗墙**。
   - 完整步骤与 BitLocker / Secure Boot / 反作弊安全须知见 [`windows/README.md`](windows/README.md)。

---

## 风险评估与「解锁 + 降功耗墙」长期运行结论

1. **为什么解锁后建议配合功耗墙（如 RTX 4090 选 `380W–400W`）**：
   - 解锁后在 BF16 重负载下，`SW Power Cap` 触发比例由 `32%–55%` 上升至 `95%–99%`，供电模组与 12VHPWR 接口进入持续满电流状态。
   - 实测显示，`400W → 450W` 区间额外增加 `41.7W` 功耗、稳态热点升高 `5.4°C`、显存升高 `3.1°C`，耗时仅缩短 `7.2s`（`2.7%`），边际效率显著衰减。
2. **关于硬件可靠性与超算/集群研究依据**：
   - 供电接口与 VRM 导通发热与电流平方（$I^2 R$）成正比。将功耗上限由 `450W` 降至 `380W–400W`（电流降约 `12%–16%`），可降低接口与供电模组热负荷约 `22%–29%`，并使核心回落至较低电压与温度区间；且 `nvidia-smi -pl` 严格沿用原厂 V/F 曲线，不引入手动降压的欠压不稳定风险。
   - **2024–2026 顶会与集群实证参考**：
     - **NHR@FAU（2026）**：[*The Illusion of Power Capping in LLM Decode* (`arXiv:2605.11999`)](https://arxiv.org/abs/2605.11999) — 实证 LLM 自回归 Decode 阶段受显存带宽限制、自然功耗远低于 TDP，静态功耗墙几乎不影响 Decode 吞吐（与本仓库 `Qwen4-35B Q8` 在 `380W–400W` 下零掉速实测一致），功耗上限主要作用于高算力密度负载（如 BF16 扩散/训练）。
     - **Microsoft Azure Research & UIUC（ASPLOS '25）**：[*TAPAS: Thermal- and Power-Aware Scheduling for LLM Inference in Cloud Platforms* (`arXiv:2501.02600`)](https://arxiv.org/abs/2501.02600) — 云端 AI 集群通过热感知与功耗协同控制抑制局部温升与热降频、降低 TCO（延续微软 ASPLOS '24 POLCA 功耗超配框架）。
     - **现代 NVIDIA GPU 硬件韧性研究（2025）**：[`arXiv:2503.11901`](https://arxiv.org/abs/2503.11901) — 多年多架构（A40/A100/H100）表征指出 GPU 核心逻辑与 GSP 子系统是节点故障的关键脆弱点；亦印证固件交互与高负载长跑中严控热点温度与校验 `0 Xid` 的必要性。
     - **MIT SuperCloud（2024）**：[*Sustainable Supercomputing for AI: GPU Power Capping at HPC Scale* (`arXiv:2402.18593`)](https://arxiv.org/abs/2402.18593) — 超算规模实证官方 GPU Power Capping 可降低平均运行温度 **`2.7°C ~ 5.0°C`**、显著省电且对作业性能影响极小，有助于延长硬件寿命。
     - **Meta 大规模集群可靠性研究（2024）**：[`arXiv:2410.21680`](https://arxiv.org/abs/2410.21680)（24,000 张 A100、1.5 亿卡时生产数据）与消费级工作站实测（[Puget Systems Labs](https://www.pugetsystems.com/labs/articles/debunking-the-power-hungry-myth-how-the-rtx-4090-balances-power-and-performance/)、ComputerBase、der8auer），均说明在大规模/长期 AI 负载中控制硬件热与供电余量的工程价值。
3. **客观风险边界（不可忽视）**：
   - **物理接线优先于软件限流**：降低功耗墙能扩大安全余量，但**不能替代物理接线规范**——12VHPWR / 12V-2x6 插头虚接、弯折过死或劣质转接线仍可能因局部接触电阻导致过热。
   - **内核/驱动维护风险**：`fmla32` 解锁依赖 initramfs 早期内核模块与特定版本固件交互，Ubuntu 自动升级内核或驱动时可能导致不匹配。建议先用默认单次启动验真；若启用菜单 `[6]` 常驻解锁，请做好内核版本固定（`apt-mark hold`）或升级后重新更新启动项，并始终保留 5 秒 GRUB 原厂启动退路。

---

## 使用注意事项

1. 首次解锁与卸载还原均须执行 `sudo poweroff` 并断电静置 **15–30 秒** 后冷启动，勿依赖热重启 `reboot` 进行首次状态切换。
2. 运行期间请勿执行 `rmmod gpu_unlock` 或覆盖重装 NVIDIA 驱动。
3. 若通过菜单 `[6]` 启用常驻解锁，在 Ubuntu 升级新版本内核后需重新运行 `[3]` 更新对应启动项（或使用 `apt-mark hold` 固定内核版本）。
4. 降低功耗上限可减少供电接口发热，但仍需确保 12VHPWR / 12V-2x6 插头完全插紧、无过度弯折。
5. 随时可通过 Linux 菜单 `[5]` 一键卸载并恢复原始 GRUB 配置。

---

## 社区实测数据提交

除 RTX 4090 48GB 为本机实测外，其余 18 款桌面卡预设均整理自公开硬件评测。欢迎其他型号机主在实测后提交结果以补充与校验数据库：
- **表单提交**：点击仓库顶部 **`Issues` → `New Issue` → `提交显卡实测数据`**。
- **PR 提交**：参考 [`community_benchmarks/README.md`](community_benchmarks/README.md)。

---

## 许可协议与致谢

- 本仓库脚本、文档与测试数据采用 **MIT License**。
- Linux `fmla32` 解锁封装上游开源项目 [`JustAResearcher/gpu-unlock-ada`](https://github.com/JustAResearcher/gpu-unlock-ada)（GPL-2.0）及 [`Zagitta/gpu-unlock`](https://github.com/Zagitta/gpu-unlock)。
- Windows UEFI 预驱动算力解锁助手封装上游开源项目 [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker)（`GPL-2.0-only`）；本仓库不分发上游二进制或闭源固件，仅在运行时从官方 GitHub Releases 拉取并执行 SHA-256 校验。
- 原始测试数据：[`benchmarks/rtx4090_48g/`](benchmarks/rtx4090_48g/) · 详细说明：[`docs/rtx4090_48g_benchmark_notes.md`](docs/rtx4090_48g_benchmark_notes.md)。
