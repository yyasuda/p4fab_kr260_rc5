#!/usr/bin/env bash
set -euo pipefail

# Read-only snapshot.  Every PL offset below is taken from the RTL read decode
# or from the validated 07d-3 lifecycle helper.  Do not replace these lists by
# a continuous address scan.
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [[ -r $here/common_07d5k.sh ]]; then
  source "$here/common_07d5k.sh"
elif [[ -r /tmp/07d5k_runtime/common_07d5k.sh ]]; then
  source /tmp/07d5k_runtime/common_07d5k.sh
else
  echo 'ERROR: common_07d5k.sh not found' >&2
  exit 1
fi

require_root
require_kernel
require_management
require_manager_operating
require_both_roles

readonly status_offsets=(
  0x00 # aggregate status
  0x08 # XON issue count
  0x10 # TX completion confirm count
  0x14 # AXI error count
  0x18 # AXI timeout count
  0x1c # completion timeout count
)
readonly config_offsets=(
  0x0c # config status
  0x14 # active XOFF
  0x18 # active XON
  0x1c # active refresh
  0x20 # generation
  0x24 # APPLY count
)

read_named_offsets() {
  local base=$1 kind=$2 offset address value
  local -n offsets=$3
  for offset in "${offsets[@]}"; do
    address=$(printf '0x%X' "$((base + offset))")
    value=$(rd32 "$address")
    printf '%s[%#04x]@%s=%s\n' "$kind" "$offset" "$address" "$value"
  done
}

printf 'kernel_release=%s\n' "$(uname -r)"
printf 'kernel_version=%s\n' "$(cat /proc/version)"
printf 'fpga_manager=%s\n' "$(line "$manager/state")"

for gem in gem0 gem1; do
  mac=$(gem_mac_base "$gem")
  hs=$(gem_handshake "$gem")
  status=$(gem_status "$gem")
  config=$(gem_config "$gem")
  printf '===%s===\n' "$gem"
  printf 'lifecycle=%s\n' "$(line "$(gem_gate "$gem")")"
  printf 'pause_config=%s\n' "$(line "$(gem_pause_cfg "$gem")")"
  printf 'handshake=%s\n' "$(rd32 "$hs")"
  printf 'ncr=%s\n' "$(rd32 "$mac")"
  printf 'ncfgr=%s\n' "$(rd32 "$(printf '0x%X' "$((mac + 4))")")"
  printf 'extfifo=%s\n' "$(rd32 "$(printf '0x%X' "$((mac + 0x4c))")")"
  read_named_offsets "$status" status status_offsets
  read_named_offsets "$config" config config_offsets
done

printf 'phy4=%s\n' "$(line /sys/bus/mdio_bus/devices/ff0c0000.ethernet-ffffffff:04/phy_id)"
printf 'phy8=%s\n' "$(line /sys/bus/mdio_bus/devices/ff0c0000.ethernet-ffffffff:08/phy_id)"
ip -br link show eth2
