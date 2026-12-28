#!/usr/bin/env bash
set -euo pipefail

[[ $# == 3 ]] || { echo "usage: $0 HARDWARE_ABI_DESCRIPTOR VERIFY_SCRIPT OUTPUT_DIR" >&2; exit 2; }
descriptor=$(realpath "$1"); verifier=$(realpath "$2"); output=$(realpath -m "$3")
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
[[ ! -e $output ]] || { echo "refusing to overwrite output: $output" >&2; exit 1; }
tmp=$(mktemp); trap 'rm -f -- "$tmp"' EXIT
"$verifier" "$descriptor" "$tmp" >/dev/null

get_one() {
  local key=$1
  sed -n "s/^${key}=//p" "$descriptor"
}
hardware_abi=$(get_one hardware_abi); generation=$(get_one pl_generation)
gem0_control=$(get_one gem0_control_base); gem0_status=$(get_one gem0_fifo_status_base)
gem0_config=$(get_one gem0_pause_config_base); gem1_control=$(get_one gem1_control_base)
gem1_status=$(get_one gem1_fifo_status_base); gem1_config=$(get_one gem1_pause_config_base)

mkdir -p "$output"
sed \
  -e "s/readonly expected_generation=0x07d50003/readonly expected_generation=$generation/" \
  -e "s#echo 0xA0003000#echo $gem0_control#" \
  -e "s#echo 0xA0004000#echo $gem0_status#" \
  -e "s#echo 0xA0005000#echo $gem0_config#" \
  -e "s#echo 0xA0006000#echo $gem1_control#" \
  -e "s#echo 0xA0007000#echo $gem1_status#" \
  -e "s#echo 0xA0008000#echo $gem1_config#" \
  "$here/common_07d5k.sh" >"$output/common_07d5k.sh"

apply_patch_marker='require_linux_abi()'
cat >>"$output/common_07d5k.sh" <<EOF

readonly expected_hardware_abi=$hardware_abi
require_linux_abi() {
  local property=\${P4FAB_DT_ROOT:-/proc/device-tree}/p4fab,hardware-abi actual
  [[ -r \$property ]] || die 'Linux DT hardware ABI identity is missing'
  actual=\$(tr -d '\\000' <"\$property")
  [[ \$actual == "\$expected_hardware_abi" ]] || die 'Linux DT hardware ABI mismatch'
}
EOF
grep -Fq "$apply_patch_marker" "$output/common_07d5k.sh"

for name in prepare_only_07d5k.sh apply_only_07d5k.sh rearm_only_07d5k.sh audit_snapshot_07d5k.sh; do
  install -m 0755 "$here/$name" "$output/$name"
done

# PREPARE is deliberately CSR-free.  All operations that read PL CSR first
# prove that the running Linux DT belongs to this generated helper.
sed -i '/gem=$1; quantum=/a require_linux_abi' "$output/apply_only_07d5k.sh"
sed -i '/gem=$1; require_both_roles;/i require_linux_abi' "$output/rearm_only_07d5k.sh"
sed -i '/require_manager_operating/a require_linux_abi' "$output/audit_snapshot_07d5k.sh"

cat >"$output/hardware-abi.env" <<EOF
hardware_abi=$hardware_abi
pl_generation=$generation
gem0_control_base=$gem0_control
gem0_fifo_status_base=$gem0_status
gem0_pause_config_base=$gem0_config
gem1_control_base=$gem1_control
gem1_fifo_status_base=$gem1_status
gem1_pause_config_base=$gem1_config
descriptor_sha256=$(sha256sum "$descriptor" | awk '{print $1}')
EOF
(cd "$output" && sha256sum common_07d5k.sh prepare_only_07d5k.sh apply_only_07d5k.sh \
  rearm_only_07d5k.sh audit_snapshot_07d5k.sh hardware-abi.env >SHA256SUMS)
echo "LIFECYCLE_HELPER_RENDER_PASS output=$output hardware_abi=$hardware_abi"
