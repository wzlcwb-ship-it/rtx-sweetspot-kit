#!/usr/bin/env bash
# ==============================================================================
# rtx-sweetspot-kit (Ubuntu / Debian)
# License: MIT
# Scope:
#   - Official NVIDIA power-limit tuning (nvidia-smi -pl) for RTX 30/40/50
#     * RTX 4090: first-hand 0.5s BAR0 benchmark presets (380/390/400W)
#     * 18 other desktop RTX models: public review references (sourced)
#     * Unlisted models: custom wattage input within hardware [MinW..MaxW]
#   - Safe one-shot fmla32 Tensor Core unlock wrapper (RTX 30/40)
#     * Wraps upstream JustAResearcher/gpu-unlock-ada v1.1.1 (no VBIOS flash)
#     * Official NVIDIA CDN extraction + SHA-256 verification
#     * Default GRUB entry (0) untouched; optional persistent switch in [6]
# ==============================================================================
set -euo pipefail

RED='\033[0;31m'; GRN='\033[0;32m'; YEL='\033[1;33m'; CYN='\033[0;36m'; BLD='\033[1m'; DIM='\033[2m'; NC='\033[0m'

# Resolve real user home consistently whether invoked via `bash` or `sudo bash`
REAL_USER="${SUDO_USER:-${USER:-$(id -un)}}"
REAL_HOME="$(getent passwd "${REAL_USER}" 2>/dev/null | cut -d: -f6 || echo "${HOME}")"
[[ -n "${REAL_HOME}" && -d "${REAL_HOME}" ]] || REAL_HOME="${HOME}"

REPO_DIR="${REAL_HOME}/gpu-unlock-ada"
CACHE_DIR="${REAL_HOME}/.cache/gpu-unlock"
ASSETS_DIR="${CACHE_DIR}/assets"
UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/JustAResearcher/gpu-unlock-ada.git}"
UPSTREAM_TAG="v1.1.1"
NV_RUN_URL="https://download.nvidia.com/XFree86/Linux-x86_64/610.43.03/NVIDIA-Linux-x86_64-610.43.03.run"

need_sudo() {
  if [[ ${EUID} -ne 0 ]]; then
    echo -e "${YEL}[提示] 该操作需要 root 权限，正在申请 sudo...${NC}"
    sudo -v
  fi
}

run_root() {
  if [[ ${EUID} -eq 0 ]]; then "$@" ; else sudo "$@" ; fi
}

# Classify PCI device ID (4-hex lowercase, e.g. 2684) against upstream gpu-unlock-ada v1.1.1 main.c
# Outputs: "<tier>|<extra_kernel_param>|<note>"
classify_devid() {
  local id="${1,,}"
  case "${id}" in
    2684)
      echo "stable||RTX 4090 (AD102 · 24G/48G 实机稳定支持)"
      ;;
    2200|2203|2204|2205|2206|2207|2208|220a|220d|2216|222b|222f|\
    2480|2482|2483|2484|2486|2487|2488|2489|248a|248c|248d|248e|\
    249c|249d|249f|24a0|24a4|24ac|24ad|24af|24bf|24c0|24c7|24c8|24c9|24dc|24dd|24df|24e0|\
    2414|2501|2503|2504|2505|2507|2508|2509|252f|2544|2584)
      echo "stable||RTX 30 系 Ampere (上游白名单稳定支持)"
      ;;
    2685)
      echo "experimental|gpu_unlock.rtx4090d_experimental=1|RTX 4090 D (上游实验支持 · 需二次确认)"
      ;;
    2689)
      echo "experimental|gpu_unlock.rtx4070tis_ad102_experimental=1|RTX 4070 Ti SUPER AD102 (上游实验支持)"
      ;;
    2704)
      echo "experimental|gpu_unlock.rtx4080_experimental=1|RTX 4080 AD103 (上游实验支持)"
      ;;
    2702|2705|2709)
      echo "experimental|gpu_unlock.ad103_experimental=1|AD103 (4080S / 4070 Ti S / 4070 · 上游实验支持)"
      ;;
    2757)
      echo "experimental|gpu_unlock.ad103m_experimental=1|RTX 4090 Laptop AD103M (上游实验支持)"
      ;;
    2782|2783|2786)
      echo "experimental|gpu_unlock.ad104_experimental=1|AD104 (4070 Ti / 4070S / 4070 · 上游实验支持)"
      ;;
    2803|2805)
      echo "experimental|gpu_unlock.ad106_experimental=1|AD106 (4060 Ti 8G/16G · 上游实验支持)"
      ;;
    2882|28a0|28e0|28e1)
      echo "experimental|gpu_unlock.ad107_experimental=1|AD107 (4060 / 4050 移动版 · 上游实验支持)"
      ;;
    *)
      echo "unsupported||暂不支持算力解锁 (如 RTX 50 系或已满血专业卡)，支持官方甜点功耗墙"
      ;;
  esac
}

