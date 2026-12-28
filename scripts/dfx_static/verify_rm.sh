#!/usr/bin/env bash
set -euo pipefail

readonly repo=$(cd "$(dirname "$0")/../.." && pwd)
readonly family=${1:?usage: verify_rm.sh <source-first-family-directory>}
readonly vivado_root=${DFX_STATIC_VIVADO_ROOT:-${AMD_TOOLS_ROOT:-/opt/AMD/2026.1}/Vivado}
readonly settings=${DFX_STATIC_VIVADO_SETTINGS:-${VIVADO_SETTINGS:-$vivado_root/settings64.sh}}
readonly vivado_bin=${DFX_STATIC_VIVADO_BIN:-$(dirname "$settings")/bin/vivado}
readonly child=$family/rm-a-child
readonly locked=$family/artifacts/static_locked.dcp
readonly initial=$family/artifacts/static_initial_routed.dcp
readonly rm_input=$family/artifacts/rm_initial_synth.dcp

for f in "$locked" "$initial" "$rm_input"; do
  [[ -s $f ]] || { echo "ERROR: missing family input $f" >&2; exit 2; }
done
[[ -r $settings && -x $vivado_bin ]] || { echo "ERROR: Vivado tool path invalid: $settings / $vivado_bin" >&2; exit 2; }
[[ ! -e $child ]] || { echo "ERROR: refusing to overwrite $child" >&2; exit 3; }
mkdir -p "$child"/{artifacts,reports,logs}
install -m 0644 "$rm_input" "$child/artifacts/rm_synth.dcp"

source "$settings"
export XILINXD_LICENSE_FILE="${XILINXD_LICENSE_FILE:-$HOME/Xilinx_enterprise.lic:$HOME/.Xilinx/Xilinx.lic}"
export DFX_REPO=$repo DFX_RUN=$child DFX_THREADS=${DFX_STATIC_THREADS:-8}
export DFX_LOCKED_STATIC=$locked DFX_INITIAL_ROUTED=$initial
"$vivado_bin" -mode batch -nojournal -notrace \
  -source "$repo/scripts/dfx_workflow/implement_rm.tcl" \
  -log "$child/logs/implement.log"
find "$child" -type f -print0 | sort -z | xargs -0 sha256sum >"$child/SHA256SUMS"
printf 'DFX_STATIC_RM_A_CHILD_VERIFY_PASS family=%s\n' "$family"
