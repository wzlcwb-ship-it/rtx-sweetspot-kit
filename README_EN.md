# rtx-sweetspot-kit

<p align="center">
  <b><a href="README.md">简体中文</a></b> | <b>English</b>
</p>

**A practical toolkit for NVIDIA GeForce RTX GPUs: official power-limit sweet-spot tuning across RTX 30/40/50 (Linux & Windows), plus safe `fmla32` Tensor Core unlock wrappers for both Linux (Ubuntu/Debian) and Windows (USB pre-driver UEFI).**

### Platform Support Matrix (One-Stop Support for Both Windows & Linux)

| Operating System | Official Power-Limit Tuning (`nvidia-smi -pl`) | `fmla32` Tensor Core Unlock (~2× FP32-Acc) |
| :--- | :--- | :--- |
| **Windows 10 / 11** | **Fully Supported** (`windows/rtx_power_sweetspot_win.bat` — 19 built-in RTX 30/40/50 models, optional startup Task Scheduler, live monitor; no bootloader changes, anti-cheat safe) | **One-Stop Helper Wrapper** (`windows/rtx_unlock_win_helper.bat` / [`windows/README.md`](windows/README.md) — runs read-only GPU/UEFI/Secure Boot/BitLocker preflight, downloads & SHA-256-verifies upstream [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker) to build a FAT32 boot USB; no VBIOS flash, no internal ESP edits, cold power-off restores stock) |
| **Ubuntu / Debian** | **Fully Supported** (`linux/rtx_sweetspot_kit.sh` option `[2]`, optional `systemd` persistence) | **Fully Supported** (`linux/rtx_sweetspot_kit.sh` wraps `JustAResearcher/gpu-unlock-ada`, tiered one-shot safe unlock for RTX 30/40 + optional `[6]` persistent default toggle) |

---

## What It Does & Where the ~2× Compute Gain Applies

