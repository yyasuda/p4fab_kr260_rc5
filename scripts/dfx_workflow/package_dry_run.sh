#!/usr/bin/env bash
set -euo pipefail

package=$(realpath "${1:?usage: package_dry_run.sh PACKAGE_DIR}")
manifest=$package/FAMILY.env
[[ -f $manifest ]] || { echo "ERROR: missing $manifest" >&2; exit 2; }
source "$manifest"

[[ ${DFX_FAMILY_FORMAT:-} == 1 ]] || { echo 'ERROR: unsupported family format' >&2; exit 3; }
[[ ${RP_BOUNDARY:-} == 390 && ${CSR_ABI:-} == RST1 ]] || {
  echo 'ERROR: DFX ABI gate failed' >&2; exit 4;
}

check() {
  local expected=$1 file=$2 actual
  [[ -s $package/$file ]] || { echo "ERROR: missing $file" >&2; exit 5; }
  actual=$(sha256sum "$package/$file" | awk '{print $1}')
  [[ $actual == "$expected" ]] || {
    echo "ERROR: SHA mismatch for $file" >&2; exit 6;
  }
  printf 'SHA_PASS %s %s\n' "$actual" "$file"
}

check "$FULL_BIT_BIN_SHA256" full/p4fab_dfx_initial_full.bit.bin
check "$RM_A_PARTIAL_BIT_BIN_SHA256" rm-a/artifacts/rm_partial.bit.bin
check "$RM_B_PARTIAL_BIT_BIN_SHA256" rm-b/artifacts/rm_partial.bit.bin
check "$RM_A_TARGET_CONFIG_SHA256" rm-a/target-config.json
check "$RM_B_TARGET_CONFIG_SHA256" rm-b/target-config.json
check "$RM_A_DRIVER_SO_SHA256" rm-a/software/driver/lib/libvitisnetp4drv.so
check "$RM_B_DRIVER_SO_SHA256" rm-b/software/driver/lib/libvitisnetp4drv.so

cat <<EOF
DFX_SOURCE_FIRST_PACKAGE_DRY_RUN_PASS
package=$package
locked_static_sha256=$LOCKED_STATIC_SHA256
recovery_sha256=$RECOVERY_SHA256
sequence=UART-gate,global-lock,PREPARE,full-load,software-reset,TableReset,APPLY/rearm,RM-A,RM-B,RM-A,P4Runtime-regression,restore
hardware_changed=0
EOF
