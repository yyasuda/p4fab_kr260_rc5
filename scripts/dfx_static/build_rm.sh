#!/usr/bin/env bash
set -euo pipefail

readonly repo=$(cd "$(dirname "$0")/../.." && pwd)
readonly family=${1:?usage: build_rm.sh <source-first-family-directory> <tracked-p4-source> <rm-name>}
readonly p4=${2:?usage: build_rm.sh <source-first-family-directory> <tracked-p4-source> <rm-name>}
readonly rm_name=${3:?usage: build_rm.sh <source-first-family-directory> <tracked-p4-source> <rm-name>}
readonly vivado_root=${DFX_STATIC_VIVADO_ROOT:-${AMD_TOOLS_ROOT:-/opt/AMD/2026.1}/Vivado}
readonly settings=${DFX_STATIC_VIVADO_SETTINGS:-${VIVADO_SETTINGS:-$vivado_root/settings64.sh}}
readonly vivado_bin=${DFX_STATIC_VIVADO_BIN:-$(dirname "$settings")/bin/vivado}
readonly run=$family/rms/$rm_name
readonly locked=$family/artifacts/static_locked.dcp
readonly initial=$family/artifacts/static_initial_routed.dcp

for f in "$locked" "$initial" "$p4"; do
  [[ -s $f ]] || { echo "ERROR: missing source-first input $f" >&2; exit 2; }
done
[[ -r $settings && -x $vivado_bin ]] || { echo "ERROR: Vivado tool path invalid: $settings / $vivado_bin" >&2; exit 2; }
readonly p4_abs=$(realpath "$p4")
[[ $p4_abs == "$repo"/*.p4 || $p4_abs == "$repo"/*/*.p4 || $p4_abs == "$repo"/*/*/*.p4 ]] || {
  echo "ERROR: P4 source must reside in the repository: $p4_abs" >&2
  exit 2
}
git -C "$repo" ls-files --error-unmatch "${p4_abs#"$repo"/}" >/dev/null 2>&1 || {
  echo "ERROR: P4 source is not tracked: $p4_abs" >&2
  exit 2
}
[[ $rm_name =~ ^[A-Za-z0-9._-]+$ ]] || { echo "ERROR: invalid RM name: $rm_name" >&2; exit 2; }
[[ ! -e $run ]] || { echo "ERROR: refusing to overwrite $run" >&2; exit 3; }
mkdir -p "$run"/{artifacts,build,identity,logs,p4info,reports}

cleanup() {
  local rc=$?
  if (( rc != 0 )); then printf 'FAILED rc=%d\n' "$rc" >"$run/FAILED"; fi
}
trap cleanup EXIT

# shellcheck disable=SC1091
source "$settings"
export XILINXD_LICENSE_FILE="${XILINXD_LICENSE_FILE:-$HOME/Xilinx_enterprise.lic:$HOME/.Xilinx/Xilinx.lic}"
export DFX_REPO=$repo DFX_RUN=$run DFX_P4_SOURCE=$p4_abs
export DFX_THREADS=${DFX_STATIC_THREADS:-8}
export DFX_LOCKED_STATIC=$locked DFX_INITIAL_ROUTED=$initial
readonly family_contract=$family/identity/hardware-contract.env
[[ -s $family_contract ]] || { echo "ERROR: family hardware contract missing: $family_contract" >&2; exit 2; }
# shellcheck disable=SC1090
source "$family_contract"
export P4FAB_HARDWARE_ABI P4FAB_CSR_ABI P4FAB_GENERATION
export P4FAB_DFX_ADDR_WIDTH P4FAB_EXPECTED_RP_BOUNDARY
export P4FAB_VNP4_PHYS_BASE P4FAB_VNP4_PLATFORM_RANGE
export P4FAB_STATS_PHYS_BASE P4FAB_STATS_PLATFORM_RANGE
export P4FAB_GEM0_CONTROL_BASE P4FAB_GEM0_FIFO_STATUS_BASE P4FAB_GEM0_PAUSE_CONFIG_BASE
export P4FAB_GEM1_CONTROL_BASE P4FAB_GEM1_FIFO_STATUS_BASE P4FAB_GEM1_PAUSE_CONFIG_BASE
export P4FAB_RST1_BASE

git -C "$repo" rev-parse HEAD >"$run/identity/source-commit.txt"
sha256sum "$p4_abs" >"$run/identity/p4.sha256"
"$vivado_bin" -version >"$run/identity/vivado-version.txt"

"$vivado_bin" -mode batch -nojournal -notrace \
  -log "$run/logs/generate.log" \
  -source "$repo/scripts/dfx_workflow/generate_rm.tcl"
"$vivado_bin" -mode batch -nojournal -notrace \
  -log "$run/logs/implement.log" \
  -source "$repo/scripts/dfx_workflow/implement_rm.tcl"

find "$run/artifacts" -type f -print0 | sort -z | xargs -0 sha256sum >"$run/ARTIFACT_SHA256SUMS"
printf 'DFX_STATIC_RM_PASS family=%s rm=%s p4=%s\n' "$family" "$rm_name" "$p4_abs"
