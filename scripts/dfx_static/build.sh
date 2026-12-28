#!/usr/bin/env bash
set -euo pipefail

readonly repo=$(cd "$(dirname "$0")/../.." && pwd)
readonly run=${DFX_STATIC_RUN:?DFX_STATIC_RUN must name a new output directory}
readonly p4=${DFX_STATIC_P4:-$repo/p4/main.p4}
readonly threads=${DFX_STATIC_THREADS:-8}
readonly vivado_root=${DFX_STATIC_VIVADO_ROOT:-${AMD_TOOLS_ROOT:-/opt/AMD/2026.1}/Vivado}
readonly settings=${DFX_STATIC_VIVADO_SETTINGS:-${VIVADO_SETTINGS:-$vivado_root/settings64.sh}}
readonly vivado_bin=${DFX_STATIC_VIVADO_BIN:-$(dirname "$settings")/bin/vivado}
readonly p4_build=$run/p4-build
readonly project_build=$run/five-port
readonly xci=$p4_build/p4/vivado_project/ip/vitis_net_p4_core/vitis_net_p4_core.xci
readonly contract_requested=${DFX_STATIC_HARDWARE_CONTRACT:-}
if [[ -n $contract_requested && $contract_requested != /* ]]; then
  readonly contract=$repo/$contract_requested
else
  readonly contract=$contract_requested
fi
readonly requested_vcc_loc=${P4FAB_APPLY_VCC_LOC:-}
readonly requested_08_5a4b_mac_loc=${P4FAB_APPLY_08_5A4B_MAC_LOC:-}
readonly requested_08_5a4d_reset_loc=${P4FAB_APPLY_08_5A4D_RESET_LOC:-}
readonly requested_08_5a4f_vcc_pblock=${P4FAB_APPLY_08_5A4F_VCC_PBLOCK:-}
readonly requested_08_5a4h_lut_locs=${P4FAB_APPLY_08_5A4H_LUT_LOCS:-}
readonly requested_08_5b2a_coplacement=${P4FAB_APPLY_08_5B2A_COPLACEMENT:-}
readonly requested_08_5b2a_dual_ff_coplacement=${P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT:-}
readonly requested_08_5b2a_x42_aff2=${P4FAB_APPLY_08_5B2A_X42_AFF2:-}
readonly requested_08_5b2a_cdc_3ff=${P4FAB_APPLY_08_5B2A_CDC_3FF:-}
readonly requested_08_5b2a_cdc_single_anchor=${P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR:-}
readonly requested_08_5b2a_reset_fdce_4cell=${P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL:-}
readonly requested_08_5b2a_rp20_geometry=${P4FAB_APPLY_08_5B2A_RP20_GEOMETRY:-}
readonly requested_08_5b2a_rp35_geometry=${P4FAB_APPLY_08_5B2A_RP35_GEOMETRY:-}

if [[ -n $contract ]]; then
  [[ -f $contract ]] || { echo "ERROR: hardware contract missing: $contract" >&2; exit 2; }
  # shellcheck disable=SC1090
  source "$contract"
else
  P4FAB_HARDWARE_ABI=p4fab-kr260-five-port-v1
  P4FAB_CSR_ABI=RST1
  P4FAB_GENERATION=0x07d60001
  P4FAB_DFX_ADDR_WIDTH=13
  P4FAB_EXPECTED_RP_BOUNDARY=390
  P4FAB_VNP4_PHYS_BASE=0xA0000000
  P4FAB_VNP4_PLATFORM_RANGE=0x2000
  P4FAB_STATS_PHYS_BASE=0xA0002000
  P4FAB_STATS_PLATFORM_RANGE=0x1000
  P4FAB_GEM0_CONTROL_BASE=0xA0003000
  P4FAB_GEM0_FIFO_STATUS_BASE=0xA0004000
  P4FAB_GEM0_PAUSE_CONFIG_BASE=0xA0005000
  P4FAB_GEM1_CONTROL_BASE=0xA0006000
  P4FAB_GEM1_FIFO_STATUS_BASE=0xA0007000
  P4FAB_GEM1_PAUSE_CONFIG_BASE=0xA0008000
  P4FAB_RST1_BASE=0xA0009000
  P4FAB_APPLY_VCC_LOC=0
fi
for required_contract_variable in \
  P4FAB_HARDWARE_ABI P4FAB_CSR_ABI P4FAB_GENERATION \
  P4FAB_DFX_ADDR_WIDTH P4FAB_EXPECTED_RP_BOUNDARY \
  P4FAB_VNP4_PHYS_BASE P4FAB_VNP4_PLATFORM_RANGE \
  P4FAB_STATS_PHYS_BASE P4FAB_STATS_PLATFORM_RANGE \
  P4FAB_GEM0_CONTROL_BASE P4FAB_GEM0_FIFO_STATUS_BASE P4FAB_GEM0_PAUSE_CONFIG_BASE \
  P4FAB_GEM1_CONTROL_BASE P4FAB_GEM1_FIFO_STATUS_BASE P4FAB_GEM1_PAUSE_CONFIG_BASE \
  P4FAB_RST1_BASE; do
  [[ -v $required_contract_variable && -n ${!required_contract_variable} ]] || {
    echo "ERROR: hardware contract missing required variable: $required_contract_variable contract=$contract" >&2
    exit 2
  }
done
if [[ -n $requested_vcc_loc ]]; then
  P4FAB_APPLY_VCC_LOC=$requested_vcc_loc
fi
: "${P4FAB_APPLY_VCC_LOC:=0}"
if [[ -n $requested_08_5a4b_mac_loc ]]; then
  P4FAB_APPLY_08_5A4B_MAC_LOC=$requested_08_5a4b_mac_loc
fi
: "${P4FAB_APPLY_08_5A4B_MAC_LOC:=0}"
if [[ -n $requested_08_5a4d_reset_loc ]]; then
  P4FAB_APPLY_08_5A4D_RESET_LOC=$requested_08_5a4d_reset_loc
fi
: "${P4FAB_APPLY_08_5A4D_RESET_LOC:=0}"
if [[ -n $requested_08_5a4f_vcc_pblock ]]; then
  P4FAB_APPLY_08_5A4F_VCC_PBLOCK=$requested_08_5a4f_vcc_pblock
fi
: "${P4FAB_APPLY_08_5A4F_VCC_PBLOCK:=0}"
if [[ -n $requested_08_5a4h_lut_locs ]]; then
  P4FAB_APPLY_08_5A4H_LUT_LOCS=$requested_08_5a4h_lut_locs
fi
: "${P4FAB_APPLY_08_5A4H_LUT_LOCS:=0}"
if [[ -n $requested_08_5b2a_coplacement ]]; then
  P4FAB_APPLY_08_5B2A_COPLACEMENT=$requested_08_5b2a_coplacement
fi
: "${P4FAB_APPLY_08_5B2A_COPLACEMENT:=0}"
if [[ -n $requested_08_5b2a_dual_ff_coplacement ]]; then
  P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT=$requested_08_5b2a_dual_ff_coplacement
fi
: "${P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT:=0}"
if [[ -n $requested_08_5b2a_x42_aff2 ]]; then
  P4FAB_APPLY_08_5B2A_X42_AFF2=$requested_08_5b2a_x42_aff2
fi
: "${P4FAB_APPLY_08_5B2A_X42_AFF2:=0}"
if [[ -n $requested_08_5b2a_cdc_3ff ]]; then
  P4FAB_APPLY_08_5B2A_CDC_3FF=$requested_08_5b2a_cdc_3ff
fi
: "${P4FAB_APPLY_08_5B2A_CDC_3FF:=0}"
if [[ -n $requested_08_5b2a_cdc_single_anchor ]]; then
  P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR=$requested_08_5b2a_cdc_single_anchor
fi
: "${P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR:=0}"
if [[ -n $requested_08_5b2a_reset_fdce_4cell ]]; then
  P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL=$requested_08_5b2a_reset_fdce_4cell
fi
: "${P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL:=0}"
if [[ -n $requested_08_5b2a_rp20_geometry ]]; then
  P4FAB_APPLY_08_5B2A_RP20_GEOMETRY=$requested_08_5b2a_rp20_geometry
fi
: "${P4FAB_APPLY_08_5B2A_RP20_GEOMETRY:=0}"
if [[ -n $requested_08_5b2a_rp35_geometry ]]; then
  P4FAB_APPLY_08_5B2A_RP35_GEOMETRY=$requested_08_5b2a_rp35_geometry
fi
: "${P4FAB_APPLY_08_5B2A_RP35_GEOMETRY:=0}"
readonly P4FAB_HARDWARE_ABI P4FAB_CSR_ABI P4FAB_GENERATION
readonly P4FAB_DFX_ADDR_WIDTH P4FAB_EXPECTED_RP_BOUNDARY
readonly P4FAB_VNP4_PHYS_BASE P4FAB_VNP4_PLATFORM_RANGE
readonly P4FAB_STATS_PHYS_BASE P4FAB_STATS_PLATFORM_RANGE
readonly P4FAB_GEM0_CONTROL_BASE P4FAB_GEM0_FIFO_STATUS_BASE P4FAB_GEM0_PAUSE_CONFIG_BASE
readonly P4FAB_GEM1_CONTROL_BASE P4FAB_GEM1_FIFO_STATUS_BASE P4FAB_GEM1_PAUSE_CONFIG_BASE
readonly P4FAB_RST1_BASE
readonly P4FAB_APPLY_VCC_LOC
readonly P4FAB_APPLY_08_5A4B_MAC_LOC
readonly P4FAB_APPLY_08_5A4D_RESET_LOC
readonly P4FAB_APPLY_08_5A4F_VCC_PBLOCK
readonly P4FAB_APPLY_08_5A4H_LUT_LOCS
readonly P4FAB_APPLY_08_5B2A_COPLACEMENT
readonly P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT
readonly P4FAB_APPLY_08_5B2A_X42_AFF2
readonly P4FAB_APPLY_08_5B2A_CDC_3FF
readonly P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR
readonly P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL
readonly P4FAB_APPLY_08_5B2A_RP20_GEOMETRY
readonly P4FAB_APPLY_08_5B2A_RP35_GEOMETRY

[[ $P4FAB_DFX_ADDR_WIDTH =~ ^[0-9]+$ && $P4FAB_DFX_ADDR_WIDTH -ge 1 && $P4FAB_DFX_ADDR_WIDTH -le 32 ]] || {
  echo "ERROR: invalid DFX address width: $P4FAB_DFX_ADDR_WIDTH" >&2; exit 2;
}
(( P4FAB_VNP4_PLATFORM_RANGE == (1 << P4FAB_DFX_ADDR_WIDTH) )) || {
  echo "ERROR: VNP4 range/address-width mismatch" >&2; exit 2;
}
(( P4FAB_VNP4_PHYS_BASE + P4FAB_VNP4_PLATFORM_RANGE <= P4FAB_STATS_PHYS_BASE )) || {
  echo "ERROR: VNP4 and statistics address ranges overlap" >&2; exit 2;
}
[[ $P4FAB_APPLY_VCC_LOC == 0 || $P4FAB_APPLY_VCC_LOC == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_VCC_LOC must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5A4B_MAC_LOC == 0 || $P4FAB_APPLY_08_5A4B_MAC_LOC == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5A4B_MAC_LOC must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5A4D_RESET_LOC == 0 || $P4FAB_APPLY_08_5A4D_RESET_LOC == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5A4D_RESET_LOC must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5A4F_VCC_PBLOCK == 0 || $P4FAB_APPLY_08_5A4F_VCC_PBLOCK == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5A4F_VCC_PBLOCK must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5A4H_LUT_LOCS == 0 || $P4FAB_APPLY_08_5A4H_LUT_LOCS == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5A4H_LUT_LOCS must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_COPLACEMENT == 0 || $P4FAB_APPLY_08_5B2A_COPLACEMENT == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_COPLACEMENT must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT == 0 || $P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_X42_AFF2 == 0 || $P4FAB_APPLY_08_5B2A_X42_AFF2 == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_X42_AFF2 must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_CDC_3FF == 0 || $P4FAB_APPLY_08_5B2A_CDC_3FF == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_CDC_3FF must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR == 0 || $P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL == 0 || $P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_RP20_GEOMETRY == 0 || $P4FAB_APPLY_08_5B2A_RP20_GEOMETRY == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_RP20_GEOMETRY must be 0 or 1" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5B2A_RP35_GEOMETRY == 0 || $P4FAB_APPLY_08_5B2A_RP35_GEOMETRY == 1 ]] || {
  echo "ERROR: P4FAB_APPLY_08_5B2A_RP35_GEOMETRY must be 0 or 1" >&2; exit 2;
}
(( P4FAB_APPLY_08_5B2A_RP20_GEOMETRY + P4FAB_APPLY_08_5B2A_RP35_GEOMETRY <= 1 )) || {
  echo "ERROR: RP20 and RP35 geometry trials are mutually exclusive" >&2; exit 2;
}
if (( P4FAB_APPLY_08_5B2A_RP20_GEOMETRY == 1 || P4FAB_APPLY_08_5B2A_RP35_GEOMETRY == 1 )); then
  for legacy_guidance in \
    P4FAB_APPLY_VCC_LOC P4FAB_APPLY_08_5A4B_MAC_LOC P4FAB_APPLY_08_5A4D_RESET_LOC \
    P4FAB_APPLY_08_5A4F_VCC_PBLOCK P4FAB_APPLY_08_5A4H_LUT_LOCS \
    P4FAB_APPLY_08_5B2A_COPLACEMENT P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT \
    P4FAB_APPLY_08_5B2A_X42_AFF2 P4FAB_APPLY_08_5B2A_CDC_3FF \
    P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL; do
    [[ ${!legacy_guidance} == 0 ]] || {
      echo "ERROR: RP20 geometry requires legacy placement guidance disabled: $legacy_guidance=${!legacy_guidance}" >&2
      exit 2
    }
  done
fi
(( P4FAB_APPLY_08_5B2A_CDC_3FF + P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR <= 1 )) || {
  echo "ERROR: CDC 3FF and single-anchor guidance are mutually exclusive" >&2; exit 2;
}
(( P4FAB_APPLY_08_5B2A_COPLACEMENT + P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT + P4FAB_APPLY_08_5B2A_X42_AFF2 <= 1 )) || {
  echo "ERROR: 08-5b-2a placement trials are mutually exclusive" >&2; exit 2;
}
[[ $P4FAB_APPLY_08_5A4F_VCC_PBLOCK == 0 || $P4FAB_APPLY_08_5A4H_LUT_LOCS == 0 ]] || {
  echo "ERROR: localized Pblock and 08-5a-4h LUT LOC workaround are mutually exclusive" >&2; exit 2;
}
[[ $P4FAB_GENERATION =~ ^0[xX][0-9a-fA-F]{8}$ ]] || {
  echo "ERROR: P4FAB_GENERATION must be an explicit 32-bit hexadecimal value" >&2; exit 2;
}
grep -Fq 'parameter logic [31:0] GENERATION = 32'\''h07d60001' \
  "$repo/rtl/dfx/p4fab_07d4v_top_dfx_reset.sv" || {
  echo "ERROR: RST1 top generation parameter contract missing" >&2; exit 2;
}
grep -Fq '.HOLD_CYCLES(256), .GENERATION(GENERATION)' \
  "$repo/rtl/dfx/p4fab_07d4v_top_dfx_reset.sv" || {
  echo "ERROR: RST1 generation is not driven by the top contract" >&2; exit 2;
}

[[ -f $p4 ]] || { echo "ERROR: P4 source missing: $p4" >&2; exit 2; }
[[ $(realpath "$p4") == "$repo/p4/main.p4" ]] || {
  echo "ERROR: this initial-static workflow currently validates tracked RM-A p4/main.p4 only" >&2
  exit 2
}
[[ -r $settings && -x $vivado_bin ]] || { echo "ERROR: Vivado tool path invalid: $settings / $vivado_bin" >&2; exit 2; }
[[ ! -e $run ]] || { echo "ERROR: refusing to overwrite $run" >&2; exit 3; }
validate_run10_contract() {
  local stage=$1
  if [[ $P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR == 1 ]]; then
    local actual
    for actual in \
      "P4FAB_APPLY_08_5A4B_MAC_LOC=$P4FAB_APPLY_08_5A4B_MAC_LOC" \
      "P4FAB_APPLY_08_5A4D_RESET_LOC=$P4FAB_APPLY_08_5A4D_RESET_LOC" \
      "P4FAB_APPLY_08_5A4H_LUT_LOCS=$P4FAB_APPLY_08_5A4H_LUT_LOCS" \
      "P4FAB_APPLY_08_5B2A_X42_AFF2=$P4FAB_APPLY_08_5B2A_X42_AFF2" \
      "P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR=$P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR" \
      "P4FAB_APPLY_VCC_LOC=$P4FAB_APPLY_VCC_LOC" \
      "P4FAB_APPLY_08_5B2A_CDC_3FF=$P4FAB_APPLY_08_5B2A_CDC_3FF"; do
      case $actual in
        P4FAB_APPLY_VCC_LOC=0|P4FAB_APPLY_08_5B2A_CDC_3FF=0|*=1) ;;
        *) echo "ERROR: run10 contract mismatch stage=$stage value=$actual" >&2; exit 2 ;;
      esac
    done
  fi
}
validate_run11_contract() {
  local stage=$1
  if [[ $P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL == 1 ]]; then
    local actual
    for actual in \
      "P4FAB_APPLY_08_5A4B_MAC_LOC=$P4FAB_APPLY_08_5A4B_MAC_LOC" \
      "P4FAB_APPLY_08_5A4D_RESET_LOC=$P4FAB_APPLY_08_5A4D_RESET_LOC" \
      "P4FAB_APPLY_08_5A4H_LUT_LOCS=$P4FAB_APPLY_08_5A4H_LUT_LOCS" \
      "P4FAB_APPLY_08_5B2A_X42_AFF2=$P4FAB_APPLY_08_5B2A_X42_AFF2" \
      "P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR=$P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR" \
      "P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL=$P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL" \
      "P4FAB_APPLY_VCC_LOC=$P4FAB_APPLY_VCC_LOC" \
      "P4FAB_APPLY_08_5B2A_CDC_3FF=$P4FAB_APPLY_08_5B2A_CDC_3FF"; do
      case $actual in
        P4FAB_APPLY_VCC_LOC=0|P4FAB_APPLY_08_5B2A_CDC_3FF=0|*=1) ;;
        *) echo "ERROR: run11 contract mismatch stage=$stage value=$actual" >&2; exit 2 ;;
      esac
    done
  fi
}
validate_run10_contract PRE_VIVADO
validate_run11_contract PRE_VIVADO
mkdir -p "$run"/{logs,reports,artifacts,identity}

cleanup() {
  local rc=$?
  if (( rc != 0 )); then printf 'FAILED rc=%d\n' "$rc" >"$run/FAILED"; fi
}
trap cleanup EXIT

source "$settings"
export XILINXD_LICENSE_FILE="${XILINXD_LICENSE_FILE:-$HOME/Xilinx_enterprise.lic:$HOME/.Xilinx/Xilinx.lic}"
export DFX_STATIC_REPO=$repo DFX_STATIC_RUN=$run DFX_STATIC_P4_SOURCE=$(realpath "$p4")
export DFX_STATIC_THREADS=$threads DFX_STATIC_PROJECT=$project_build/vivado/p4fab_kr260.xpr
export DFX_STATIC_XCI=$xci
export P4FAB_HARDWARE_ABI P4FAB_CSR_ABI P4FAB_GENERATION
export P4FAB_DFX_ADDR_WIDTH P4FAB_EXPECTED_RP_BOUNDARY
export P4FAB_VNP4_PHYS_BASE P4FAB_VNP4_PLATFORM_RANGE
export P4FAB_STATS_PHYS_BASE P4FAB_STATS_PLATFORM_RANGE
export P4FAB_GEM0_CONTROL_BASE P4FAB_GEM0_FIFO_STATUS_BASE P4FAB_GEM0_PAUSE_CONFIG_BASE
export P4FAB_GEM1_CONTROL_BASE P4FAB_GEM1_FIFO_STATUS_BASE P4FAB_GEM1_PAUSE_CONFIG_BASE
export P4FAB_RST1_BASE
export P4FAB_APPLY_VCC_LOC
export P4FAB_APPLY_08_5A4B_MAC_LOC
export P4FAB_APPLY_08_5A4D_RESET_LOC
export P4FAB_APPLY_08_5A4F_VCC_PBLOCK
export P4FAB_APPLY_08_5A4H_LUT_LOCS
export P4FAB_APPLY_08_5B2A_COPLACEMENT
export P4FAB_APPLY_08_5B2A_DUAL_FF_COPLACEMENT
export P4FAB_APPLY_08_5B2A_X42_AFF2
export P4FAB_APPLY_08_5B2A_CDC_3FF
export P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR
export P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL
export P4FAB_APPLY_08_5B2A_RP20_GEOMETRY
export P4FAB_APPLY_08_5B2A_RP35_GEOMETRY

git -C "$repo" rev-parse HEAD >"$run/identity/source-commit.txt"
git -C "$repo/third_party/verilog-ethernet" rev-parse HEAD >"$run/identity/verilog-ethernet-commit.txt"
sha256sum "$p4" >"$run/identity/p4.sha256"
if [[ -n $contract ]]; then sha256sum "$contract" >"$run/identity/hardware-contract.sha256"; fi
env | grep '^P4FAB_' | sort >"$run/identity/hardware-contract.env"
validate_run10_contract POST_IDENTITY
validate_run11_contract POST_IDENTITY
for expected in \
  P4FAB_APPLY_08_5A4B_MAC_LOC=1 \
  P4FAB_APPLY_08_5A4D_RESET_LOC=1 \
  P4FAB_APPLY_08_5A4H_LUT_LOCS=1 \
  P4FAB_APPLY_08_5B2A_X42_AFF2=1 \
  P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR=1 \
  P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL=1 \
  P4FAB_APPLY_VCC_LOC=0 \
  P4FAB_APPLY_08_5B2A_CDC_3FF=0; do
  if [[ $P4FAB_APPLY_08_5B2A_CDC_SINGLE_ANCHOR == 1 && $expected != P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL=1 ]] ||
     [[ $P4FAB_APPLY_08_5B2A_RESET_FDCE_4CELL == 1 ]]; then
    grep -Fxq "$expected" "$run/identity/hardware-contract.env" || {
      echo "ERROR: run10 identity contract mismatch: $expected" >&2; exit 2;
    }
  fi
done
"$vivado_bin" -version >"$run/identity/vivado-version.txt"

make -C "$repo" --no-print-directory BUILD_DIR="$p4_build" \
  VIVADO_SETTINGS="$settings" \
  VNP4_PHYS_BASE="$P4FAB_VNP4_PHYS_BASE" \
  VNP4_PLATFORM_RANGE="$P4FAB_VNP4_PLATFORM_RANGE" \
  STATS_PHYS_BASE="$P4FAB_STATS_PHYS_BASE" \
  STATS_PLATFORM_RANGE="$P4FAB_STATS_PLATFORM_RANGE" \
  p4 >"$run/logs/p4.log" 2>&1
[[ -s $xci ]] || { echo "ERROR: current vitis_net_p4_core XCI not generated" >&2; exit 4; }

P4FAB_BUILD_DIR="$project_build" P4FAB_VNP4_XCI="$xci" P4FAB_J10B_RX_IDELAY_PS=900 \
STAGE1G4_STOP_AFTER_BD=1 STAGE1G4_JOBS="$threads" \
"$vivado_bin" -mode batch -nojournal -notrace \
  -source "$repo/tcl/build_five_port.tcl" -log "$run/logs/project.log"

for stage in prepare_static implement_static extract_static; do
  "$vivado_bin" -mode batch -nojournal -notrace \
    -source "$repo/scripts/dfx_static/$stage.tcl" -log "$run/logs/$stage.log"
done

DFX_STATIC_THREADS="$threads" "$repo/scripts/dfx_static/verify_rm.sh" "$run"

find "$run/artifacts" "$run/rm-a-child/artifacts" -type f -print0 | sort -z | xargs -0 sha256sum >"$run/ARTIFACT_SHA256SUMS"
find "$run/reports" "$run/identity" -type f -print0 | sort -z | xargs -0 sha256sum >"$run/EVIDENCE_SHA256SUMS"
printf 'DFX_STATIC_SOURCE_FIRST_PASS run=%s\n' "$run"
