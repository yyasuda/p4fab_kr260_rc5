#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 17 ]]; then
  echo "usage: $0 <input.bit> <input.xsa> <main.json> <p4info.json> <table_info> <table_reset> <table_api_test> <p4fab-stats> <main.p4> <driver.a> <target-defs.h> <runtime-config.env> <vnp4-base> <vnp4-range> <stats-base> <stats-range> <output-directory>" >&2
  exit 2
fi

bit_file=$(realpath "$1")
xsa_file=$(realpath "$2")
main_json=$(realpath "$3")
p4info_json=$(realpath "$4")
table_info=$(realpath "$5")
table_reset=$(realpath "$6")
table_api_test=$(realpath "$7")
stats_tool=$(realpath "$8")
p4_source=$(realpath "$9")
driver_lib=$(realpath "${10}")
target_defs=$(realpath "${11}")
runtime_config=$(realpath "${12}")
phys_base=${13}
platform_range=${14}
stats_base=${15}
stats_range=${16}
out_dir=${17}
bootgen=${BOOTGEN:-bootgen}
install_helper=$(realpath "$(dirname -- "${BASH_SOURCE[0]}")/../target/p4fab-load")
package_revision=${P4FAB_PACKAGE_REVISION:-1}
source_commit=${P4FAB_SOURCE_COMMIT:-}
verilog_ethernet_commit=${P4FAB_VERILOG_ETHERNET_COMMIT:-}
vivado_version=${P4FAB_VIVADO_VERSION:-}
vnp4_version=${P4FAB_VNP4_VERSION:-}

[[ "$package_revision" =~ ^[1-9][0-9]*$ ]] || { echo "invalid package revision" >&2; exit 2; }
for value in "$source_commit" "$verilog_ethernet_commit"; do
  [[ "$value" =~ ^[0-9a-f]{40}$ ]] || { echo "invalid source commit identity: $value" >&2; exit 2; }
done
[[ -n "$vivado_version" && -n "$vnp4_version" ]] || { echo "missing Vivado/VNP4 version" >&2; exit 2; }

for input in "$bit_file" "$xsa_file" "$main_json" "$p4info_json" "$table_info" \
             "$table_reset" "$table_api_test" "$stats_tool" "$p4_source" "$driver_lib" "$target_defs" \
             "$runtime_config"; do
  [[ -f "$input" && ! -L "$input" ]] || { echo "invalid package input: $input" >&2; exit 2; }
done
[[ -f "$install_helper" && ! -L "$install_helper" ]] || { echo "invalid install helper" >&2; exit 2; }
for tool in install mktemp realpath sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing package tool: $tool" >&2; exit 2; }
done

if ! command -v "$bootgen" >/dev/null 2>&1; then
  if [[ -n "${VIVADO_SETTINGS:-}" && -r "${VIVADO_SETTINGS}" ]]; then
    # shellcheck disable=SC1090
    source "${VIVADO_SETTINGS}"
  fi
fi
command -v "$bootgen" >/dev/null 2>&1 || { echo "bootgen not found" >&2; exit 1; }

mkdir -p "$out_dir"
tmp_dir=$(mktemp -d "${out_dir}.tmp.XXXXXX")
cleanup() {
  rm -f -- "$tmp_dir/p4fab_kr260.bif" "$tmp_dir/p4fab_kr260.bit.bin"
  rmdir -- "$tmp_dir" 2>/dev/null || true
}
trap cleanup EXIT INT TERM HUP

printf 'all:\n{\n  [destination_device=pl] %s\n}\n' "$bit_file" > "$tmp_dir/p4fab_kr260.bif"
"$bootgen" -arch zynqmp -image "$tmp_dir/p4fab_kr260.bif" -w -o "$tmp_dir/p4fab_kr260.bit.bin"
test -s "$tmp_dir/p4fab_kr260.bit.bin"

