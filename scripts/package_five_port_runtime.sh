#!/usr/bin/env bash
set -euo pipefail

[[ $# == 3 ]] || { echo "usage: $0 PROJECT_ROOT FIVE_PORT_BUILD_DIR OUTPUT_DIR" >&2; exit 2; }
project_root=$(realpath "$1")
build_dir=$(realpath "$2")
out_dir=$3
generation=${P4FAB_GENERATION:?P4FAB_GENERATION is required}
[[ $generation =~ ^0x[0-9A-Fa-f]{8}$ ]] || { echo "invalid generation: $generation" >&2; exit 2; }
fit_configuration=${P4FAB_FIT_CONFIGURATION:-conf-1}
package_revision=${P4FAB_PACKAGE_REVISION:-10}

p4_dir="$build_dir/../p4"
p4_ip="$p4_dir/vivado_project/ip/vitis_net_p4_core"
software="$build_dir/../software"
bit="$build_dir/artifacts/p4fab_five_port.bit"
xsa="$build_dir/artifacts/p4fab_five_port.xsa"
runtime_src="$project_root/runtime/five_port"
hardware_abi="$project_root/linux-platform/manifests/hardware-abi.env"
hardware_abi_name=$(sed -n 's/^hardware_abi=//p' "$hardware_abi")
[[ -n $hardware_abi_name ]] || { echo "missing hardware_abi in $hardware_abi" >&2; exit 1; }
if [[ $hardware_abi_name == *1mib* ]]; then
  gem0_control_base=0xA0101000; gem0_fifo_status_base=0xA0102000; gem0_pause_config_base=0xA0103000
  gem1_control_base=0xA0104000; gem1_fifo_status_base=0xA0105000; gem1_pause_config_base=0xA0106000
  vnp4_base=0xA0000000; vnp4_range=0x100000; stats_base=0xA0100000; stats_range=0x1000
else
  gem0_control_base=0xA0003000; gem0_fifo_status_base=0xA0004000; gem0_pause_config_base=0xA0005000
  gem1_control_base=0xA0006000; gem1_fifo_status_base=0xA0007000; gem1_pause_config_base=0xA0008000
  vnp4_base=0xA0000000; vnp4_range=0x2000; stats_base=0xA0002000; stats_range=0x1000
fi
stats="$software/statistics-tools/p4fab-stats"
stats_abi="$software/statistics-tools/statistics-abi.env"
raw_p4info="$p4_dir/p4info/p4fab.p4info.json"

for f in "$bit" "$xsa" "$p4_ip/main.json" "$raw_p4info" \
  "$software/table-tools/table_info" "$software/table-tools/table_reset" \
  "$software/table-tools/table_api_test" "$software/driver/lib/libvitisnetp4drv.a" \
  "$software/driver/include/vitis_net_p4_core_defs.h" "$p4_dir/runtime-config.env" \
  "$stats" "$stats_abi" "$hardware_abi"; do
  [[ -f $f && ! -L $f ]] || { echo "missing package input: $f" >&2; exit 1; }
done

# 08-5o-7: VNP4's own P4Info generator never emits the standard P4Runtime
# matchType for a table key declared with the `field_mask` match_kind (see
# OPTIONAL_IMPLEMENTATION_ANALYSIS.md / METADATA_CONVERSION.md); it emits the
# vendor extension `"otherMatchType": "field_mask"` instead. The Server's own
# `normalize-p4info` subcommand (patches 0025, 0027) performs this same
# conversion and additionally validates malformed inputs, but this packaging
# path must keep working without a built Server binary (it also runs for
# serverless/hardware-only deployments), so the narrow single-purpose
# transform is reproduced here with jq instead of shelling out to vnp4rs.
# This block changes nothing for a P4Info with no field_mask field: the raw
# compiler output is used as-is, byte for byte, exactly as before this round.
#
# 08-5o-7a: only the two checks that gate the conversion itself (type of
# matchType/otherMatchType when present, and matchType/otherMatchType
# coexistence) are mirrored here from patch 0027's normalize_value(), so
# this jq-only guard rejects the same malformed inputs the Server's own
# loader would reject rather than silently passing them through. Broader,
# conversion-unrelated P4Info validity (e.g. an unrecognized standalone
# matchType, or a field declaring neither key) is intentionally left to the
# Server's own P4Info loader at load time -- duplicating that here would
# make this jq block and normalize_value() a second, drift-prone copy of
# the same validator instead of a narrow, single-purpose mirror of it.
p4info_for_packaging="$raw_p4info"
p4info_normalized=0
if jq -e '[.tables[]?.matchFields[]? | select(has("otherMatchType") and .otherMatchType == "field_mask")] | length > 0' \
  "$raw_p4info" >/dev/null; then
  if jq -e '[.tables[]?.matchFields[]? | select((has("matchType") and (.matchType | type) != "string") or (has("otherMatchType") and (.otherMatchType | type) != "string"))] | length > 0' \
    "$raw_p4info" >/dev/null; then
    echo "raw P4Info has a match field with a non-string matchType or otherMatchType: $raw_p4info" >&2
    exit 1
  fi
  if jq -e '[.tables[]?.matchFields[]? | select(has("matchType") and has("otherMatchType"))] | length > 0' \
    "$raw_p4info" >/dev/null; then
    echo "raw P4Info has a match field declaring both matchType and otherMatchType: $raw_p4info" >&2
    exit 1
  fi
  normalized_p4info="$build_dir/p4fab.p4info.normalized.json"
  jq '.tables |= map(.matchFields |= map(
        if has("otherMatchType") and .otherMatchType == "field_mask"
        then del(.otherMatchType) | .matchType = "OPTIONAL"
        else . end))' \
    "$raw_p4info" > "$normalized_p4info"
  p4info_for_packaging="$normalized_p4info"
  p4info_normalized=1
