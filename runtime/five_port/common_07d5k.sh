#!/usr/bin/env bash

readonly expected_release=6.8.0-1035-xilinx-p4fab-rc52
readonly expected_build=40
readonly expected_generation=0x07d50003
readonly expected_firmware_sha256=e983a6187b914317fa1c998221d460363391183f350b3c22617202a9cb567ac1
readonly firmware_rel=xilinx/07d5k/p4fab_07d5j_gem1_xpm_4k.bit.bin
readonly firmware=/lib/firmware/$firmware_rel
readonly manager=/sys/class/fpga_manager/fpga0
readonly mgmt_iface=${MGMT_IFACE:-}
readonly management_wait_seconds=${MANAGEMENT_WAIT_SECONDS:-180}

die() { echo "ERROR: $*" >&2; exit 1; }
line() { local value; IFS= read -r value < "$1" || die "read failed: $1"; printf '%s\n' "$value"; }
rd32() { busybox devmem "$1" 32; }
require_root() { [[ $EUID -eq 0 ]] || die 'run as root'; }
require_kernel() {
  [[ $(uname -r) == "$expected_release" ]] || die 'kernel release mismatch'
  [[ $(cat /proc/version) == *"$expected_release"*"#$expected_build "* ]] || die 'kernel build mismatch'
}
require_management() { [[ -n $mgmt_iface ]] || die 'MGMT_IFACE is not set'; [[ $(line "/sys/class/net/$mgmt_iface/carrier") == 1 ]] || die 'USB management carrier down'; }
wait_for_management() {
  local timeout_s=${1:-$management_wait_seconds} elapsed=0
  [[ $timeout_s =~ ^[1-9][0-9]*$ ]] || die 'management wait must be a positive integer'
  [[ -n $mgmt_iface ]] || die 'MGMT_IFACE is not set'
  while (( elapsed < timeout_s )); do
    if [[ -r /sys/class/net/$mgmt_iface/carrier ]] &&
       [[ $(line "/sys/class/net/$mgmt_iface/carrier") == 1 ]] &&
       systemctl is-active --quiet ssh; then
      return 0
    fi
    sleep 1
    ((elapsed += 1))
  done
  die "USB management/SSH did not recover within ${timeout_s}s"
}
require_manager_operating() { [[ $(line "$manager/state") == operating ]] || die 'FPGA Manager not operating'; }
require_generation_value() {
  local actual=$1
  [[ $actual =~ ^0[xX][0-9a-fA-F]{8}$ ]] || die 'invalid generation readback'
  (( actual == expected_generation )) || die 'generation mismatch'
}
require_generation_readback() {
  local readback=$1 token value= count=0
  for token in $readback; do
    if [[ $token == generation=* ]]; then
      value=${token#generation=}
      ((count += 1))
    fi
  done
  (( count == 1 )) || die 'missing or duplicate generation readback'
  require_generation_value "$value"
}
gem_device() { case $1 in gem0) echo /sys/bus/platform/devices/ff0b0000.ethernet;; gem1) echo /sys/bus/platform/devices/ff0c0000.ethernet;; *) die 'device must be gem0 or gem1';; esac; }
gem_mac_base() { case $1 in gem0) echo 0xFF0B0000;; gem1) echo 0xFF0C0000;; *) die 'device must be gem0 or gem1';; esac; }
gem_handshake() { case $1 in gem0) echo 0xA0003000;; gem1) echo 0xA0006000;; *) die 'device must be gem0 or gem1';; esac; }
gem_status() { case $1 in gem0) echo 0xA0004000;; gem1) echo 0xA0007000;; *) die 'device must be gem0 or gem1';; esac; }
gem_config() { case $1 in gem0) echo 0xA0005000;; gem1) echo 0xA0008000;; *) die 'device must be gem0 or gem1';; esac; }
gem_gate() { echo "$(gem_device "$1")/external_fifo_reload"; }
gem_pause_cfg() { echo "$(gem_device "$1")/external_fifo_pause_config"; }

require_datapath_role() {
  local gem=$1 dev gate cfg ncr ncfgr ext
  dev=$(gem_device "$gem"); gate=$(gem_gate "$gem"); cfg=$(gem_pause_cfg "$gem")
  [[ -e $gate && -e $cfg ]] || die "$gem DATAPATH sysfs is missing"
  ncr=$(rd32 "$(gem_mac_base "$gem")"); ncfgr=$(rd32 "$(printf '0x%X' $(( $(gem_mac_base "$gem") + 4 )))")
  ext=$(rd32 "$(printf '0x%X' $(( $(gem_mac_base "$gem") + 0x4c )))")
  (( (ncfgr & 0x00822010) == 0x00822010 )) || die "$gem CAF/PAE/DRFCS/DCPF mismatch"
  if [[ $gem == gem0 ]]; then
    (( (ncfgr & 0x08000800) == 0x08000800 )) || die 'GEM0 SGMIIEN/PCSSEL mismatch'
  fi
  (( (ext & 1) == 1 )) || die "$gem External FIFO select is off"
  (( (ncr & 0x10) == 0x10 )) || die "$gem MPE is off"
}
require_both_roles() {
  require_datapath_role gem0
  require_datapath_role gem1
  [[ $(line /sys/bus/mdio_bus/devices/ff0c0000.ethernet-ffffffff:04/phy_id) == 0x2000a231 ]] || die 'PHY@4 identity mismatch'
  [[ $(line /sys/bus/mdio_bus/devices/ff0c0000.ethernet-ffffffff:08/phy_id) == 0x2000a231 ]] || die 'PHY@8 identity mismatch'
}
require_bootstrap() {
  local gem=$1
  [[ $(line "$(gem_gate "$gem")") == bootstrap ]] || die "$gem is not BOOTSTRAP"
  (( ($(rd32 "$(gem_mac_base "$gem")") & 0xc) == 0 )) || die "$gem RE/TE is on"
}
require_loaded_identity() {
  local gem=$1 csr config
  csr=$(gem_handshake "$gem"); config=$(gem_config "$gem")
  require_manager_operating
  (( ($(rd32 "$csr") & 7) == 6 )) || die "$gem handshake is not READY=0/IDLE=1/ALIVE=1"
  require_generation_value "$(rd32 "$(printf '0x%X' $(( config + 0x20 )))")"
}
counter_delta32() { printf '%u\n' "$(( ($2 - $1) & 0xffffffff ))"; }
require_rearm_observation() {
  local status=$1 generation=$2 xon_before=$3 xon_after=$4 confirm_before=$5 confirm_after=$6
  local axierr_before=$7 axierr_after=$8 axitimeout_before=$9 axitimeout_after=${10}
  local completion_before=${11} completion_after=${12}
  require_generation_value "$generation"
  (( (status & 0x10) == 0 )) || die 'PAUSE fault latched after rearm'
  (( $(counter_delta32 "$xon_before" "$xon_after") == 1 )) || die 'initial XON issue count mismatch'
  (( $(counter_delta32 "$confirm_before" "$confirm_after") == 1 )) || die 'initial XON completion confirm mismatch'
  (( $(counter_delta32 "$axierr_before" "$axierr_after") == 0 )) || die 'AXI error count increased'
  (( $(counter_delta32 "$axitimeout_before" "$axitimeout_after") == 0 )) || die 'AXI timeout count increased'
  (( $(counter_delta32 "$completion_before" "$completion_after") == 0 )) || die 'completion timeout count increased'
}
sysfs_write() { timeout 3 sh -c 'printf "%s\n" "$1" > "$2"' sh "$1" "$2"; }
