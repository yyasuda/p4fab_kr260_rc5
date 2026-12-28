#!/usr/bin/env bash
set -euo pipefail
run=$(realpath "$1"); program=$2; static_sha=$3
repo=$(cd "$(dirname "$0")/../.." && pwd)
family=$(realpath "$run/../..")
contract=$family/identity/hardware-contract.env
[[ -s $contract ]] || { echo "ERROR: family hardware contract missing: $contract" >&2; exit 2; }
# shellcheck disable=SC1090
source "$contract"
xci=$(<"$run/artifacts/xci_path.txt")
drivers=${xci%/*}/src/sw/drivers
driver_build=$run/software/driver-build
driver_install=$run/software/driver
tools=$run/software/table-tools
source "$run/runtime-config.env"
"$repo/scripts/run_make.sh" -C "$drivers" COMPILE=aarch64-linux-gnu-gcc STATIC_LINK=aarch64-linux-gnu-ar DYNAMIC_LINK=aarch64-linux-gnu-gcc BUILD_ROOT="$driver_build" INSTALL_ROOT="$driver_install" VARIANT=release install_static_lib install_dynamic_lib install_lib_headers
"$repo/scripts/run_make.sh" -C "$repo/tools/table_runtime" CROSS_COMPILE=aarch64-linux-gnu- DRIVER_INSTALL_DIR="$driver_install" OUTPUT_DIR="$tools" TARGET_CONFIG_HEADER="$P4FAB_TARGET_CONFIG_HEADER" TARGET_CONFIG_SYMBOL="$P4FAB_TARGET_CONFIG_SYMBOL" VNP4_PHYS_BASE="$P4FAB_VNP4_PHYS_BASE" PLATFORM_APERTURE="$P4FAB_VNP4_PLATFORM_RANGE" GENERATED_APERTURE="$P4FAB_GENERATED_APERTURE"
if [[ -n ${BOOTGEN:-} ]]; then
  bootgen=$BOOTGEN
elif command -v bootgen >/dev/null 2>&1; then
  bootgen=$(command -v bootgen)
else
  vivado_root=${DFX_VIVADO_ROOT:-${AMD_TOOLS_ROOT:-/opt/AMD/2026.1}/Vivado}
  settings=${DFX_VIVADO_SETTINGS:-${VIVADO_SETTINGS:-$vivado_root/settings64.sh}}
  bootgen=$(dirname "$settings")/bin/bootgen
fi
[[ -x $bootgen ]] || { echo "ERROR: Bootgen executable missing: $bootgen" >&2; exit 2; }
tmp=$(mktemp -d "$run/.bootgen.XXXXXX"); trap 'rm -rf -- "$tmp"' EXIT
printf 'all:\n{\n  [destination_device=pl] %s\n}\n' "$run/artifacts/rm_partial.bit" >"$tmp/partial.bif"
"$bootgen" -arch zynqmp -image "$tmp/partial.bif" -w -o "$tmp/rm_partial.bit.bin"
install -m 0644 "$tmp/rm_partial.bit.bin" "$run/artifacts/rm_partial.bit.bin"
p4info_file=$run/p4info/p4fab.p4info.json
main_json=${xci%/*}/main.json
p4_source=${DFX_P4_SOURCE:?}
p4_sha=$(sha256sum "$p4_source" | awk '{print $1}')
cat >"$run/artifact.env" <<EOF
DFX_ARTIFACT_FORMAT=1
PROGRAM=$program
BUILD_RUN=$(basename "$run")
P4_SOURCE_SHA256=$p4_sha
LOCKED_STATIC_SHA256=$static_sha
HARDWARE_ABI=$P4FAB_HARDWARE_ABI
RP_BOUNDARY=$P4FAB_EXPECTED_RP_BOUNDARY
CSR_ABI=$P4FAB_CSR_ABI
GENERATION=$P4FAB_GENERATION
DFX_ADDRESS_WIDTH=$P4FAB_DFX_ADDR_WIDTH
VNP4_PHYSICAL_BASE=$P4FAB_VNP4_PHYS_BASE
VNP4_PLATFORM_RANGE=$P4FAB_VNP4_PLATFORM_RANGE
STATISTICS_PHYSICAL_BASE=$P4FAB_STATS_PHYS_BASE
GEM0_CONTROL_BASE=$P4FAB_GEM0_CONTROL_BASE
GEM0_FIFO_STATUS_BASE=$P4FAB_GEM0_FIFO_STATUS_BASE
GEM0_PAUSE_CONFIG_BASE=$P4FAB_GEM0_PAUSE_CONFIG_BASE
GEM1_CONTROL_BASE=$P4FAB_GEM1_CONTROL_BASE
GEM1_FIFO_STATUS_BASE=$P4FAB_GEM1_FIFO_STATUS_BASE
GEM1_PAUSE_CONFIG_BASE=$P4FAB_GEM1_PAUSE_CONFIG_BASE
RST1_BASE=$P4FAB_RST1_BASE
PARTIAL_BIT_BIN_SHA256=$(sha256sum "$run/artifacts/rm_partial.bit.bin" | awk '{print $1}')
TABLE_CONFIG_REQUIRED=1
EOF
install -m 0644 "$p4_source" "$run/p4-source.p4"
install -m 0644 "$main_json" "$run/main.json"
for f in "$run/artifacts/rm_synth.dcp" "$run/artifacts/rm_routed.dcp" "$run/artifacts/rm_partial.bit" "$run/artifacts/rm_partial.bit.bin" "$run/main.json" "$p4info_file" "$driver_install/lib/libvitisnetp4drv.a" "$driver_install/lib/libvitisnetp4drv.so" "$driver_install/include/vitis_net_p4_core_defs.h" "$tools/table_info" "$tools/table_reset" "$tools/table_api_test"; do test -s "$f"; done
(cd "$run" && { printf '%s\0' artifact.env p4-source.p4 main.json runtime-config.env; find artifacts reports p4info software/driver/lib software/driver/include software/table-tools -type f ! -path '*/build/*' -print0; } | sort -z | xargs -0 sha256sum >SHA256SUMS)
printf 'SUCCESS\n' >"$run/SUCCESS"