fi
stats_verification=$(mktemp)
trap 'rm -f -- "$stats_verification"' EXIT INT TERM HUP
"$project_root/scripts/verify_statistics_abi.sh" "$stats" "$stats_abi" "$stats_verification" >/dev/null
# The bitstream must come from the statistics RTL of this source, not from an older build.
"$project_root/scripts/statistics_rtl_identity.sh" verify "$project_root" "$bit" "$build_dir/reports/statistics_rtl_identity.txt" >/dev/null
"$project_root/linux-platform/scripts/verify-hardware-abi.sh" "$hardware_abi" "$build_dir/hardware-abi-verification.txt" >/dev/null
"$project_root/scripts/check_platform_compatibility.sh" >/dev/null
"$project_root/scripts/verify_fpga_abi.py" "$xsa" "$hardware_abi" "$project_root/linux-platform/manifests/csr-register-layout.tsv" \
  "$project_root" "$build_dir/fpga-abi-verification.txt" >/dev/null
[[ $(sed -n 's/^pl_generation=//p' "$hardware_abi") == "$generation" ]]
[[ $(sed -n 's/^fit_configuration=//p' "$hardware_abi") == "$fit_configuration" ]]

mkdir -p "$out_dir"
VIVADO_SETTINGS=${VIVADO_SETTINGS:-} BOOTGEN=${BOOTGEN:-bootgen} \
P4FAB_PACKAGE_REVISION=$package_revision \
P4FAB_SOURCE_COMMIT=${P4FAB_SOURCE_COMMIT:?} \
P4FAB_VERILOG_ETHERNET_COMMIT=${P4FAB_VERILOG_ETHERNET_COMMIT:?} \
P4FAB_VIVADO_VERSION=2026.1 P4FAB_VNP4_VERSION=2.5 \
"$project_root/scripts/package_runtime.sh" \
  "$bit" "$xsa" "$p4_ip/main.json" "$p4info_for_packaging" \
  "$software/table-tools/table_info" "$software/table-tools/table_reset" \
  "$software/table-tools/table_api_test" "$stats" "$project_root/p4/main.p4" \
  "$software/driver/lib/libvitisnetp4drv.a" "$software/driver/include/vitis_net_p4_core_defs.h" \
  "$p4_dir/runtime-config.env" "$vnp4_base" "$vnp4_range" "$stats_base" "$stats_range" "$out_dir"

