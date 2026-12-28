#!/usr/bin/env bash
set -euo pipefail

readonly repo=$(cd "$(dirname "$0")/../.." && pwd)
readonly p4=${DFX_P4:-$repo/p4/main.p4}
readonly program=${DFX_PROGRAM:-$(basename "${p4%.p4}")}
readonly threads=${DFX_THREADS:-12}
readonly artifact_root=${DFX_STATIC_ARTIFACT_ROOT:-$repo/.local-artifacts/dfx-static}
readonly static=${DFX_LOCKED_STATIC:-$artifact_root/reset_dfx_static_locked.dcp}
readonly initial=${DFX_INITIAL_ROUTED:-$artifact_root/reset_dfx_initial_routed.dcp}
readonly static_sha=1a59cf6cb6fd1d9021f764934144d38510122a9433a8a772daf55b57d92f4730
readonly initial_sha=0081067b4d48aef8aa3cc587e27ff1b29e42300118d9b2070a97e2320060d29c
readonly vivado_root=${DFX_VIVADO_ROOT:-${AMD_TOOLS_ROOT:-/opt/AMD/2026.1}/Vivado}
readonly settings=${DFX_VIVADO_SETTINGS:-${VIVADO_SETTINGS:-$vivado_root/settings64.sh}}
readonly vivado_bin=${DFX_VIVADO_BIN:-$(dirname "$settings")/bin/vivado}
readonly build_root=$repo/build/dfx/$program
readonly run_id=$(date -u +%Y%m%dT%H%M%SZ)-$(sha256sum "$p4" | cut -c1-12)
readonly run=$build_root/runs/$run_id

[[ -f $p4 ]] || { echo "ERROR: P4 source missing: $p4" >&2; exit 2; }
[[ $threads == 12 ]] || echo "WARNING: DFX_THREADS=$threads overrides the validated workflow default 12" >&2
[[ -f $static ]] || { echo "ERROR: locked static DCP missing: $static" >&2; exit 3; }
[[ -f $initial ]] || { echo "ERROR: initial routed DCP missing: $initial" >&2; exit 3; }
[[ -r $settings && -x $vivado_bin ]] || { echo "ERROR: Vivado tool path invalid: $settings / $vivado_bin" >&2; exit 3; }
[[ $(sha256sum "$static" | awk '{print $1}') == "$static_sha" ]] || { echo 'ERROR: locked static identity mismatch' >&2; exit 3; }
[[ $(sha256sum "$initial" | awk '{print $1}') == "$initial_sha" ]] || { echo 'ERROR: initial routed identity mismatch' >&2; exit 3; }
[[ ! -e $run ]] || { echo "ERROR: refusing to overwrite $run" >&2; exit 4; }
mkdir -p "$run"/{logs,reports,artifacts,software,p4info}

cleanup() {
  rc=$?
  if (( rc != 0 )); then printf 'FAILED rc=%d\n' "$rc" >"$run/FAILED"; fi
}
trap cleanup EXIT

# shellcheck disable=SC1091
source "$settings"
export XILINXD_LICENSE_FILE="${XILINXD_LICENSE_FILE:-$HOME/Xilinx_enterprise.lic:$HOME/.Xilinx/Xilinx.lic}"
export DFX_REPO=$repo DFX_RUN=$run DFX_P4_SOURCE=$(realpath "$p4") DFX_THREADS=$threads
export DFX_LOCKED_STATIC=$static DFX_INITIAL_ROUTED=$initial

"$vivado_bin" -mode batch -nolog -nojournal -notrace \
  -log "$run/logs/generate.log" -source "$repo/scripts/dfx_workflow/generate_rm.tcl"
"$vivado_bin" -mode batch -nolog -nojournal -notrace \
  -log "$run/logs/implement.log" -source "$repo/scripts/dfx_workflow/implement_rm.tcl"

printf 'package_start\t%s\n' "$(date +%s%3N)" >>"$run/build_times.tsv"
"$repo/scripts/dfx_workflow/package.sh" "$run" "$program" "$static_sha"
printf 'package_end\t%s\n' "$(date +%s%3N)" >>"$run/build_times.tsv"
printf '%s\n' "$run_id" >"$build_root/.latest-success.tmp"
mv -f "$build_root/.latest-success.tmp" "$build_root/latest-success"
printf 'DFX_BUILD_PASS program=%s run=%s\n' "$program" "$run"