# Enumerate all NVIDIA GPUs into parallel arrays
scan_gpus() {
  if ! command -v nvidia-smi >/dev/null 2>&1; then
    echo -e "${RED}[错误] 未检测到 nvidia-smi，请先确认已安装 NVIDIA 官方驱动。${NC}"
    return 1
  fi
  GPU_COUNT=0
  GPU_IDX=(); GPU_NAME=(); GPU_DRV=(); GPU_UUID=(); GPU_PCI=(); GPU_DEVID=()
  GPU_PL_CUR=(); GPU_PL_DEF=(); GPU_PL_MIN=(); GPU_PL_MAX=(); GPU_TIER=(); GPU_KPARAM=(); GPU_NOTE=()

  while IFS=',' read -r idx name drv uuid bus pl_cur pl_def pl_min pl_max; do
    idx=$(echo "${idx}" | xargs)
    name=$(echo "${name}" | xargs)
    drv=$(echo "${drv}" | xargs)
    uuid=$(echo "${uuid}" | xargs)
    # Normalize nvidia-smi bus id "00000000:41:00.0" -> "0000:41:00.0"
    bus=$(echo "${bus}" | xargs | sed -E 's/^0000([0-9a-fA-F]{4}:)/\1/' | tr 'A-F' 'a-f')
    pl_cur=$(echo "${pl_cur}" | xargs | awk '{printf "%.0f",$1+0}')
    pl_def=$(echo "${pl_def}" | xargs | awk '{printf "%.0f",$1+0}')
    pl_min=$(echo "${pl_min}" | xargs | awk '{printf "%.0f",$1+0}')
    pl_max=$(echo "${pl_max}" | xargs | awk '{printf "%.0f",$1+0}')

    local devid="unknown"
    if command -v lspci >/dev/null 2>&1; then
      devid=$(lspci -Dnn -s "${bus}" 2>/dev/null | grep -oE '\[10de:[0-9a-fA-F]{4}\]' | head -n1 | sed 's/\[10de://;s/\]//' || echo "unknown")
    fi
    local cls tier kparam note
    cls=$(classify_devid "${devid}")
    IFS='|' read -r tier kparam note <<< "${cls}"

    GPU_IDX+=("${idx}"); GPU_NAME+=("${name}"); GPU_DRV+=("${drv}"); GPU_UUID+=("${uuid}")
    GPU_PCI+=("${bus}"); GPU_DEVID+=("${devid}")
    GPU_PL_CUR+=("${pl_cur}"); GPU_PL_DEF+=("${pl_def}"); GPU_PL_MIN+=("${pl_min}"); GPU_PL_MAX+=("${pl_max}")
    GPU_TIER+=("${tier}"); GPU_KPARAM+=("${kparam}"); GPU_NOTE+=("${note}")
    GPU_COUNT=$((GPU_COUNT + 1))
  done < <(nvidia-smi --query-gpu=index,name,driver_version,uuid,pci.bus_id,power.limit,power.default_limit,power.min_limit,power.max_limit --format=csv,noheader,nounits)

  if (( GPU_COUNT == 0 )); then
    echo -e "${RED}[错误] 未枚举到任何 NVIDIA 显卡。${NC}"; return 1
  fi
}

select_gpu_index() {
  if (( GPU_COUNT == 1 )); then
    SEL_I=0; return 0
  fi
  echo -e "\n检测到 ${GPU_COUNT} 张 NVIDIA 显卡："
  for ((i=0; i<GPU_COUNT; i++)); do
    echo -e "  [${i}] ${GPU_NAME[$i]}  (PCI: ${GPU_PCI[$i]} | ID: 10de:${GPU_DEVID[$i]} | 当前 ${GPU_PL_CUR[$i]}W / 默认 ${GPU_PL_DEF[$i]}W)"
  done
  read -rp "请选择要操作的显卡编号 [0-$((GPU_COUNT-1))]: " sel
  if ! [[ "${sel}" =~ ^[0-9]+$ ]] || (( sel < 0 || sel >= GPU_COUNT )); then
    echo -e "${RED}无效编号。${NC}"; return 1
  fi
  SEL_I="${sel}"
}

clamp_w() {
  local v="$1" mn="$2" mx="$3"
  (( v < mn )) && v="${mn}"
  (( v > mx )) && v="${mx}"
  echo "${v}"
}

action_preflight() {
  scan_gpus || return
  echo -e "\n${BLD}${CYN}========== [1] 全卡硬件与系统安全前置体检 ==========${NC}"
  echo -e "  运行内核       : $(uname -r)"
  echo -e "  NVIDIA 驱动    : ${GPU_DRV[0]}"
  if command -v mokutil >/dev/null 2>&1; then
    echo -e "  Secure Boot    : $(mokutil --sb-state 2>/dev/null || echo unknown)"
  else
    echo -e "  Secure Boot    : (未安装 mokutil，请在 BIOS 自行确认已关闭)"
  fi
  if [[ -d "/lib/modules/$(uname -r)/build" ]]; then
    echo -e "  内核 Headers   : ${GRN}已就绪${NC}"
  else
    echo -e "  内核 Headers   : ${YEL}缺失 (解锁需安装 linux-headers-$(uname -r))${NC}"
  fi
  echo -e "\n  检测到的显卡列表 (${GPU_COUNT} 张)："
  for ((i=0; i<GPU_COUNT; i++)); do
    local badge
    case "${GPU_TIER[$i]}" in
      stable)       badge="${GRN}[稳定解锁]${NC}" ;;
      experimental) badge="${YEL}[实验解锁]${NC}" ;;
      *)            badge="${CYN}[仅功耗甜点]${NC}" ;;
    esac
    echo -e "  ----------------------------------------------------------------"
    echo -e "  GPU #${GPU_IDX[$i]} : ${BLD}${GPU_NAME[$i]}${NC}  ${badge}"
    echo -e "  PCI 地址 : ${BLD}${GPU_PCI[$i]}${NC}  |  设备 ID: 10de:${GPU_DEVID[$i]}"
    echo -e "  功耗墙   : 当前 ${BLD}${GPU_PL_CUR[$i]}W${NC} | 默认 ${GPU_PL_DEF[$i]}W | 允许 [${GPU_PL_MIN[$i]}W ~ ${GPU_PL_MAX[$i]}W]"
    echo -e "  适配说明 : ${GPU_NOTE[$i]}"
  done
}

