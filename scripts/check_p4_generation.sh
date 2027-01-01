#!/usr/bin/env bash
set -euo pipefail

project_root=$(realpath "${1:?project root is required}")
build_root=$(realpath "${2:?build root is required}")
ip_dir="$build_root/p4/vivado_project/ip/vitis_net_p4_core"
xci="$ip_dir/vitis_net_p4_core.xci"
p4info="$build_root/p4/p4info/p4fab.p4info.json"
runtime_env="$build_root/p4/runtime-config.env"

for required in "$xci" "$ip_dir/main.json" "$p4info" "$runtime_env" \
  "$ip_dir/src/verilog/vitis_net_p4_core.sv" \
  "$ip_dir/src/sw/drivers/target/inc/vitis_net_p4_core_defs.h"; do
  test -s "$required" || { echo "Missing generated P4 asset: $required" >&2; exit 1; }
done

mapfile -t generated_xcis < <(find "$build_root/p4/vivado_project/ip" -mindepth 2 -maxdepth 2 -type f -name '*.xci' | sort)
[[ ${#generated_xcis[@]} -eq 1 && ${generated_xcis[0]} == "$xci" ]] || {
  printf 'Ambiguous generated XCI set:\n%s\n' "${generated_xcis[*]}" >&2
  exit 1
}

# Every requirement names the property, so that a failure is never silent.
require_xci() {
  local property=$1 pattern=$2
  rg -q "$pattern" "$xci" && return
  echo "P4FAB_P4_GENERATION_GUARD_FAIL: $property is not as required in $xci" >&2
  echo "  required pattern: $pattern" >&2
  echo "  found: $(rg "\"$property\"" "$xci" | cut -c1-300 || true)" >&2
  exit 1
}
require_xci component_reference '"component_reference": "xilinx.com:ip:vitis_net_p4:2.5"'
require_xci USER_META_DATA_WIDTH '"USER_META_DATA_WIDTH":.*"value": "106"'
require_xci TDATA_NUM_BYTES '"TDATA_NUM_BYTES":.*"value": "4"'
require_xci P4_FILE '"P4_FILE":.*"value": "'"$project_root"'/p4/main\.p4"'
require_xci P4C_ARGS '"P4C_ARGS":.*'"$build_root"'/p4/p4info/p4fab\.p4info\.json'
metadata_layout=$(python3 -I -B "$project_root/scripts/check_p4_metadata_layout.py" "$xci")

if rg -n 'stage1g4_04g3_runtime_build|build_04j13_no_ila_final|build_05a2_' \
    "$build_root/p4"; then
  echo "Generated P4 assets reference a historical build tree" >&2
  exit 1
fi

echo "P4FAB_P4_GENERATION_GUARD_PASS"
echo "PROJECT_ROOT=$project_root"
echo "BUILD_ROOT=$build_root"
echo "XCI=$xci"
echo "P4_SOURCE=$project_root/p4/main.p4"
echo "P4INFO=$p4info"
echo "$metadata_layout"
