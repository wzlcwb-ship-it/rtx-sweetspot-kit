# rtx-sweetspot-kit

<p align="center">
  <b><a href="README.md">简体中文</a></b> | <b>English</b>
</p>

> **Universal NVIDIA RTX (30 / 40 / 50 Series) Power-Limit Sweet-Spot Toolkit + Ubuntu RTX 30 / 40 Safe One-Shot Tensor Core Unlock (`fmla32`)**  
> Open-sourced by **Zhuolun AI Lab (卓伦的AI折腾记)** under MIT License.  
> **Community benchmark submissions via GitHub Issues / PRs are warmly welcomed!**

> ### ⚠️ Strict 3-Tier Data Provenance Notice
> - 🟢 **RTX 4090 (`380W / 390W / 400W`)**: **Measured first-hand on hardware** (Modded RTX 4090 48GB, `0.5s` BAR0 physical register telemetry for Hotspot & GDDR6X VRAM, 17-minute continuous thermal soak, and OLS thermal linearity audit at $R^2 = 0.9970$). Full raw JSON datasets are published under [`benchmarks/rtx4090_48g/`](benchmarks/rtx4090_48g/).
> - ⚪ **18 Additional Mainstream Desktop RTX GPUs (`5090/5080/5070 Ti`, `4090D/4080/4070/4060`, `3090/3080/3070/3060`)**: **Collected public reference presets** compiled from authoritative hardware outlets (*der8auer*, *ComputerBase*, *TechPowerUp*, *Igor's LAB*) with explicit source labels inside the scripts (not tested on our own bench).
> - 🔵 **Community Crowdsourced Benchmarks**: Run this toolkit on your own GPU and click **`Issues` → `New Issue` → `📊 Community Benchmark Submission`** (or open a PR to [`community_benchmarks/`](community_benchmarks/README.md)) to help replace collected references with real community measurements!

---

## 1. Key Features

### A. Official Power-Limit Sweet-Spot Switcher (Linux & Windows · 19 RTX GPUs Built-In)
- **Zero VBIOS flashing, zero manual undervolting instability, zero anti-cheat risk**: 100% backed by NVIDIA's official `nvidia-smi -pl` API following the factory-validated V/F curve.
- **RTX 4090 Verified 3-Tier Sweet-Spot Menu (`380W / 390W / 400W`)** with exact measured deltas (speedup, energy savings, steady-state Hotspot P95, VRAM temp, and inter-tier diffs) + 1-click restore to `450W`.
- **18 Other Popular Desktop RTX 30 / 40 / 50 Cards**: Auto-detected with sourced presets clamped dynamically to each card's official `[MinW ~ MaxW]` envelope. Unlisted GPUs never guess — they cleanly prompt for custom wattage input.
- **Optional Persistence**: One-click `systemd` service (Linux) or `SYSTEM` Task Scheduler entry (Windows), removable anytime from the menu.

### B. Ubuntu / Debian Safe One-Shot Tensor Unlock (`fmla32: 1 ➔ 0`)
- Powered by upstream [`JustAResearcher/gpu-unlock-ada`](https://github.com/JustAResearcher/gpu-unlock-ada) (`v1.1.1`) — **no proprietary NVIDIA `.bin` firmware is redistributed in this repository**. Assets are fetched at install time (with automatic official NVIDIA CDN `.run --extract-only` fallback to bypass community mirror 404s) and strictly **SHA-256 verified** byte-for-byte.
- **Multi-GPU Auto-Detection & True PCI BDF Discovery**: Never hardcodes `0000:01:00.0`; dynamically probes every card's exact PCI address (`lspci -Dnn`) and device ID.
- **Tiered Hardware Safety Gate**:
  - **Stable Whitelist**: `RTX 4090` (`10de:2684`, 24GB & modded 48GB) + all 37 desktop `RTX 30` (Ampere) PCI IDs.
  - **Upstream Experimental (Explicit `YES` Opt-In)**: `RTX 4090 D`, `4080 / 4080S`, `4070 Ti / Ti S`, `4070 / 4070S`, `4060 Ti (8G/16G)`, `4060`, `4090 Laptop`.
  - **RTX 50 Series (Blackwell)**: Automatically blocked from unlock; cleanly directed to the official power-limit menu to protect 12V-2x6 connectors.
- **Strictly ONE-SHOT GRUB Boot First + Optional Persistent Toggle (`[6]`)**: Default GRUB entry `0` stays 100% untouched Stock Ubuntu. Only after active unlock verification (`gpu_unlock: unlocked` + **0 Xid errors**) does menu `[6]` permit switching the default boot entry to unlocked (while permanently keeping the 5-second Stock rescue menu!).

---

## 2. First-Hand Hardware Benchmark Results (RTX 4090 48GB)

> **Test Rig**: Ubuntu 24.04 · Kernel `7.0.0-44-generic` · Modded RTX 4090 48GB (`10de:2684`, `450W` default TGP) · NVIDIA Driver `595.112.07` · `0.5s` BAR0 physical register telemetry (`0x2046C` Hotspot, `0xE2A8` GDDR6X VRAM).

### 2.1 Stock vs. Unlocked (`450W`) — BF16 Video Generation vs. Quantized LLM Control

![Stock vs Unlocked Comparison](assets/stock_vs_unlock_comparison.png)

| Workload | Stock (`450W`) | Unlocked (`450W`) | Measured Delta |
| :--- | :---: | :---: | :---: |
| **PyTorch BF16 (`12288³`, FP32 Acc)** | `171.5 TFLOPS` | **`250.0 TFLOPS`** | **`+45.8%`** |
| **PyTorch TF32 (`8192³`, FP32 Acc)** | `88.8 TFLOPS` | **`141.9 TFLOPS`** | **`+59.8%`** |
| **ComfyUI MiniMax H3 5s (BF16, `1344×768`)** | `8m 05s` (`485.0s`) | **`6m 11s`** (`370.8s`) | **`+30.8%`** (`-1m 54s`) |
| **ComfyUI MiniMax H3 10s Soak (BF16, `1344×768`)** | `23m 16s` (`1,395.9s`) | **`17m 00s`** (`1,020.5s`) | **`+36.8%`** (**`-6m 15s`**) |
| **ComfyUI T8 Dual-Ref + 3D Upscaler (BF16, `1376×768`)** | `5m 29s` (`328.7s`) | **`4m 13s`** (`252.6s`) | **`+30.1%`** (`-1m 16s`) |
| **Qwen4-35B-A3B `UD-Q8_K_XL` (`llama.cpp`, 64K + MTP)** | `107.5 tok/s` / 4-conc `14.86s` | `109.5 tok/s` / 4-conc `14.54s` | **`0% ~ +5%`** (negligible) |

> **Why no gain on quantized LLMs?** Decode is memory-bandwidth bound (`1,008 GB/s` GDDR6X), and GGUF Q8/Q4 prefill uses INT8/MMQ integer paths unaffected by the `fmla32` half-rate lock. If you only run quantized LLMs or play games, you do **not** need kernel unlock — just use the official power-limit sweet-spot tool!

### 2.2 5-Point Power-Limit Sweep & $R^2 = 0.997$ Steady-State Thermal Audit (Beating Stock 450W at Lower Power!)

![5-Point Power Sweep Scientific Analysis](assets/power_sweep_scientific_analysis.png)

| Tier (T8 Workflow, `1376×768 · 158f`) | Exec Time | Speedup vs Stock | Steady Power (`t≥120s`) | Exact Energy (`Wh`) | Perf/Watt | Steady Hotspot Mean / **P95** | Steady VRAM |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Stock `450W`** | `5m 29s` (`329.4s`) | `1.00×` | `432.9 W` | `38.72 Wh` | `1.00×` | `79.5 / 84.0°C` | `53.9°C` |
| **Unlocked `350W`** | `4m 53s` (`292.7s`) | `+12.6%` | `345.7 W` | `27.59 Wh` (`-28.7%`) | `+40.3%` | `70.2 / 75.0°C` | `53.8°C` |
| **Unlocked `380W` 🥇 (Efficiency King)** | `4m 30s` (`270.2s`) | `+21.9%` | `373.9 W` | **`27.37 Wh`** (`-29.3%`) | **`+41.5%` 🏆** | **`72.7 / 79.0°C`** | `53.5°C` |
| **Unlocked `390W` ⚡ (Zero-Penalty Sweet Spot)** | `4m 25s` (`264.7s`) | `+24.5%` | `383.6 W` | `27.45 Wh` (`-29.1%`) | `+41.1%` | `74.0 / 80.0°C` | `53.7°C` |
| **Unlocked `400W` 👑 (Single-GPU All-Rounder)** | **`4m 20s`** (`260.2s`) | **`+26.6%`** | **`393.2 W`** | **`27.85 Wh`** (`-28.1%`) | **`+39.0%`** | **`75.5 / 81.0°C`** | **`54.7°C`** |
| **Unlocked `450W` (Full Cap)** | `4m 13s` (`253.1s`) | `+30.2%` | `434.9 W` | `29.72 Wh` (`-23.2%`) | `+30.3%` | `80.9 / 86.0°C` | `57.8°C` |

- **Key Physics Finding**: From `400W → 450W`, burning an extra **`+41.7 W`** raises steady-state hotspot by `+5.4°C` and VRAM by `+3.1°C` while saving only **`7.2 seconds`** (a **4.5× cliff drop** in marginal efficiency: `0.79 → 0.58 → 0.46 → 0.17 s/W`). Meanwhile, locking **Unlocked + `380W–400W`** runs cooler, draws 12–16% less current (~22–29% lower $I^2R$ connector/VRM heating), finishes 20%+ faster, and causes **zero slowdown** on local LLMs (which draw 230–300W).

---

## 3. Quick Start

### Linux (Ubuntu / Debian)
```bash
git clone https://github.com/wzlcwb-ship-it/rtx-sweetspot-kit.git
cd rtx-sweetspot-kit
chmod +x linux/rtx_sweetspot_kit.sh
bash linux/rtx_sweetspot_kit.sh
```
*(Read-only CLI helpers: `bash linux/rtx_sweetspot_kit.sh --check` and `--verify`)*

### Windows (10 / 11 — Official Power-Limit Sweet-Spot Only)
1. Download or clone this repository and right-click **`windows\rtx_power_sweetspot_win.bat` → Run as Administrator**.
2. Pick a verified wattage preset or custom value, with optional startup Task Scheduler persistence & live telemetry monitor.
3. *Why no Windows UEFI unlock yet?* Windows pre-boot UEFI unlocks require disabling Secure Boot and modifying EFI bootloaders, which frequently triggers **BitLocker recovery lockouts** and **anti-cheat bans (Vanguard / EAC / BattlEye)**. We intentionally omit unverified EFI modifiers to keep users 100% safe.

---

## 4. Five Golden Safety Rules
1. **Always cold power-off (`sudo poweroff` + 15–30s wait)** for first unlock and full rollback — never rely on warm `reboot` for initial state transitions.
2. **Never `rmmod gpu_unlock`** while running, and do not overwrite NVIDIA drivers mid-session.
3. **Kernel updates**: If using persistent unlock (`[6]`), re-run `[3]` after major kernel upgrades (or pin kernel/driver with `apt-mark hold`).
4. **12VHPWR / 12V-2x6 hygiene**: Lowering power limits significantly cuts $I^2R$ connector heating, but never replaces fully seated, strain-free power cables.
5. **1-Click Rollback**: Select menu `[5]` on Linux + `sudo poweroff` (15s cold wait) for 100% factory stock restoration.

---

## 5. License & Upstream Credits
- Scripts, benchmarks, and documentation in this repository are licensed under **MIT License**.
- Linux Tensor Core unlock relies on and gratefully credits [`JustAResearcher/gpu-unlock-ada`](https://github.com/JustAResearcher/gpu-unlock-ada) (GPL-2.0 / MIT) and [`Zagitta/gpu-unlock`](https://github.com/Zagitta/gpu-unlock).
- Raw verifiable RTX 4090 48GB benchmark JSONs: [`benchmarks/rtx4090_48g/`](benchmarks/rtx4090_48g/).