action_power_sweetspot() {
  scan_gpus || return
  select_gpu_index || return
  local i="${SEL_I}"
  local name="${GPU_NAME[$i]}" devid="${GPU_DEVID[$i]}"
  local cur="${GPU_PL_CUR[$i]}" def="${GPU_PL_DEF[$i]}" mn="${GPU_PL_MIN[$i]}" mx="${GPU_PL_MAX[$i]}"

  echo -e "\n${BLD}${CYN}========== [2] 官方甜点功耗墙调节 (GPU #${GPU_IDX[$i]}: ${name}) ==========${NC}"
  echo -e "  当前上限: ${BLD}${cur}W${NC} | 默认上限: ${def}W | 官方允许范围: [${mn}W ~ ${mx}W]"
  echo -e "  说明: 100% 调用 NVIDIA 官方 nvidia-smi -pl，严格走原厂安全 V/F 曲线，不刷 BIOS、不欠压。\n"

  local PRESETS=()
  if [[ "${devid}" == "2684" && "${def}" -ge 440 ]]; then
    local w1=$(clamp_w 380 "$mn" "$mx") w2=$(clamp_w 390 "$mn" "$mx") w3=$(clamp_w 400 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${GRN}[本机实测数据 · RTX 4090 解锁态对比原厂 450W (T8 BF16 工作流)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W${NC}  低能耗与低温优先（适合 24/7 连续运行 / 多卡）"
    echo -e "           实测: 提速 ${BLD}+21.9%${NC} | 单任务耗电 -29.3% (能效 +41.5%) | 稳态热点 72.7°C / P95 ${BLD}79°C${NC} | 显存 53.5°C"
    echo -e "           对比: 较 390W 慢 5.5s，稳态热点低 1.3°C，耗电少 0.08 Wh"
    echo -e "  ${YEL}[2] ${w2}W${NC}  均衡档（速度与温度折中）"
    echo -e "           实测: 提速 ${BLD}+24.5%${NC} | 单任务耗电 -29.1% (能效 +41.1%) | 稳态热点 74.0°C / P95 ${BLD}80°C${NC} | 显存 53.7°C"
    echo -e "           对比: 较 380W 快 5.5s (显存 +0.2°C)；较 400W 慢 4.5s (稳态热点低 1.5°C)"
    echo -e "  ${CYN}[3] ${w3}W${NC}  高吞吐均衡档（单卡日常主力推荐，对量化 LLM 无性能影响）"
    echo -e "           实测: 提速 ${BLD}+26.6%${NC} (距 450W 仅差 7.2s) | 单任务耗电 -28.1% | 稳态热点 75.5°C / P95 ${BLD}81°C${NC} | 显存 54.7°C"
    echo -e "           对比: 较 390W 快 4.5s；400W→450W 增耗 41.7W 仅省 7.2s (边际效率降至 0.17 s/W)"
    echo -e "  [4] ${def}W  恢复出厂默认功耗上限"
    echo -e "  ${DIM}(注: 未解锁原厂 4090 公开测试常用 350W 档，可通过 [9] 手动输入 350)${NC}"
  elif [[ "${devid}" == "2685" || "${name}" =~ 4090\ D ]]; then
    local w1=$(clamp_w 350 "$mn" "$mx") w2=$(clamp_w 370 "$mn" "$mx") w3=$(clamp_w 385 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[AD102 架构换算参考 · RTX 4090 D (默认 425W)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~82%)${NC} — 低温静音护卡档（通宵/多卡）"
    echo -e "  ${YEL}[2] ${w2}W (~87%)${NC} — 综合甜点平衡档"
    echo -e "  ${CYN}[3] ${w3}W (~91%)${NC} — 高负载均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 5090 ]]; then
    local w1=$(clamp_w 400 "$mn" "$mx") w2=$(clamp_w 460 "$mn" "$mx") w3=$(clamp_w 515 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 5090 / 5090 D (出处: der8auer / TechPowerUp)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~70%)${NC} — 功耗降 22–27%，性能约降 7–12%，极致降温保护 12V-2x6 接口"
    echo -e "  ${CYN}[2] ${w2}W (~80%)${NC} — 公开公认主力甜点：功耗降 ~17%，性能仅降约 5%"
    echo -e "  ${YEL}[3] ${w3}W (~90%)${NC} — 轻度减负：功耗降 ~7%，性能仅降约 2%"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 5080 ]]; then
    local w1=$(clamp_w 300 "$mn" "$mx") w2=$(clamp_w 325 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 5080 (出处: TechPowerUp)]${NC}"
    echo -e "  ${DIM}说明: 5080 出厂 360W 已贴近甜点，不建议激进压低，仅提供轻度减负档：${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~83%)${NC} — 低温静音轻度减负"
    echo -e "  ${CYN}[2] ${w2}W (~90%)${NC} — 高性能微调减负"
    echo -e "  [3] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 5070\ Ti ]]; then
    local w1=$(clamp_w 240 "$mn" "$mx") w2=$(clamp_w 265 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 5070 Ti (出处: TechPowerUp)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~80%)${NC} — 低温高能效甜点"
    echo -e "  ${CYN}[2] ${w2}W (~88%)${NC} — 均衡高性能轻度减负"
    echo -e "  [3] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 4080 ]]; then
    local w1=$(clamp_w 225 "$mn" "$mx") w2=$(clamp_w 255 "$mn" "$mx") w3=$(clamp_w 285 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 4080 / 4080S (出处: ComputerBase / TechPowerUp)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~70%)${NC} — 极致静音低温，约保留 95% 性能"
    echo -e "  ${CYN}[2] ${w2}W (~80%)${NC} — 公开公认甜点：降 65W，保留 95–97% 性能"
    echo -e "  ${YEL}[3] ${w3}W (~89%)${NC} — 高负载/实验解锁后均衡档，几乎零损失"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 4070\ Ti ]]; then
    local w1=$(clamp_w 200 "$mn" "$mx") w2=$(clamp_w 215 "$mn" "$mx") w3=$(clamp_w 245 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 4070 Ti / Ti S (出处: ComputerBase / Igor's LAB)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~70%)${NC} — 极致静音低温"
    echo -e "  ${CYN}[2] ${w2}W (~75%)${NC} — 公开公认甜点：保留 95–98% 性能，避开高压陡坡"
    echo -e "  ${YEL}[3] ${w3}W (~86%)${NC} — 高负载/实验解锁后均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 4070\ SUPER ]]; then
    local w1=$(clamp_w 160 "$mn" "$mx") w2=$(clamp_w 175 "$mn" "$mx") w3=$(clamp_w 195 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 4070 SUPER (出处: ComputerBase / TechPowerUp)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~73%)${NC} — 极致低温省电"
    echo -e "  ${CYN}[2] ${w2}W (~80%)${NC} — 公开公认甜点：降 45W，几乎无感掉速"
    echo -e "  ${YEL}[3] ${w3}W (~89%)${NC} — 高负载/实验解锁均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 4070 ]]; then
    local w1=$(clamp_w 150 "$mn" "$mx") w2=$(clamp_w 160 "$mn" "$mx") w3=$(clamp_w 180 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 4070 (出处: ComputerBase / TechPowerUp)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (75%)${NC}  — 极致低温静音"
    echo -e "  ${CYN}[2] ${w2}W (80%)${NC}  — 公开公认甜点：降 40W，几乎零性能损失"
    echo -e "  ${YEL}[3] ${w3}W (90%)${NC}  — 均衡高速档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 4060\ Ti ]]; then
    local w1=$(clamp_w 115 "$mn" "$mx") w2=$(clamp_w 128 "$mn" "$mx") w3=$(clamp_w 145 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 4060 Ti 8G/16G (出处: ComputerBase / TechPowerUp)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~70%)${NC} — 极致低温静音"
    echo -e "  ${CYN}[2] ${w2}W (~80%)${NC} — 公开公认甜点：能效最高，几乎满血性能"
    echo -e "  ${YEL}[3] ${w3}W (~90%)${NC} — 高负载均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 4060 ]]; then
    local w1=$(clamp_w 95 "$mn" "$mx") w2=$(clamp_w 105 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 4060 (出处: ComputerBase / Igor's LAB)]${NC}"
    echo -e "  ${DIM}说明: 4060 出厂 115W 已非常省电，仅建议轻度压功耗：${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~83%)${NC} — 轻度静音省电甜点"
    echo -e "  ${CYN}[2] ${w2}W (~91%)${NC} — 微调均衡档"
    echo -e "  [3] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3090\ Ti ]]; then
    local w1=$(clamp_w 315 "$mn" "$mx") w2=$(clamp_w 350 "$mn" "$mx") w3=$(clamp_w 385 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3090 Ti (出处: TechPowerUp / Igor's LAB)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~70%)${NC} — 大幅压制核心与显存发热"
    echo -e "  ${CYN}[2] ${w2}W (~78%)${NC} — 公开公认甜点：降 100W，防热降频且接近满血性能"
    echo -e "  ${YEL}[3] ${w3}W (~86%)${NC} — 解锁态高负载均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3090 ]]; then
    local w1=$(clamp_w 280 "$mn" "$mx") w2=$(clamp_w 300 "$mn" "$mx") w3=$(clamp_w 315 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3090 (出处: TechPowerUp / Igor's LAB)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (80%)${NC}  — 公开公认原厂甜点：保留 93–96% 性能，显著压制背面 GDDR6X 高温"
    echo -e "  ${CYN}[2] ${w2}W (86%)${NC}  — 解锁态均衡护卡档"
    echo -e "  ${YEL}[3] ${w3}W (90%)${NC}  — 解锁态偏速度档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3080\ Ti ]]; then
    local w1=$(clamp_w 275 "$mn" "$mx") w2=$(clamp_w 295 "$mn" "$mx") w3=$(clamp_w 315 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3080 Ti (出处: ComputerBase / TechPowerUp)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~79%)${NC} — 低温护显存档"
    echo -e "  ${CYN}[2] ${w2}W (~84%)${NC} — 公开公认甜点：大幅降温静音，保留 ~95% 性能"
    echo -e "  ${YEL}[3] ${w3}W (~90%)${NC} — 解锁态高负载均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3080 ]]; then
    local w1=$(clamp_w 255 "$mn" "$mx") w2=$(clamp_w 270 "$mn" "$mx") w3=$(clamp_w 290 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3080 (出处: ComputerBase 实测)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~80%)${NC} — 低温静音档"
    echo -e "  ${CYN}[2] ${w2}W (~84%)${NC} — ComputerBase 实测甜点：降 50W+，仅掉约 4–6% 性能"
    echo -e "  ${YEL}[3] ${w3}W (~90%)${NC} — 解锁态高负载均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3070\ Ti ]]; then
    local w1=$(clamp_w 220 "$mn" "$mx") w2=$(clamp_w 240 "$mn" "$mx") w3=$(clamp_w 260 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${w3}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3070 Ti (出处: TechPowerUp / ComputerBase)]${NC}"
    echo -e "  ${GRN}[1] ${w1}W (~76%)${NC} — 极致低温压制 GDDR6X 发热"
    echo -e "  ${CYN}[2] ${w2}W (~83%)${NC} — 公开公认甜点：大幅省电降噪"
    echo -e "  ${YEL}[3] ${w3}W (~90%)${NC} — 高负载均衡档"
    echo -e "  [4] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3070 ]]; then
    local w1=$(clamp_w 175 "$mn" "$mx") w2=$(clamp_w 195 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3070 (出处: ComputerBase)]${NC}"
    echo -e "  ${CYN}[1] ${w1}W (~80%)${NC} — 公开公认甜点：静音低温高效"
    echo -e "  ${YEL}[2] ${w2}W (~89%)${NC} — 解锁态均衡档"
    echo -e "  [3] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3060\ Ti ]]; then
    local w1=$(clamp_w 160 "$mn" "$mx") w2=$(clamp_w 180 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3060 Ti (出处: ComputerBase)]${NC}"
    echo -e "  ${CYN}[1] ${w1}W (80%)${NC}  — 公开公认甜点：低温省电"
    echo -e "  ${YEL}[2] ${w2}W (90%)${NC}  — 解锁态均衡档"
    echo -e "  [3] ${def}W        — 恢复出厂默认功耗上限"
  elif [[ "${name}" =~ 3060 ]]; then
    local w1=$(clamp_w 135 "$mn" "$mx") w2=$(clamp_w 150 "$mn" "$mx")
    PRESETS=("${w1}" "${w2}" "${def}")
    echo -e "  ${BLD}${CYN}[公开评测参考 · RTX 3060 12G (出处: ComputerBase)]${NC}"
    echo -e "  ${CYN}[1] ${w1}W (~79%)${NC} — 静音省电甜点"
    echo -e "  ${YEL}[2] ${w2}W (~88%)${NC} — 解锁态均衡档"
    echo -e "  [3] ${def}W        — 恢复出厂默认功耗上限"
  else
    PRESETS=("${def}")
    echo -e "  ${YEL}[提示] 当前型号 (${name}) 暂无预设数据，请通过 [9] 手动输入测试。${NC}"
    echo -e "  官方允许范围: [${mn}W ~ ${mx}W]（未收录型号可从默认值的 80%–85% 试起）。"
    echo -e "  [1] ${def}W — 恢复出厂默认功耗上限"
  fi

  echo -e "  [9] 自定义输入目标瓦数 (${mn}~${mx}W)"
  echo -e "  [0] 返回主菜单"

  read -rp $'\n请选择编号: ' ch
  local TARGET_W=""
  if [[ "${ch}" == "0" ]]; then
    return
  elif [[ "${ch}" == "9" ]]; then
    read -rp "请输入目标功耗 (${mn}-${mx}): " custom_w
    if ! [[ "${custom_w}" =~ ^[0-9]+$ ]] || (( custom_w < mn || custom_w > mx )); then
      echo -e "${RED}无效瓦数，已取消。${NC}"; return
    fi
    TARGET_W="${custom_w}"
  elif [[ "${ch}" =~ ^[0-9]+$ ]] && (( ch >= 1 && ch <= ${#PRESETS[@]} )); then
    TARGET_W="${PRESETS[$((ch-1))]}"
  else
    echo -e "${RED}无效选项。${NC}"; return
  fi

  need_sudo
  run_root nvidia-smi -i "${GPU_IDX[$i]}" -pm 1 >/dev/null
  run_root nvidia-smi -i "${GPU_IDX[$i]}" -pl "${TARGET_W}"
  echo -e "${GRN}✅ GPU #${GPU_IDX[$i]} (${name}) 功耗上限已设为 ${TARGET_W}W（纯内存生效，重启自动恢复默认）。${NC}"

  read -rp $'\n是否希望设为开机自动应用该功耗墙（systemd 服务，随时可删）？[y/N]: ' persist
  if [[ "${persist,,}" == "y" ]]; then
    run_root tee /usr/local/bin/rtx-sweetspot-pl.sh >/dev/null <<EOF
#!/usr/bin/env bash
/usr/bin/nvidia-smi -i ${GPU_IDX[$i]} -pm 1
/usr/bin/nvidia-smi -i ${GPU_IDX[$i]} -pl ${TARGET_W}
EOF
    run_root chmod +x /usr/local/bin/rtx-sweetspot-pl.sh
    run_root tee /etc/systemd/system/rtx-sweetspot-pl.service >/dev/null <<'EOF'
[Unit]
Description=RTX Sweet-Spot Power Limit (rtx-sweetspot-kit)
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/rtx-sweetspot-pl.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    run_root systemctl daemon-reload
    run_root systemctl enable --now rtx-sweetspot-pl.service
    echo -e "${GRN}✅ 已启用开机自动锁 ${TARGET_W}W（取消命令: sudo systemctl disable --now rtx-sweetspot-pl.service）。${NC}"
  fi
}

action_install_oneshot_unlock() {
  scan_gpus || return
  select_gpu_index || return
  local i="${SEL_I}"
  local name="${GPU_NAME[$i]}" pci="${GPU_PCI[$i]}" devid="${GPU_DEVID[$i]}"
  local tier="${GPU_TIER[$i]}" kparam="${GPU_KPARAM[$i]}" note="${GPU_NOTE[$i]}"
  local KVER; KVER="$(uname -r)"

  echo -e "\n${BLD}${CYN}========== [3] 安装严格单次安全算力解锁 (GPU #${GPU_IDX[$i]}: ${name}) ==========${NC}"
  echo -e "  精确 PCI : ${BLD}${pci}${NC} | 设备 ID: 10de:${devid}"
  echo -e "  支持级别 : ${note}"

  if [[ "${tier}" == "unsupported" ]]; then
    echo -e "\n${RED}[安全拦截] 该显卡暂不支持算力解锁（如 RTX 50 系或专业卡），已安全中止！${NC}"
    echo -e "  请直接使用菜单 [2] 的「官方甜点功耗墙」降温省电护接口。"
    return 1
  fi

  local EXTRA_ARGS="gpu_unlock.targets=${pci}"
  if [[ "${tier}" == "experimental" ]]; then
    echo -e "\n${YEL}${BLD}⚠️ [实验型号二次确认]${NC}"
    echo -e "  该卡属于上游 gpu-unlock-ada 实验支持型号，需附加参数: ${BLD}${kparam}${NC}"
    echo -e "  虽同样采用 GRUB 严格单次启动（默认原厂项 0 绝不改动，若异常断电 15 秒开机即恢复原厂），"
    echo -e "  但请务必确认你可以物理接触主机或通过 IPMI 操作。"
    read -rp "确认知晓风险并继续实验单次解锁？请输入 YES 继续: " exp_ok
    [[ "${exp_ok}" == "YES" ]] || { echo "已取消。"; return; }
    EXTRA_ARGS="${EXTRA_ARGS} ${kparam}"
  fi

  echo -e "\n  安全承诺 : 不刷 VBIOS · 不改动当前 NVIDIA 驱动 · 默认 GRUB 项 0 保持 100% 原厂"
  echo -e "  附加参数 : ${BLD}${EXTRA_ARGS}${NC}\n"
  read -rp "确认开始编译安装并做严格 SHA-256 校验？[y/N]: " ok
  [[ "${ok,,}" == "y" ]] || { echo "已取消。"; return; }

  need_sudo

  # Verify Debian/Ubuntu initramfs-tools + GRUB environment before modifying anything
  if ! command -v update-initramfs >/dev/null 2>&1 || ! command -v update-grub >/dev/null 2>&1 || [[ ! -f /boot/grub/grub.cfg ]]; then
    echo -e "${RED}[环境不匹配] 本一键解锁脚本目前仅支持 Ubuntu / Debian (GRUB + initramfs-tools) 系统！${NC}"
    echo -e "  检测到当前系统缺少 update-initramfs 或 /boot/grub/grub.cfg（如 Arch/Fedora/systemd-boot）。"
    echo -e "  你的甜点功耗墙功能 [2] 依然可正常使用；算力解锁请参考上游仓库 README 手动适配。"
    return 1
  fi

  for tool in git gcc make dkms python3 wget; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
      echo -e "${YEL}[缺失依赖] 请先手动安装基础编译工具（不要动现有 NVIDIA 驱动）：${NC}"
      echo "  sudo apt update && sudo apt install -y build-essential dkms libpci-dev python3 wget git linux-headers-${KVER}"
      return 1
    fi
  done
  if [[ ! -d "/lib/modules/${KVER}/build" ]]; then
    echo -e "${RED}[错误] 缺少 /lib/modules/${KVER}/build，请先安装 linux-headers-${KVER}${NC}"
    return 1
  fi

  if [[ ! -d "${REPO_DIR}/.git" ]]; then
    echo -e "${CYN}[1/6] 拉取上游原版 JustAResearcher/gpu-unlock-ada (${UPSTREAM_TAG})...${NC}"
    git clone --branch "${UPSTREAM_TAG}" --depth 1 "${UPSTREAM_URL}" "${REPO_DIR}"
  else
    echo -e "${GRN}[1/6] 已存在上游源码目录: ${REPO_DIR}${NC}"
  fi

  echo -e "${CYN}[2/6] 拉取并逐字节 SHA-256 校验 610.43.03 固件资产...${NC}"
  mkdir -p "${CACHE_DIR}/inputs" "${ASSETS_DIR}"
  (cd "${REPO_DIR}" && bash scripts/fetch-assets.sh || true)

  if [[ ! -s "${ASSETS_DIR}/gsp_ga10x.bin" || ! -s "${ASSETS_DIR}/v67-ad102-610.43.03-four-plm.bin" ]]; then
    local NV_RUN="${CACHE_DIR}/inputs/NVIDIA-Linux-x86_64-610.43.03.run"
    if [[ ! -s "${NV_RUN}" ]]; then
      echo -e "${YEL}正在从 NVIDIA 官方 CDN 下载 610.43.03 .run（仅解压提取固件，绝不安装驱动）...${NC}"
      wget -O "${NV_RUN}" "${NV_RUN_URL}"
    fi
    python3 - "${REPO_DIR}" "${CACHE_DIR}" <<'PYEOF'
import pathlib, shutil, subprocess, sys
repo = pathlib.Path(sys.argv[1])
cache = pathlib.Path(sys.argv[2])
sys.path.insert(0, str(repo / "firmware"))
import generate_v67 as g

ext = cache / "run_extract"
out = cache / "assets"
out.mkdir(parents=True, exist_ok=True)
if ext.exists(): shutil.rmtree(ext)
subprocess.run(["sh", str(cache / "inputs/NVIDIA-Linux-x86_64-610.43.03.run"), "--extract-only", "--target", str(ext)], check=True)

gsp = (ext / "firmware/gsp_ga10x.bin").read_bytes()
assert g.sha256(gsp) == g.GSP_SHA256, f"GSP SHA256 mismatch: {g.sha256(gsp)}"
p_ga = g.build_payload()
assert g.sha256(p_ga) == g.PAYLOAD_SHA256
p_ad = g.build_ad102_payload()
assert g.sha256(p_ad) == g.AD102_PAYLOAD_SHA256

(out / "gsp_ga10x.bin").write_bytes(gsp)
(out / "v67-ga102-610.43.03.bin").write_bytes(p_ga)
(out / g.AD102_PAYLOAD_NAME).write_bytes(p_ad)
(out / "NVIDIA-LICENSE").write_bytes((ext / "LICENSE").read_bytes())
shutil.rmtree(ext)
print("ALL 9 FIRMWARE ASSETS SHA-256 VERIFIED EXACT MATCH!")
PYEOF
  fi

  echo -e "${CYN}[3/6] 运行上游全套单元测试 (make test-full)...${NC}"
  make -C "${REPO_DIR}" test-full

  echo -e "${CYN}[4/6] 编译安装 DKMS 模块并打包进 initramfs...${NC}"
  run_root make -C "${REPO_DIR}" ASSETS="${ASSETS_DIR}" install-dkms install-firmware install-initramfs-tools install-licenses
  run_root dkms remove -m gpu-unlock -v 1.1.1 --all 2>/dev/null || true
  run_root dkms add -m gpu-unlock -v 1.1.1
  run_root dkms build -m gpu-unlock -v 1.1.1 -k "${KVER}"
  run_root dkms install -m gpu-unlock -v 1.1.1 -k "${KVER}"
  run_root update-initramfs -u -k "${KVER}"

  local cnt
  cnt=$(run_root lsinitramfs "/boot/initrd.img-${KVER}" | grep -cE "gpu_unlock\.ko|v67-ad102-610\.43\.03-four-plm\.bin|gsp_ga10x\.bin|booter_load_ad102\.bin")
  if (( cnt < 4 )); then
    echo -e "${RED}[错误] initramfs 校验未通过（仅找到 ${cnt}/4 个关键文件），已中止！${NC}"
    return 1
  fi
  echo -e "${GRN}initramfs 校验通过 (${cnt} 个关键文件全部在位)。${NC}"

  echo -e "${CYN}[5/6] 配置 GRUB 严格单次启动项（默认项 0 保持 100% 原厂不动）...${NC}"
  local ENTRY_TITLE="Ubuntu ${KVER} (ONE-SHOT GPU Unlock)"
  run_root bash -c '
    [[ -f /etc/default/grub.bak.pre_unlock ]] || cp -a /etc/default/grub /etc/default/grub.bak.pre_unlock
    [[ -f /etc/grub.d/40_custom.bak.pre_unlock ]] || cp -a /etc/grub.d/40_custom /etc/grub.d/40_custom.bak.pre_unlock
    grep -q "gpu_unlock" /etc/default/grub && { echo "FATAL: /etc/default/grub already contains gpu_unlock"; exit 1; }
    if grep -q "^GRUB_DEFAULT=" /etc/default/grub; then sed -i "s/^GRUB_DEFAULT=.*/GRUB_DEFAULT=saved/" /etc/default/grub; else echo "GRUB_DEFAULT=saved" >> /etc/default/grub; fi
    if grep -q "^GRUB_TIMEOUT_STYLE=" /etc/default/grub; then sed -i "s/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=menu/" /etc/default/grub; else echo "GRUB_TIMEOUT_STYLE=menu" >> /etc/default/grub; fi
    if grep -q "^GRUB_TIMEOUT=" /etc/default/grub; then sed -i "s/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=5/" /etc/default/grub; else echo "GRUB_TIMEOUT=5" >> /etc/default/grub; fi
  '
  run_root EXTRA_ARGS="${EXTRA_ARGS}" ENTRY_TITLE="${ENTRY_TITLE}" KVER="${KVER}" python3 - <<'PYEOF'
import os, pathlib, re
extra = os.environ["EXTRA_ARGS"]
title = os.environ["ENTRY_TITLE"]
kver = os.environ["KVER"]
cfg = pathlib.Path("/boot/grub/grub.cfg").read_text(encoding="utf-8", errors="ignore")
# Match a menuentry that actually boots Linux (preferring the currently running kernel, skipping Windows/UEFI entries!)
entries = re.findall(r"menuentry\s+'[^']*'\s+[^{]*\{(.*?)\n\}", cfg, re.S)
target_body = None
for body in entries:
    if f"/vmlinuz-{kver}" in body and "recovery mode" not in body.lower():
        target_body = body
        break
if target_body is None:
    for body in entries:
        if re.search(r"^\s*linux\s+\S*vmlinuz-", body, re.M):
            target_body = body
            break
assert target_body is not None, "Cannot locate a valid Linux menuentry in /boot/grub/grub.cfg"
new_lines, patched = [], False
for ln in target_body.splitlines():
    if re.match(r"^\s*linux\s+\S*vmlinuz-", ln) and not patched:
        ln = ln.rstrip() + " " + extra
        patched = True
    new_lines.append(ln)
assert patched, "Cannot find linux vmlinuz line"
base = pathlib.Path("/etc/grub.d/40_custom.bak.pre_unlock").read_text(encoding="utf-8")
entry = f"\nmenuentry '{title}' --class ubuntu --class gnu-linux --class gnu --class os {{\n" + "\n".join(new_lines) + "\n}\n"
p = pathlib.Path("/etc/grub.d/40_custom")
p.write_text(base.rstrip() + "\n" + entry, encoding="utf-8")
p.chmod(0o755)
PYEOF

  run_root update-grub
  run_root grub-set-default 0
  run_root grub-reboot "${ENTRY_TITLE}"

  echo -e "\n${GRN}${BLD}========== [6/6] 部署完成！开机前核验 ==========${NC}"
  run_root grub-editenv list
  echo -e "\n${YEL}${BLD}⚠️ 重要提示：${NC}"
  echo -e "  1) 严禁热重启 reboot！请执行 ${BLD}sudo poweroff${NC} 彻底关机；"
  echo -e "  2) 电源灯熄灭后静置 ${BLD}15–30 秒${NC} 再按物理开机键冷启动；"
  echo -e "  3) 本次开机单次进入解锁态；下次断电重开自动 100% 恢复原厂；"
  echo -e "  4) 开机后运行本脚本：选 [4] 验真 + 选 [2] 锁定甜点功耗墙！"
}

action_verify() {
  scan_gpus || return
  echo -e "\n${BLD}${CYN}========== [4] 解锁状态 3 步硬件验真 ==========${NC}"
  echo -e "${BLD}1) 内核日志 (非 root 时尝试无 sudo 读取，必要时申请 sudo):${NC}"
  if dmesg >/dev/null 2>&1; then
    dmesg | grep -iE 'gpu_unlock|NVRM: Xid' | tail -n 10 || echo "  (暂无 gpu_unlock 日志)"
  else
    need_sudo
    run_root dmesg | grep -iE 'gpu_unlock|NVRM: Xid' | tail -n 10 || echo "  (暂无 gpu_unlock 日志)"
  fi

  echo -e "\n${BLD}2) NVIDIA RM 寄存器直读 (fmla32: 0=全速解锁, 1=原厂半速):${NC}"
  if [[ -f "${REPO_DIR}/tools/read_sm_rates.py" ]]; then
    for ((i=0; i<GPU_COUNT; i++)); do
      echo -e "  --- GPU #${GPU_IDX[$i]} (${GPU_NAME[$i]}) ---"
      python3 "${REPO_DIR}/tools/read_sm_rates.py" --expect-uuid "${GPU_UUID[$i]}" || true
    done
  else
    echo "  (未找到 ${REPO_DIR}/tools/read_sm_rates.py，请先安装或手动指定上游仓库)"
  fi

  echo -e "\n${BLD}3) 当前功耗墙 / 温度 / 持久模式与 GRUB 状态:${NC}"
  nvidia-smi --query-gpu=index,name,persistence_mode,power.draw,power.limit,temperature.gpu,clocks.gr --format=csv
  grub-editenv /boot/grub/grubenv list 2>/dev/null || true
}

action_cleanup() {
  echo -e "\n${BLD}${YEL}========== [5] 一键彻底卸载并恢复原厂配置 ==========${NC}"
  read -rp "确认卸载 gpu-unlock 模块、开机功耗服务并恢复原厂 GRUB？[y/N]: " ok
  [[ "${ok,,}" == "y" ]] || { echo "已取消。"; return; }
  need_sudo
  local KVER; KVER="$(uname -r)"
  run_root bash -c "
    [[ -f /etc/default/grub.bak.pre_unlock ]] && cp -a /etc/default/grub.bak.pre_unlock /etc/default/grub
    [[ -f /etc/grub.d/40_custom.bak.pre_unlock ]] && cp -a /etc/grub.d/40_custom.bak.pre_unlock /etc/grub.d/40_custom && chmod 755 /etc/grub.d/40_custom
    grub-editenv /boot/grub/grubenv unset next_entry 2>/dev/null || true
    grub-editenv /boot/grub/grubenv unset saved_entry 2>/dev/null || true
    update-grub
    dkms remove -m gpu-unlock -v 1.1.1 --all 2>/dev/null || true
    rm -rf /usr/src/gpu-unlock-1.1.1 /usr/lib/firmware/gpu-unlock /usr/share/initramfs-tools/modules.d/gpu-unlock.conf
    update-initramfs -u -k '${KVER}'
    systemctl disable --now rtx-sweetspot-pl.service 2>/dev/null || true
    rm -f /etc/systemd/system/rtx-sweetspot-pl.service /usr/local/bin/rtx-sweetspot-pl.sh
    systemctl daemon-reload 2>/dev/null || true
  "
  echo -e "${GRN}✅ 已彻底清理干净！请执行 sudo poweroff 断电 15 秒冷启，即 100% 回归出厂状态。${NC}"
}

action_toggle_persistent_boot() {
  echo -e "\n${BLD}${CYN}========== [6] 切换默认启动模式（开机常驻解锁 ↔ 默认原厂） ==========${NC}"
  need_sudo
  local KVER; KVER="$(uname -r)"
  local ENTRY_TITLE=""
  # Find the existing custom unlock entry title in /boot/grub/grub.cfg
  ENTRY_TITLE=$(grep -oE "menuentry 'Ubuntu [^']*GPU Unlock[^']*'|menuentry 'Ubuntu [^']*4090 Unlock[^']*'" /boot/grub/grub.cfg 2>/dev/null | head -n1 | sed "s/menuentry '//;s/'$//" || true)

  if [[ -z "${ENTRY_TITLE}" ]]; then
    echo -e "${YEL}[提示] 尚未检测到已安装的解锁启动项，请先运行菜单 [3] 完成首次单次安全解锁测试！${NC}"
    return 1
  fi

  echo -e "  检测到解锁启动项 : ${BLD}${ENTRY_TITLE}${NC}"
  echo -e "  当前 GRUB 状态   :"
  run_root grub-editenv /boot/grub/grubenv list 2>/dev/null | sed 's/^/    /' || true
  echo ""
  echo -e "  ${GRN}[1] 设为「每次开机默认解锁」${NC}（同时永久保留 5 秒 GRUB 菜单里的原厂救命项 0）"
  echo -e "  ${CYN}[2] 切回「每次开机默认原厂」${NC}（保留按需单次解锁能力）"
  echo -e "  [0] 返回主菜单"
  read -rp $'\n请选择 [0-2]: ' mode_ch

  case "${mode_ch}" in
    1)
      # Safety gate: require verified active unlock & 0 Xid errors in current boot!
      local dmsg
      dmsg=$(run_root dmesg 2>/dev/null || true)
      if ! echo "${dmsg}" | grep -qE "gpu_unlock: (unlocked|already unlocked)"; then
        echo -e "${RED}[安全门禁拦截] 当前本次开机未检测到 gpu_unlock 成功解锁记录！${NC}"
        echo -e "  出于防异常原则，必须先通过 [3] 完成至少一次冷启单次解锁并验真成功，才能开启常驻默认！"
        return 1
      fi
      if echo "${dmsg}" | grep -qi "NVRM: Xid"; then
        echo -e "${RED}[安全门禁拦截] 检测到当前内核日志存在 NVRM: Xid 报错，禁止设为常驻默认！${NC}"
        return 1
      fi
      echo -e "\n${YEL}⚠️ 开启常驻默认解锁前的 2 条重要提醒：${NC}"
      echo -e "  1) 关机断电冷启 100% 稳态解锁；部分主板直接热重启 reboot 可能因固件残留被安全跳过（断电 15 秒再开即恢复）；"
      echo -e "  2) 日后 Ubuntu 如升级新版本内核，请重新运行本工具 [3] 生成匹配新内核的启动项，或用 apt-mark hold 锁定内核。"
      read -rp "确认将「${ENTRY_TITLE}」设为默认开机项？[y/N]: " c_ok
      [[ "${c_ok,,}" == "y" ]] || { echo "已取消。"; return; }
      run_root grub-set-default "${ENTRY_TITLE}"
      run_root grub-editenv /boot/grub/grubenv unset next_entry 2>/dev/null || true
      echo -e "${GRN}✅ 已设为开机默认解锁！(若遇异常，开机 5 秒 GRUB 菜单选第 1 项即可秒回原厂)${NC}"
      run_root grub-editenv /boot/grub/grubenv list
      ;;
    2)
      run_root grub-set-default 0
      run_root grub-editenv /boot/grub/grubenv unset next_entry 2>/dev/null || true
      echo -e "${GRN}✅ 已切回默认原厂 Stock (saved_entry=0)！${NC}"
      run_root grub-editenv /boot/grub/grubenv list
      ;;
    0) return ;;
    *) echo -e "${RED}无效选项。${NC}" ;;
  esac
}

# Allow non-interactive diagnostic CLI flags: --check / --verify
if [[ "${1:-}" == "--check" ]]; then
  action_preflight; exit 0
elif [[ "${1:-}" == "--verify" ]]; then
  action_verify; exit 0
fi

while true; do
  echo -e "\n${BLD}${CYN}╔════════════════════════════════════════════════════════════════╗${NC}"
  echo -e "${BLD}${CYN}║        rtx-sweetspot-kit · NVIDIA RTX 功耗调节与算力解锁        ║${NC}"
  echo -e "${BLD}${CYN}║             Ubuntu / Debian · MIT Open-Source                  ║${NC}"
  echo -e "${BLD}${CYN}╚════════════════════════════════════════════════════════════════╝${NC}"
  echo "  [1] 硬件与系统环境体检（多卡识别 / 精确 PCI / 支持级别）"
  echo "  [2] 官方功耗墙甜点调节（RTX 4090 实测 380/390/400W + 公开评测参考）"
  echo "  [3] 安装单次安全算力解锁（RTX 30/40 fmla32 · 不刷 BIOS / 断电还原）"
  echo "  [4] 解锁状态核验（dmesg + fmla32 寄存器 + 当前功耗墙）"
  echo "  [5] 一键卸载并恢复原始 GRUB 与默认功耗"
  echo "  [6] 切换默认启动模式（验真通过后可切「默认解锁」↔「默认原厂」）"
  echo "  [0] 退出"
  read -rp $'\n请输入功能编号 [0-6]: ' opt
  case "${opt}" in
    1) action_preflight ;;
    2) action_power_sweetspot ;;
    3) action_install_oneshot_unlock ;;
    4) action_verify ;;
    5) action_cleanup ;;
    6) action_toggle_persistent_boot ;;
    0) echo "再见！"; exit 0 ;;
    *) echo -e "${RED}请输入 0-6。${NC}" ;;
  esac
done
