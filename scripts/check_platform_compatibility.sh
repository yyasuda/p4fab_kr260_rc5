#!/usr/bin/env bash
# This source and the Linux platform that it needs (config/platform-compatibility.env) must agree.
# usage: check_platform_compatibility.sh [PLATFORM_REPOSITORY]
#   PLATFORM_REPOSITORY: optional clone of p4fab_kr260_rc5_platform; compares the copies with the originals.
set -euo pipefail
export LC_ALL=C
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
compat=$root/config/platform-compatibility.env; abi=$root/linux-platform/manifests/hardware-abi.env
layout=$root/linux-platform/manifests/csr-register-layout.tsv; common=$root/runtime/five_port/common_07d5k.sh
fail() { echo "PLATFORM_COMPATIBILITY_FAIL $*" >&2; exit 1; }
one() { local v; [[ $(grep -c "^$2=" "$1") == 1 ]] || fail "expected one $2 in ${1#"$root"/}"; v=$(sed -n "s/^$2=//p" "$1"); [[ -n $v ]] || fail "empty $2"; printf '%s' "$v"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }
same() { [[ -n $2 && $2 == "$3" ]] || fail "$1: $2 != $3"; }
mk() { sed -n "s/^$1 [:?]*= *//p" "$2"; }

same "hardware-abi.env SHA-256" "$(sha "$abi")" "$(one "$compat" hardware_abi_descriptor_sha256)"
same "csr-register-layout.tsv SHA-256" "$(sha "$layout")" "$(one "$compat" csr_register_layout_sha256)"
while read -r name key; do same "config/platform.mk $name" "$(mk "$name" "$root/config/platform.mk")" "$(one "$abi" "$key")"; done <<'T'
VNP4_PHYS_BASE vnp4_physical_base
VNP4_PLATFORM_RANGE vnp4_platform_aperture
STATS_PHYS_BASE statistics_physical_base
STATS_PLATFORM_RANGE statistics_platform_aperture
GEM0_CONTROL_BASE gem0_control_base
GEM0_FIFO_STATUS_BASE gem0_fifo_status_base
GEM0_PAUSE_CONFIG_BASE gem0_pause_config_base
GEM1_CONTROL_BASE gem1_control_base
GEM1_FIFO_STATUS_BASE gem1_fifo_status_base
GEM1_PAUSE_CONFIG_BASE gem1_pause_config_base
T
same "Makefile FIVE_PORT_GENERATION" "$(mk FIVE_PORT_GENERATION "$root/Makefile")" "$(one "$abi" pl_generation)"
same "Makefile FIVE_PORT_FIT_CONFIGURATION" "$(mk FIVE_PORT_FIT_CONFIGURATION "$root/Makefile")" "$(one "$abi" fit_configuration)"
same "runtime helper kernel release" "$(sed -n 's/^readonly expected_release=//p' "$common")" "$(one "$compat" kernel_release)"
same "config/platform.mk default P4FAB_PACKAGE_REVISION" "$(mk P4FAB_PACKAGE_REVISION "$root/config/platform.mk")" "$(one "$compat" minimum_package_revision)"
same "runtime helper kernel build" "$(sed -n 's/^readonly expected_build=//p' "$common")" "$(one "$compat" kernel_build)"
if [[ $# -gt 0 ]]; then
  p=$1
  cmp "$abi" "$p/abi/hardware-abi.env" || fail "hardware-abi.env is not the original"
  cmp "$layout" "$p/abi/csr-register-layout.tsv" || fail "csr-register-layout.tsv is not the original"
  same "platform version" "$(one "$compat" platform_version)" "$(<"$p/VERSION")"
  for k in kernel_release kernel_build; do same "$k of the platform repository" "$(one "$compat" $k)" "$(one "$p/kernel/kernel-identity.env" $k)"; done
fi
echo "PLATFORM_COMPATIBILITY_PASS platform=$(one "$compat" platform_version)${1:+ compared_with_repository=yes}"