### 1. Affected Precision Paths (`fmla32: 1 → 0`)
Consumer Ampere (RTX 30) and Ada Lovelace (RTX 40) GeForce GPUs ship with **FP32-accumulate Tensor Core instruction rates (`fmla32`)** capped at half speed. Using upstream [`JustAResearcher/gpu-unlock-ada`](https://github.com/JustAResearcher/gpu-unlock-ada) (`v1.1.1`) prior to NVIDIA driver initialization restores full-rate execution (~2× raw instruction throughput) on:

| Precision / Math Path | Low-Level Impact | Typical Benefiting Workloads |
| :--- | :--- | :--- |
| **`BF16` × `BF16` → `FP32` accumulate** | ~2× instruction rate (RTX 4090: `~165 → ~331 TFLOPS`) | BF16 video/image diffusion (ComfyUI, MiniMax H3, Wan, Flux), PyTorch BF16 fine-tuning / LoRA |
| **`FP16` × `FP16` → `FP32` accumulate** | ~2× instruction rate (RTX 4090: `~165 → ~331 TFLOPS`) | Mixed-precision training, FP16 diffusion with FP32 accumulation |
| **`TF32` × `TF32` → `FP32` accumulate** | ~2× instruction rate (measured `8192³` GEMM `+59.8%`) | Default PyTorch TF32 matrix math, scientific compute |
| **`FP8` × `FP8` → `FP32` accumulate** | Rate-gated at instruction level (kernel & power-cap dependent) | FP8 mixed-precision workloads using FP32 accumulation |

### 2. Workloads Where Unlock Is **Not** Recommended
- **Gaming (Not recommended)**: Game rendering relies on FP32 shaders, rasterization, and RT Cores rather than `fmla32`, so unlocking provides no FPS gain. Gamers should only use the official power-limit tuning tool if lower temperatures/power are desired.
- **Quantized LLM Inference (Not recommended)**: `llama.cpp` / Ollama running GGUF `Q4 / Q8` models are memory-bandwidth bound during decode and use `INT8 / dp4a / MMQ` integer paths during prefill (measured delta: `0% ~ +5%`).
- **Scalar FP32 / INT8 / INT4 / FP16-accumulate**: Already run at full factory rate.
- **RTX 50 Series (Blackwell)**: Not supported by this unlock method; only official power-limit tuning applies.

---

## Features

1. **Official Power-Limit Tuning (Linux & Windows)**
   - Uses NVIDIA's official `nvidia-smi -pl` interface along the factory V/F curve (no VBIOS flashing, no bootloader edits).
   - Supports temporary runtime limits or optional boot persistence (Linux `systemd` / Windows Task Scheduler) with 1-click removal.
   - Transparent preset provenance:
     - **Hardware-benchmarked**: RTX 4090 (`380W / 390W / 400W`, full raw JSON datasets in [`benchmarks/rtx4090_48g/`](benchmarks/rtx4090_48g/)).
     - **Public review references**: 18 additional desktop RTX GPUs (`5090/5080/5070 Ti`, `4090 D/4080/4070/4060`, `3090/3080/3070/3060`) compiled from published ComputerBase, TechPowerUp, der8auer, and Igor's LAB scaling reviews.
     - **Unlisted GPUs**: Displays hardware `[MinW ~ MaxW]` bounds for manual custom entry without guessed presets.
2. **Ubuntu / Debian Safe `fmla32` Unlock Wrapper**
   - Multi-GPU enumeration and dynamic PCI BDF discovery (`lspci -Dnn`); never hardcodes `0000:01:00.0`.
   - **Tiered admission**: RTX 4090 (`10de:2684`) + 37 desktop RTX 30 (Ampere) PCI IDs in stable list; experimental Ada IDs require explicit `YES` confirmation and append the corresponding opt-in module parameter; RTX 50 GPUs are blocked from unlock.
   - **Clean firmware provenance**: No NVIDIA proprietary binaries are distributed in this repo. Official NVIDIA CDN `.run --extract-only` fallback is included with strict byte-for-byte SHA-256 verification against upstream pins.
   - **One-shot GRUB safety & optional persistent mode**: Initial setup always uses one-shot `grub-reboot` while keeping default stock GRUB entry `0` untouched. After verified active unlock with zero `Xid` errors, menu `[6]` allows toggling persistent default unlock while retaining a 5-second stock rescue boot entry. Menu `[5]` performs full rollback and uninstall.

---

## RTX 4090 48GB Hardware Benchmarks

> **Rig**: Ubuntu 24.04 · Kernel `7.0.0-44-generic` · Modded RTX 4090 48GB (`10de:2684`, `450W` default TGP) · NVIDIA Driver `595.112.07` · `0.5s` BAR0 register sampling (Hotspot `0x2046C`, GDDR6X VRAM `0xE2A8`).

### 1. Stock vs. Unlocked (`450W`)

![Stock vs Unlocked Comparison](assets/stock_vs_unlock_comparison.png)

| Workload | Stock (`450W`) | Unlocked (`450W`) | Delta |
| :--- | :---: | :---: | :---: |
| **PyTorch BF16 (`12288³`, FP32 Acc)** | `171.5 TFLOPS` | **`250.0 TFLOPS`** | `+45.8%` |
| **PyTorch TF32 (`8192³`, FP32 Acc)** | `88.8 TFLOPS` | **`141.9 TFLOPS`** | `+59.8%` |
| **ComfyUI MiniMax H3 5s (BF16, `1344×768`)** | `8m 05s` (`485.0s`) | **`6m 11s`** (`370.8s`) | `+30.8%` (`-1m 54s`) |
| **ComfyUI MiniMax H3 10s (BF16, `1344×768`)** | `23m 16s` (`1,395.9s`) | **`17m 00s`** (`1,020.5s`) | `+36.8%` (`-6m 15s`) |
| **ComfyUI T8 Dual-Ref + 3D Upscaler (BF16, `1376×768`)** | `5m 29s` (`328.7s`) | **`4m 13s`** (`252.6s`) | `+30.1%` (`-1m 16s`) |
| **Qwen4-35B-A3B `UD-Q8_K_XL` (`llama.cpp`, 64K + MTP)** | `107.5 tok/s` / 4-conc `14.86s` | `109.5 tok/s` / 4-conc `14.54s` | `0% ~ +5%` |

Under sustained BF16 video workloads, `SW Power Cap` engagement rises from `32%–55%` (Stock) to `95%–99%` (Unlocked), reducing average core clocks by `263–302 MHz` and capping end-to-end speedup at `+30% ~ +37%`.

### 2. Five-Tier Power-Limit Sweep & Steady-State Thermal Audit (T8 Workflow, `1376×768 · 158f`)

![5-Point Power Sweep Scientific Analysis](assets/power_sweep_scientific_analysis.png)

| Tier | Exec Time | Speedup vs Stock | Steady Power (`t≥120s`) | Exact Energy (`Wh`) | Perf/Watt | Steady Hotspot Mean / P95 | Steady VRAM |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Stock `450W`** | `5m 29s` (`329.4s`) | `1.00×` | `432.9 W` | `38.72 Wh` | `1.00×` | `79.5 / 84.0°C` | `53.9°C` |
| **Unlocked `350W`** | `4m 53s` (`292.7s`) | `+12.6%` | `345.7 W` | `27.59 Wh` (`-28.7%`) | `+40.3%` | `70.2 / 75.0°C` | `53.8°C` |
| **Unlocked `380W`** | `4m 30s` (`270.2s`) | `+21.9%` | `373.9 W` | **`27.37 Wh`** (`-29.3%`) | **`+41.5%`** | `72.7 / 79.0°C` | `53.5°C` |
| **Unlocked `390W`** | `4m 25s` (`264.7s`) | `+24.5%` | `383.6 W` | `27.45 Wh` (`-29.1%`) | `+41.1%` | `74.0 / 80.0°C` | `53.7°C` |
| **Unlocked `400W`** | `4m 20s` (`260.2s`) | **`+26.6%`** | `393.2 W` | `27.85 Wh` (`-28.1%`) | `+39.0%` | `75.5 / 81.0°C` | `54.7°C` |
| **Unlocked `450W`** | `4m 13s` (`253.1s`) | `+30.2%` | `434.9 W` | `29.72 Wh` (`-23.2%`) | `+30.3%` | `80.9 / 86.0°C` | `57.8°C` |

- Steady-state Hotspot P95 scales linearly with steady power ($R^2 = 0.997$, `+1.22°C / 10W`).
- Moving from `400W → 450W` adds `+41.7W` and `+5.4°C` steady-state hotspot for only `7.2s` saved (marginal efficiency drops from `0.46 s/W` to `0.17 s/W`).
- Recommended tiers: **`380W`** (lowest energy per job / 24/7 operation), **`390W`** (balanced middle point), **`400W`** (highest efficiency-to-speed ratio, zero impact on local quantized LLMs which draw `230–300W`).

---

## Quick Start

### Ubuntu / Debian
```bash
git clone https://github.com/wzlcwb-ship-it/rtx-sweetspot-kit.git
cd rtx-sweetspot-kit
chmod +x linux/rtx_sweetspot_kit.sh
bash linux/rtx_sweetspot_kit.sh
```
Read-only CLI flags: `bash linux/rtx_sweetspot_kit.sh --check` (preflight) | `bash linux/rtx_sweetspot_kit.sh --verify` (unlock verification).

### Windows 10 / 11 (Power-Limit Tuning + One-Stop USB UEFI Unlock Helper)
1. **Power-limit tuning only (RTX 30/40/50, anti-cheat safe)**:
   - Download or clone the repo, then right-click **`windows\rtx_power_sweetspot_win.bat` → Run as Administrator**.
2. **Windows `fmla32` Tensor Core unlock (GTX 16 / RTX 20 / 30 / 40, FAT32 USB UEFI boot)**:
   - Run **`windows\rtx_unlock_win_helper.bat`** (or choose option `[6]` inside `rtx_power_sweetspot_win.bat`): `[1]` read-only GPU/UEFI/Secure Boot/BitLocker preflight → `[2]` download & SHA-256-verify upstream [`nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker) (`v2.2.1`) → `[3]` run upstream `make-usbroot.ps1` to prepare a FAT32 USB stick → boot once from USB → `[5]` apply sweet-spot power limit.
   - See [`windows/README.md`](windows/README.md) for full instructions, BitLocker recovery-key reminders, Secure Boot options, and kernel anti-cheat isolation notes.

---

## Risk Assessment & Why Pairing Unlock with Power Limiting Matters

1. **Sustained Power-Wall Saturation After Unlock**:
   - Once `fmla32` is unlocked, sustained BF16 workloads raise `SW Power Cap` engagement from `32%–55%` to `95%–99%`, holding the VRM and 12VHPWR connector near continuous peak current.
   - Pushing from `400W → 450W` consumes `+41.7W`, raises steady-state hotspot by `+5.4°C` and VRAM by `+3.1°C`, yet saves only `7.2s` (`2.7%`), representing a sharp drop in marginal efficiency.
2. **Hardware Reliability & Peer-Reviewed HPC / Industry Evidence**:
   - Connector and VRM resistive heating scales with current squared ($I^2 R$). Capping `450W → 380–400W` cuts input current by `~12%–16%`, reducing connector/VRM dissipation by `~22%–29%` while keeping the GPU on lower factory-validated V/F points (via official `nvidia-smi -pl`, avoiding manual undervolting instability).
   - **Recent Peer-Reviewed & Industry References (2024–2026)**:
     - **NHR@FAU (2026)**: [*The Illusion of Power Capping in LLM Decode* (`arXiv:2605.11999`)](https://arxiv.org/abs/2605.11999) — Shows that autoregressive LLM decode is memory-bandwidth bound and draws well below TDP, so moderate power caps do not throttle decode throughput (aligning with our `Qwen4-35B Q8` control run at `380W–400W`), while compute-dense workloads (BF16 diffusion/training) benefit directly from power-limit tuning.
     - **Microsoft Azure Research & UIUC (ASPLOS '25)**: [*TAPAS: Thermal- and Power-Aware Scheduling for LLM Inference in Cloud Platforms* (`arXiv:2501.02600`)](https://arxiv.org/abs/2501.02600) — Production cloud framework coordinating thermal and power limits to prevent throttling and lower TCO (building on Microsoft's ASPLOS '24 POLCA power-management work).
     - **GPU Sub-Component Resilience Study (2025)**: [`arXiv:2503.11901`](https://arxiv.org/abs/2503.11901) — Multi-year empirical study across modern NVIDIA accelerators (A40/A100/H100) identifying GPU core logic and the GSP subsystem as primary node-drop points, reinforcing strict thermal headroom and `0 Xid` verification during sustained workloads.
     - **MIT SuperCloud (2024)**: [*Sustainable Supercomputing for AI: GPU Power Capping at HPC Scale* (`arXiv:2402.18593`)](https://arxiv.org/abs/2402.18593) — HPC-scale evidence that official GPU power capping lowers average GPU temperatures by **`2.7°C – 5.0°C`** with minimal job slowdown, supporting longer hardware lifespan.
     - **Meta Production Cluster Telemetry (2024)**: [`arXiv:2410.21680`](https://arxiv.org/abs/2410.21680) (24,000 A100 GPUs, 150M GPU-hours), alongside consumer power-scaling reviews ([Puget Systems Labs](https://www.pugetsystems.com/labs/articles/debunking-the-power-hungry-myth-how-the-rtx-4090-balances-power-and-performance/), ComputerBase, der8auer).
3. **Important Risk Boundaries**:
   - **Physical cable hygiene still comes first**: Lowering power limits widens thermal margins, but **cannot prevent melting caused by loose seating, sharp bends, or faulty 12VHPWR / 12V-2x6 adapters**.
   - **OS/kernel maintenance**: The Linux `fmla32` unlock relies on an early initramfs kernel module and pinned firmware assets. Unattended Ubuntu kernel or NVIDIA driver upgrades can break matching. Validate with one-shot boot first; if enabling persistent unlock (`[6]`), pin your kernel/driver (`apt-mark hold`) or re-run `[3]` after kernel updates, and always retain the stock GRUB rescue entry.

---

## Operational Notes

1. Use full cold power-off (`sudo poweroff` + 15–30s wait) for initial unlock and rollback rather than warm `reboot`.
2. Do not run `rmmod gpu_unlock` or reinstall NVIDIA drivers while unlocked.
3. When persistent unlock (`[6]`) is enabled, re-run `[3]` after Ubuntu kernel updates (or pin the kernel via `apt-mark hold`).
4. Lowering power limits reduces connector thermal load ($I^2R$), but does not replace fully seated 12VHPWR / 12V-2x6 power cables.
5. Use Linux menu `[5]` anytime for complete cleanup and GRUB restoration.

---

## Community Benchmarks

Only the RTX 4090 48GB results are first-hand bench measurements; presets for the other 18 desktop GPUs are compiled from public reviews. Contributions from other GPU owners are welcome:
- **Issue Form**: Open **`Issues` → `New Issue` → `Submit GPU Benchmark Data`**.
- **Pull Request**: See [`community_benchmarks/README.md`](community_benchmarks/README.md).

---

## License & Credits

- Licensed under the **MIT License**.
- Linux `fmla32` unlock wraps upstream [`JustAResearcher/gpu-unlock-ada`](https://github.com/JustAResearcher/gpu-unlock-ada) (`GPL-2.0`) and [`Zagitta/gpu-unlock`](https://github.com/Zagitta/gpu-unlock).
- Windows USB pre-driver UEFI unlock helper wraps upstream [`physicsdolphin/nv-uefi-unlocker`](https://github.com/physicsdolphin/nv-uefi-unlocker) (`GPL-2.0-only`); no upstream binaries or proprietary NVIDIA firmware are distributed in this repo—official release assets are downloaded at runtime and strictly verified by SHA-256.
- Raw datasets: [`benchmarks/rtx4090_48g/`](benchmarks/rtx4090_48g/).