# 08-5o-7: $out_dir/p4fab.p4info.json (just installed above by
# package_runtime.sh) is always what the package ships and what this
# Server loads -- the field_mask-normalized form when normalization ran.
# Keep the as-compiled raw VNP4 output alongside it under a distinct name
# whenever the two differ, so the original is never lost nor confused with
# the normalized file that downstream tooling/manifest fields describe.
if [[ $p4info_normalized == 1 ]]; then
  cp "$raw_p4info" "$out_dir/p4fab.p4info.json.as-compiled"
fi

# Replace the legacy three-endpoint topology fields emitted by the shared
# packager; retaining duplicate keys would make consumers order-dependent.
awk '!/^(endpoint_count|explicit_drop_p4_port|p4_port_[^=]+|statistics_slot_[^=]+|unimplemented_p4_ports)=/' \
  "$out_dir/runtime-manifest" > "$out_dir/runtime-manifest.tmp"
mv "$out_dir/runtime-manifest.tmp" "$out_dir/runtime-manifest"

mkdir -p "$out_dir/runtime-helper"
source_epoch=${P4FAB_SOURCE_DATE_EPOCH:-$(git -C "$project_root" show -s --format=%ct "$P4FAB_SOURCE_COMMIT")}
[[ $source_epoch =~ ^[0-9]+$ ]]

