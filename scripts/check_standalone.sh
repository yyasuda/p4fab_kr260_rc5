#!/usr/bin/env bash
set -euo pipefail

for required_command in realpath rg find git; do
  if ! command -v "$required_command" >/dev/null 2>&1; then
    echo "Missing required command for standalone source guard: $required_command" >&2
    exit 2
  fi
done

project_root=$(realpath "${1:?project root is required}")
ve_root="$project_root/third_party/verilog-ethernet"
ve_commit=77320a9471d19c7dd383914bc049e02d9f4f1ffb

[[ -f "$project_root/rtl/p4fab_rx_frame_store_8to32_unified.sv" ]] || {
  echo "Missing repository-local RX32 source" >&2
  exit 2
}
[[ -f "$ve_root/rtl/eth_mac_1g.v" ]] || {
  echo "Missing verilog-ethernet submodule; run: git submodule update --init --recursive" >&2
  exit 2
}
actual_ve_commit=$(git -C "$ve_root" rev-parse HEAD 2>/dev/null) || {
  echo "Cannot read verilog-ethernet submodule commit" >&2
  exit 2
}
[[ "$actual_ve_commit" == "$ve_commit" ]] || {
  echo "Unexpected verilog-ethernet commit: expected=$ve_commit actual=$actual_ve_commit" >&2
  exit 1
}

# Only active production inputs are scanned.  Historical RESULT/documents and
# preserved validation logs may legitimately contain provenance paths.
active_inputs=(
  "$project_root/Makefile"
  "$project_root/p4"
  "$project_root/rtl"
  "$project_root/constraints"
  "$project_root/tcl/build.tcl"
  "$project_root/tcl/apply_impl_constraints.tcl"
  "$project_root/tcl/run_impl_signoff.tcl"
  "$project_root/tcl/export_artifacts.tcl"
  "$project_root/tcl/generate_p4_ip.tcl"
  "$project_root/tcl/vnp4_integration_guard.tcl"
  "$project_root/scripts/check_05a1_source_structure.sh"
  "$project_root/scripts/check_tools.sh"
  "$project_root/scripts/run_vivado.sh"
  "$project_root/scripts/package_runtime.sh"
  "$project_root/scripts/install_runtime.sh"
  "$project_root/runtime"
  "$project_root/target"
  "$project_root/tools"
  "$project_root/config/default.mk"
  "$project_root/config/platform.mk"
  "$project_root/config/local.mk.example"
)

set +e
bad=$(rg -n --glob '!check_standalone.sh' \
  '/home/[a-z0-9_-]+/work/|stage1g4_04g3_runtime_build|build_04j13_no_ila_final|build_05a2_bd_validation(_98)?|build_05a2_synthesis|build_05a2_rc2_deliverable|stage1_p4fab_datapath|stage1g4_03o1' \
  "${active_inputs[@]}" 2>&1)
rg_status=$?
set -e
if (( rg_status > 1 )); then
  echo "Standalone source reference scan failed (rg exit $rg_status):" >&2
  echo "$bad" >&2
  exit 2
fi
if [[ -n "$bad" ]]; then
  echo "Non-standalone source reference detected:" >&2
  echo "$bad" >&2
  exit 1
fi

set +e
generated_artifacts=$(git -C "$project_root" ls-files '*.xci' '*.dcp' '*.bit' '*.xsa' 2>&1)
find_status=$?
set -e
if (( find_status != 0 )); then
  echo "Generated-artifact scan failed (find exit $find_status):" >&2
  echo "$generated_artifacts" >&2
  exit 2
fi
if [[ -n "$generated_artifacts" ]]; then
  echo "Generated FPGA artifact is tracked as production source:" >&2
  echo "$generated_artifacts" >&2
  exit 1
fi
echo "P4FAB_STANDALONE_SOURCE_GUARD_PASS"