install -m 0644 "$tmp_dir/p4fab_kr260.bit.bin" "$out_dir/p4fab_kr260.bit.bin"
install -m 0644 "$xsa_file" "$out_dir/p4fab_kr260.xsa"
install -m 0644 "$main_json" "$out_dir/main.json"
install -m 0644 "$p4info_json" "$out_dir/p4fab.p4info.json"
install -m 0755 "$table_info" "$out_dir/table_info"
install -m 0755 "$table_reset" "$out_dir/table_reset"
install -m 0755 "$table_api_test" "$out_dir/table_api_test"
install -m 0755 "$stats_tool" "$out_dir/p4fab-stats"
install -m 0644 "$driver_lib" "$out_dir/libvitisnetp4drv.a"
install -m 0644 "$target_defs" "$out_dir/vitis_net_p4_core_defs.h"
install -m 0644 "$runtime_config" "$out_dir/runtime-config.env"
install -m 0755 "$install_helper" "$out_dir/p4fab-load"

source_bit_sha=$(sha256sum "$bit_file"); source_bit_sha=${source_bit_sha%% *}
xsa_sha=$(sha256sum "$xsa_file"); xsa_sha=${xsa_sha%% *}
bit_sha=$(sha256sum "$out_dir/p4fab_kr260.bit.bin"); bit_sha=${bit_sha%% *}
main_sha=$(sha256sum "$out_dir/main.json"); main_sha=${main_sha%% *}
p4info_sha=$(sha256sum "$out_dir/p4fab.p4info.json"); p4info_sha=${p4info_sha%% *}
info_sha=$(sha256sum "$out_dir/table_info"); info_sha=${info_sha%% *}
reset_sha=$(sha256sum "$out_dir/table_reset"); reset_sha=${reset_sha%% *}
api_test_sha=$(sha256sum "$out_dir/table_api_test"); api_test_sha=${api_test_sha%% *}
stats_sha=$(sha256sum "$out_dir/p4fab-stats"); stats_sha=${stats_sha%% *}
p4_sha=$(sha256sum "$p4_source"); p4_sha=${p4_sha%% *}
driver_sha=$(sha256sum "$driver_lib"); driver_sha=${driver_sha%% *}
defs_sha=$(sha256sum "$target_defs"); defs_sha=${defs_sha%% *}
runtime_config_sha=$(sha256sum "$runtime_config"); runtime_config_sha=${runtime_config_sha%% *}
generation_id=$bit_sha
package_id=${generation_id}-r${package_revision}

cat > "$out_dir/runtime-manifest" <<EOF
format_version=4
generation_id=$generation_id
package_revision=$package_revision
package_id=$package_id
source_commit=$source_commit
verilog_ethernet_commit=$verilog_ethernet_commit
vivado_version=$vivado_version
vnp4_version=$vnp4_version
source_bitstream_sha256=$source_bit_sha
xsa_sha256=$xsa_sha
runtime_image_sha256=$bit_sha
p4_source_sha256=$p4_sha
bitstream_sha256=$bit_sha
main_json_sha256=$main_sha
p4info_sha256=$p4info_sha
driver_library_sha256=$driver_sha
target_config_sha256=$defs_sha
runtime_config_sha256=$runtime_config_sha
table_info_sha256=$info_sha
table_reset_sha256=$reset_sha
table_api_test_sha256=$api_test_sha
statistics_tool_sha256=$stats_sha
vnp4_physical_base=$phys_base
vnp4_platform_aperture=$platform_range
statistics_physical_base=$stats_base
statistics_platform_aperture=$stats_range
endpoint_count=3
p4_port_j10b=0
p4_port_j10a=1
p4_port_cpu_gem2=7
statistics_slot_j10b=0
statistics_slot_j10a=1
statistics_slot_cpu_gem2=2
unimplemented_p4_ports=2-6,8-510
explicit_drop_p4_port=511
EOF

(
  cd "$out_dir"
  sha256sum p4fab_kr260.bit.bin p4fab_kr260.xsa main.json p4fab.p4info.json \
    libvitisnetp4drv.a vitis_net_p4_core_defs.h runtime-config.env \
    table_info table_reset table_api_test p4fab-stats p4fab-load runtime-manifest > SHA256SUMS
  sha256sum --check --strict SHA256SUMS
)
echo "P4FAB_RUNTIME_PACKAGE_PASS generation=$generation_id package=$package_id directory=$out_dir"