firmware_sha=$(sha256sum "$out_dir/p4fab_kr260.bit.bin" | cut -d' ' -f1)
# Source helper names are retained as validated development provenance.  The
# distributed RC3 package exposes stable, development-number-free names.
for mapping in \
  common_07d5k.sh:common.sh \
  apply_only_07d5k.sh:apply.sh \
  rearm_only_07d5k.sh:rearm.sh \
  prepare_only_07d5k.sh:prepare.sh \
  audit_snapshot_07d5k.sh:audit.sh \
  wait_management_07d5k.sh:wait-management.sh; do
  source_name=${mapping%%:*}
  name=${mapping#*:}
  helper="$runtime_src/$source_name"
  sed -e "s/0x07d50003/$generation/g" \
      -e "s#xilinx/07d5k/p4fab_07d5j_gem1_xpm_4k.bit.bin#xilinx/five-port/p4fab_kr260.bit.bin#g" \
      -e "s/e983a6187b914317fa1c998221d460363391183f350b3c22617202a9cb567ac1/$firmware_sha/g" \
      -e 's/common_07d5k\.sh/common.sh/g' \
      -e 's/apply_only_07d5k\.sh/apply.sh/g' \
      -e 's/rearm_only_07d5k\.sh/rearm.sh/g' \
      -e 's/prepare_only_07d5k\.sh/prepare.sh/g' \
      -e "s/0xA0003000/$gem0_control_base/g" \
      -e "s/0xA0004000/$gem0_fifo_status_base/g" \
      -e "s/0xA0005000/$gem0_pause_config_base/g" \
      -e "s/0xA0006000/$gem1_control_base/g" \
      -e "s/0xA0007000/$gem1_fifo_status_base/g" \
      -e "s/0xA0008000/$gem1_pause_config_base/g" \
      "$helper" > "$out_dir/runtime-helper/$name"
  chmod 0755 "$out_dir/runtime-helper/$name"
  bash -n "$out_dir/runtime-helper/$name"
done

# Fail closed if a 1 MiB package accidentally contains the legacy 8 KiB GEM
# management CSR addresses.  The source helpers retain legacy defaults for
# the old ABI, so this check must be performed on the generated files.
if [[ $hardware_abi_name == *1mib* ]]; then
  if grep -R -n -E '0xA000(3000|4000|5000|6000|7000|8000)' "$out_dir/runtime-helper"; then
    echo "generated runtime helper contains legacy 8 KiB GEM CSR address" >&2
    exit 1
  fi
  grep -R -q '0xA0101000' "$out_dir/runtime-helper/common.sh"
  grep -R -q '0xA0104000' "$out_dir/runtime-helper/common.sh"
fi

p4_sha=$(sha256sum "$project_root/p4/main.p4" | cut -d' ' -f1)
xci_sha=$(sha256sum "$p4_ip/vitis_net_p4_core.xci" | cut -d' ' -f1)
# Hashed from the installed package file (post-normalization when
# applicable), not the raw compiler output, so this identity always matches
# what the package actually ships and what the manifest/package_id below
# describe -- the same integrity property as every other *_sha in this file.
p4info_sha=$(sha256sum "$out_dir/p4fab.p4info.json" | cut -d' ' -f1)
source "$p4_dir/provenance.env"
cp "$project_root/p4/main.p4" "$out_dir/main.p4"
cp "$p4_dir/provenance.env" "$out_dir/p4-provenance.env"
cp "$hardware_abi" "$out_dir/hardware-abi.env"
cp "$stats_abi" "$out_dir/statistics-abi.env"
if [[ $hardware_abi_name == *1mib* ]]; then
  target_config=${P4FAB_TARGET_CONFIG:?P4FAB_TARGET_CONFIG is required for 1 MiB format-5 packaging}
  [[ -f $target_config && ! -L $target_config && -s $target_config ]] || { echo "missing target config: $target_config" >&2; exit 1; }
  python3 - "$target_config" <<'PY'
import json, sys
path = sys.argv[1]
try:
    value = json.load(open(path, encoding="utf-8"))
except Exception as exc:
    raise SystemExit(f"invalid TargetConfig JSON: {path}: {exc}")
if not isinstance(value, dict):
    raise SystemExit("invalid TargetConfig JSON: top level must be an object")
if not any(key in value for key in ("TargetConfig", "targetConfig", "tables", "TableList", "TableListPtr", "ActionList", "ActionListPtr")):
    raise SystemExit("invalid TargetConfig JSON: missing target configuration structure")
PY
  cp "$target_config" "$out_dir/target-config.json"
fi
hardware_abi_sha=$(sha256sum "$hardware_abi" | cut -d' ' -f1)
statistics_abi_sha=$(sha256sum "$stats_abi" | cut -d' ' -f1)
statistics_source_identity=$(sed -n 's/^statistics_source_identity=//p' "$stats_abi")
statistics_executable_sha=$(sed -n 's/^statistics_executable_sha256=//p' "$stats_abi")
cat >> "$out_dir/runtime-manifest" <<EOF
pl_generation=$generation
hardware_abi=$hardware_abi_name
hardware_abi_descriptor_sha256=$hardware_abi_sha
statistics_abi_version=five-port-v2
statistics_abi_descriptor_sha256=$statistics_abi_sha
statistics_source_identity=$statistics_source_identity
statistics_executable_sha256=$statistics_executable_sha
statistics_port_count=5
statistics_counter_count=22
statistics_recirc_drop_packets_offset=0x008
csr_abi=dual-gem-datapath-v1
p4_generation_identity=$p4_sha
p4_input_identity=$p4_input_identity
p4_compile_identity=$p4_compile_identity
vnp4_xci_sha256=$xci_sha
p4info_identity_sha256=$p4info_sha
p4info_field_mask_normalized=$p4info_normalized
endpoint_count=5
explicit_drop_p4_port=0
p4_port_j10a=1
p4_port_j10b=2
p4_port_j10c=4
p4_port_j10d=8
p4_port_cpu_gem2=256
fabric_port_j10a=1
fabric_port_j10b=2
fabric_port_j10c=4
fabric_port_j10d=8
fabric_port_cpu_gem2=256
gem0_role=datapath
gem1_role=datapath
gem2_role=normal-macb-cpu-port
gem0_control_base=$gem0_control_base
gem0_fifo_status_base=$gem0_fifo_status_base
gem0_pause_config_base=$gem0_pause_config_base
gem1_control_base=$gem1_control_base
gem1_fifo_status_base=$gem1_fifo_status_base
gem1_pause_config_base=$gem1_pause_config_base
handshake_abi=ready-idle-alive-v1
bootstrap_handshake=0x6
run_handshake=0x7
statistics_slot_j10b=0
statistics_slot_j10a=1
statistics_slot_cpu_gem2=2
statistics_slot_j10c=3
statistics_slot_j10d=4
unimplemented_p4_ports=16,32,64,128
fit_configuration=$fit_configuration
source_date_epoch=$source_epoch
EOF

if [[ $hardware_abi_name == *1mib* ]]; then
  bit_sha=$(sha256sum "$out_dir/p4fab_kr260.bit.bin" | cut -d' ' -f1)
  target_sha=$(sha256sum "$out_dir/target-config.json" | cut -d' ' -f1)
  abi_sha=$(sha256sum "$out_dir/hardware-abi.env" | cut -d' ' -f1)
  canonical=$(printf 'p4fab-runtime-identity-v2\nbitstream_sha256=%s\np4info_sha256=%s\nmain_json_sha256=%s\ntarget_config_sha256=%s\nabi_descriptor_sha256=%s\n' \
    "$bit_sha" "$p4info_sha" "$(sha256sum "$out_dir/main.json" | cut -d' ' -f1)" "$target_sha" "$abi_sha" | sha256sum | cut -d' ' -f1)
  awk -v pkg="$canonical-r$package_revision" -v tc="$target_sha" 'BEGIN{} /^format_version=/{print "format_version=5"; next} /^package_id=/{print "package_id=" pkg; next} /^target_config_sha256=/{print "target_config_sha256=" tc; next} {print}' "$out_dir/runtime-manifest" > "$out_dir/runtime-manifest.tmp"
  mv "$out_dir/runtime-manifest.tmp" "$out_dir/runtime-manifest"
  cat >> "$out_dir/runtime-manifest" <<EOF
matching_identity_version=2
matching_package_id=$canonical-r$package_revision
identity_input_order=bitstream_sha256,p4info_sha256,main_json_sha256,target_config_sha256,abi_descriptor_sha256
identity_algorithm=SHA-256
target_config_file=target-config.json
EOF
fi

# The platform this package needs.  The installers compare it again; see verify_platform_contract.py.
for k in platform_version csr_register_layout_sha256 kernel_release kernel_build; do
  sed -n "s/^$k=/required_$k=/p" "$project_root/config/platform-compatibility.env"
done >> "$out_dir/runtime-manifest"

# Without SHA256SUMS no installer accepts the directory, so a mismatch leaves no usable package.
"$project_root/scripts/verify_platform_contract.py" build --manifest "$out_dir/runtime-manifest" \
  --compat "$project_root/config/platform-compatibility.env" --descriptor "$hardware_abi" \
  --layout "$project_root/linux-platform/manifests/csr-register-layout.tsv"
( cd "$out_dir"; find . -type f ! -name SHA256SUMS ! -name .complete -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS; sha256sum -c SHA256SUMS )
"$project_root/scripts/verify_runtime_statistics.sh" "$out_dir" "$build_dir/runtime-statistics-verification.txt" >/dev/null
touch "$out_dir/.complete"
echo "FIVE_PORT_RUNTIME_PACKAGE_PASS generation=$generation p4=$p4_sha"
