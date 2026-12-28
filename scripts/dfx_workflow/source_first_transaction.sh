#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'EOF'
usage: source_first_transaction.sh --package DIR [--target USER@HOST]
       [--operation family-cycle|single-rm|restore]
       [--remote-runtime DIR]
       [--dry-run | --execute --acknowledge-hardware-change]
       [--acknowledge-reboot-required-recovery]
       [--emit-remote-shell FILE]
       [--simulate-failure STAGE]

Default mode is --dry-run.  --simulate-failure is local-only and never uses SSH.
EOF
}

repo=$(cd "$(dirname "$0")/../.." && pwd)
package=
target=ubuntu@kr260.invalid
mode=dry-run
ack=0
ack_reboot_recovery=0
simulate=
operation=family-cycle
emit_remote_file=
remote_runtime=${DFX_REMOTE_RUNTIME:-/home/ubuntu/08a_reset_run6}

while (($#)); do
  case $1 in
    --package) (($# >= 2)) || { usage >&2; exit 2; }; package=$2; shift 2 ;;
    --target) (($# >= 2)) || { usage >&2; exit 2; }; target=$2; shift 2 ;;
    --operation) (($# >= 2)) || { usage >&2; exit 2; }; operation=$2; shift 2 ;;
    --remote-runtime) (($# >= 2)) || { usage >&2; exit 2; }; remote_runtime=$2; shift 2 ;;
    --dry-run) mode=dry-run; shift ;;
    --execute) mode=execute; shift ;;
    --acknowledge-hardware-change) ack=1; shift ;;
    --acknowledge-reboot-required-recovery) ack_reboot_recovery=1; shift ;;
    --emit-remote-shell) (($# >= 2)) || { usage >&2; exit 2; }; emit_remote_file=$2; shift 2 ;;
    --simulate-failure) (($# >= 2)) || { usage >&2; exit 2; }; simulate=$2; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ -n $package ]] || { echo 'ERROR: --package is required' >&2; exit 2; }
[[ $operation == family-cycle || $operation == single-rm || $operation == restore ]] || {
  echo "ERROR: unsupported operation: $operation" >&2; exit 2;
}
[[ $remote_runtime =~ ^/[A-Za-z0-9._/-]+$ && $remote_runtime != *..* ]] || {
  echo 'ERROR: --remote-runtime must be a safe absolute path' >&2; exit 2;
}
package=$(realpath "$package")
manifest=$package/FAMILY.env
[[ -f $manifest ]] || { echo "ERROR: missing $manifest" >&2; exit 3; }

# FAMILY.env and the package SHA256SUMS files are generated package manifests.
# shellcheck disable=SC1090
source "$manifest"
required_vars=(DFX_FAMILY_FORMAT SOURCE_BASELINE LOCKED_STATIC_SHA256 RP_BOUNDARY
  CSR_ABI FULL_BIT_BIN_SHA256 RECOVERY_SHA256)
if [[ $operation == single-rm ]]; then
  required_vars+=(RM_NAME RM_PARTIAL_BIT_BIN_SHA256 RM_TARGET_CONFIG_SHA256 RM_DRIVER_SO_SHA256)
else
  required_vars+=(RM_A_PARTIAL_BIT_BIN_SHA256 RM_B_PARTIAL_BIT_BIN_SHA256
    RM_A_TARGET_CONFIG_SHA256 RM_B_TARGET_CONFIG_SHA256
    RM_A_DRIVER_SO_SHA256 RM_B_DRIVER_SO_SHA256)
fi
for var in "${required_vars[@]}"; do
  [[ -n ${!var:-} ]] || { echo "ERROR: manifest variable missing: $var" >&2; exit 3; }
done
if [[ $operation == single-rm ]]; then
  [[ $DFX_FAMILY_FORMAT == 2 ]] || { echo 'ERROR: single-rm requires family format 2' >&2; exit 4; }
  [[ $RM_NAME =~ ^[A-Za-z0-9._-]+$ ]] || { echo 'ERROR: invalid RM name' >&2; exit 4; }
else
  [[ $DFX_FAMILY_FORMAT == 1 ]] || { echo 'ERROR: invalid family format' >&2; exit 4; }
  [[ $SOURCE_BASELINE == 9a4ce3723ec0ff9229ea914a58c31c852e93bee1 ]] || {
    echo 'ERROR: source baseline mismatch' >&2; exit 4;
  }
fi
[[ $RP_BOUNDARY == 390 && $CSR_ABI == RST1 ]] || {
  if [[ $DFX_FAMILY_FORMAT != 2 || $CSR_ABI != RST1 ]]; then
    echo 'ERROR: RP/reset ABI mismatch' >&2; exit 4
  fi
}

# Format-2 packages may describe a newer fixed-window family.  Preserve the
# historical format-1/390-pin defaults, but require the complete hardware ABI
# tuple whenever a non-historical boundary is used.
if [[ $RP_BOUNDARY == 390 ]]; then
  HARDWARE_ABI=${HARDWARE_ABI:-p4fab-kr260-five-port-v1}
  GENERATION=${GENERATION:-0x07D60001}
  DFX_ADDRESS_WIDTH=${DFX_ADDRESS_WIDTH:-13}
  VNP4_PLATFORM_RANGE=${VNP4_PLATFORM_RANGE:-0x2000}
  GEM0_CONTROL_BASE=${GEM0_CONTROL_BASE:-0xA0003000}
  GEM1_CONTROL_BASE=${GEM1_CONTROL_BASE:-0xA0006000}
  RST1_BASE=${RST1_BASE:-0xA0009000}
else
  for var in HARDWARE_ABI GENERATION DFX_ADDRESS_WIDTH VNP4_PLATFORM_RANGE \
    GEM0_CONTROL_BASE GEM1_CONTROL_BASE RST1_BASE; do
    [[ -n ${!var:-} ]] || { echo "ERROR: new-family manifest variable missing: $var" >&2; exit 3; }
  done
fi
[[ $DFX_ADDRESS_WIDTH =~ ^[0-9]+$ && $RP_BOUNDARY =~ ^[0-9]+$ ]] || {
  echo 'ERROR: invalid numeric DFX ABI field' >&2; exit 4;
}
(( VNP4_PLATFORM_RANGE == (1 << DFX_ADDRESS_WIDTH) )) || {
  echo 'ERROR: manifest VNP4 range/address-width mismatch' >&2; exit 4;
}
RECOVERY_HARDWARE_ABI=${RECOVERY_HARDWARE_ABI:-p4fab-kr260-five-port-v1}
PRODUCTION_HARDWARE_ABI=${PRODUCTION_HARDWARE_ABI:-p4fab-kr260-five-port-v1}
# BOOTSTRAP precedes the first PL runtime load, so its RE/TE guard must read
# the PS GEM network-control registers, not the package's PL lifecycle CSRs.
# ZynqMP GEM0/GEM1 NCR is at offset 0 of the DT-validated MMIO resources.
GEM0_NCR_ADDR=0xff0b0000
GEM1_NCR_ADDR=0xff0c0000
for abi in "$HARDWARE_ABI" "$RECOVERY_HARDWARE_ABI" "$PRODUCTION_HARDWARE_ABI"; do
  [[ $abi =~ ^[A-Za-z0-9._-]+$ ]] || { echo "ERROR: invalid hardware ABI: $abi" >&2; exit 4; }
done

check_sha() {
  local expected=$1 relative=$2 actual
  [[ -s $package/$relative ]] || { echo "ERROR: missing artifact: $relative" >&2; exit 5; }
  actual=$(sha256sum "$package/$relative" | awk '{print $1}')
  [[ $actual == "$expected" ]] || {
    echo "ERROR: SHA mismatch: $relative" >&2; exit 6;
  }
  printf 'IDENTITY_PASS %s %s\n' "$actual" "$relative"
}

if [[ $operation == single-rm ]]; then
  [[ -f $package/$RM_NAME/SHA256SUMS ]] || { echo "ERROR: missing $RM_NAME/SHA256SUMS" >&2; exit 5; }
  (cd "$package/$RM_NAME" && sha256sum -c SHA256SUMS >/dev/null)
else
  "$repo/scripts/dfx_workflow/package_dry_run.sh" "$package" >/dev/null
  for rm in rm-a rm-b; do
    [[ -f $package/$rm/SHA256SUMS ]] || { echo "ERROR: missing $rm/SHA256SUMS" >&2; exit 5; }
    (cd "$package/$rm" && sha256sum -c SHA256SUMS >/dev/null)
  done
fi

file_sha() { sha256sum "$1" | awk '{print $1}'; }
check_sha "$FULL_BIT_BIN_SHA256" full/p4fab_dfx_initial_full.bit.bin
if [[ $operation == single-rm ]]; then
  rms=($RM_NAME)
  check_sha "$RM_PARTIAL_BIT_BIN_SHA256" "$RM_NAME/artifacts/rm_partial.bit.bin"
  check_sha "$RM_TARGET_CONFIG_SHA256" "$RM_NAME/target-config.json"
  check_sha "$RM_DRIVER_SO_SHA256" "$RM_NAME/software/driver/lib/libvitisnetp4drv.so"
else
  rms=(rm-a rm-b)
  check_sha "$RM_A_PARTIAL_BIT_BIN_SHA256" rm-a/artifacts/rm_partial.bit.bin
  check_sha "$RM_B_PARTIAL_BIT_BIN_SHA256" rm-b/artifacts/rm_partial.bit.bin
  check_sha "$RM_A_TARGET_CONFIG_SHA256" rm-a/target-config.json
  check_sha "$RM_B_TARGET_CONFIG_SHA256" rm-b/target-config.json
  check_sha "$RM_A_DRIVER_SO_SHA256" rm-a/software/driver/lib/libvitisnetp4drv.so
  check_sha "$RM_B_DRIVER_SO_SHA256" rm-b/software/driver/lib/libvitisnetp4drv.so
fi
for rm in "${rms[@]}"; do
  for relative in main.json p4info/p4fab.p4info.json target-config.json \
    software/driver/lib/libvitisnetp4drv.a software/driver/lib/libvitisnetp4drv.so \
    software/driver/include/vitis_net_p4_core_defs.h \
    software/table-tools/table_reset software/table-tools/table_api_test; do
    [[ -s $package/$rm/$relative ]] || { echo "ERROR: missing runtime: $rm/$relative" >&2; exit 5; }
  done
done
if [[ $operation == single-rm ]]; then
  rm_reset_sha=$(file_sha "$package/$RM_NAME/software/table-tools/table_reset")
  rm_main_sha=$(file_sha "$package/$RM_NAME/main.json")
  rm_p4info_sha=$(file_sha "$package/$RM_NAME/p4info/p4fab.p4info.json")
  rm_so_sha=$(file_sha "$package/$RM_NAME/software/driver/lib/libvitisnetp4drv.so")
else
  rm_a_reset_sha=$(file_sha "$package/rm-a/software/table-tools/table_reset")
  rm_b_reset_sha=$(file_sha "$package/rm-b/software/table-tools/table_reset")
  rm_a_main_sha=$(file_sha "$package/rm-a/main.json")
  rm_b_main_sha=$(file_sha "$package/rm-b/main.json")
  rm_a_p4info_sha=$(file_sha "$package/rm-a/p4info/p4fab.p4info.json")
  rm_b_p4info_sha=$(file_sha "$package/rm-b/p4info/p4fab.p4info.json")
  rm_a_so_sha=$(file_sha "$package/rm-a/software/driver/lib/libvitisnetp4drv.so")
  rm_b_so_sha=$(file_sha "$package/rm-b/software/driver/lib/libvitisnetp4drv.so")
fi

emit_remote_shell() {
  cat <<'REMOTE_SCRIPT'
#!/usr/bin/env bash
set -Eeuo pipefail
m=${DFX_MANAGER_ROOT:?}
e=${DFX_RUNTIME_ROOT:?}
h=$e/runtime-helper
r=$e/restore-helper
s=${DFX_STAGE_ROOT:?}
family=${DFX_FAMILY_ID:?}
recovery_sha=${DFX_RECOVERY_SHA:?}
recovery_file=${DFX_RECOVERY_FILE:?}
lock=${DFX_GLOBAL_LOCK:?}
firmware_root=${DFX_FIRMWARE_ROOT:?}
firmware_prefix=${DFX_FIRMWARE_PREFIX:?}
gem0_gate=${DFX_GEM0_GATE:?}
gem1_gate=${DFX_GEM1_GATE:?}
devmem_bin=${DFX_DEVMEM_BIN:?}
gem0_ncr_addr=${DFX_GEM0_NCR_ADDR:?}
gem1_ncr_addr=${DFX_GEM1_NCR_ADDR:?}
gem_ncr_width=${DFX_GEM_NCR_WIDTH:-32}
recovery_attempts=0
transaction_phase=preflight
hardware_mutation_possible=0
target_abi=${DFX_HARDWARE_ABI:?}
recovery_abi=${DFX_RECOVERY_HARDWARE_ABI:?}
production_abi=${DFX_PRODUCTION_HARDWARE_ABI:?}
live_abi_file=${DFX_LIVE_DT_ABI_FILE:-/proc/device-tree/p4fab,hardware-abi}
ack_reboot_recovery=${DFX_ACK_REBOOT_REQUIRED_RECOVERY:-0}

read_csr() {
  local address=${1:-} width=${2:-32} output stderr_file rc
  if [[ ! $address =~ ^0[xX][0-9A-Fa-f]+$ || $width != 32 ]]; then
    echo "DFX_CSR_READ_INVALID_REQUEST address=${address:-missing} width=$width" >&2
    return 1
  fi
  stderr_file=$(mktemp)
  if output=$("$devmem_bin" devmem "$address" "$width" 2>"$stderr_file"); then
    rc=0
  else
    rc=$?
  fi
  if (( rc != 0 )); then
    echo "DFX_CSR_READ_COMMAND_FAILED address=$address width=$width rc=$rc" >&2
    sed 's/^/DFX_CSR_READ_STDERR: /' "$stderr_file" >&2
    rm -f -- "$stderr_file"
    return 1
  fi
  if [[ -s $stderr_file ]]; then
    echo "DFX_CSR_READ_UNEXPECTED_STDERR address=$address width=$width" >&2
    sed 's/^/DFX_CSR_READ_STDERR: /' "$stderr_file" >&2
    rm -f -- "$stderr_file"
    return 1
  fi
  rm -f -- "$stderr_file"
  if [[ ! $output =~ ^0[xX][0-9A-Fa-f]{8}$ ]]; then
    echo "DFX_CSR_READ_INVALID_VALUE address=$address width=$width" >&2
    return 1
  fi
  printf '%s\n' "$output"
}
helper_generation() {
  local common=$1 value
  [[ -r $common ]] || return 1
  value=$(sed -n 's/^readonly expected_generation=//p' "$common")
  [[ $value =~ ^0[xX][0-9A-Fa-f]+$ ]] || return 1
  printf '%s\n' "$value"
}
inject_failure() {
  local stage=$1
  if [[ ${DFX_TEST_MODE:-0} == 1 && ${DFX_TEST_FAIL_STAGE:-} == signal-interruption && $stage == prepare ]]; then
    echo 'DFX_TEST_INJECT stage=signal-interruption' >&2
    kill -TERM $$
    return 143
  fi
  if [[ ${DFX_TEST_MODE:-0} == 1 && ${DFX_TEST_FAIL_STAGE:-} == "$stage" ]]; then
    echo "DFX_TEST_INJECT stage=$stage" >&2
    return 96
  fi
}
stage_sha() {
  local expected=$1 file=$2
  [[ $(sha256sum "$file" | awk '{print $1}') == "$expected" ]]
}
stage_sha "$DFX_FULL_SHA" "$s/full/p4fab_dfx_initial_full.bit.bin"
if [[ ${DFX_OPERATION:-family-cycle} == single-rm ]]; then
  stage_sha "$DFX_RM_SHA" "$s/$DFX_RM_NAME/rm_partial.bit.bin"
  stage_sha "$DFX_RM_RESET_SHA" "$s/$DFX_RM_NAME/table_reset"
  stage_sha "$DFX_RM_MAIN_SHA" "$s/$DFX_RM_NAME/main.json"
  stage_sha "$DFX_RM_P4INFO_SHA" "$s/$DFX_RM_NAME/p4fab.p4info.json"
  stage_sha "$DFX_RM_SO_SHA" "$s/$DFX_RM_NAME/libvitisnetp4drv.so"
else
  stage_sha "$DFX_RM_A_SHA" "$s/rm-a/rm_partial.bit.bin"
  stage_sha "$DFX_RM_B_SHA" "$s/rm-b/rm_partial.bit.bin"
  stage_sha "$DFX_RM_A_RESET_SHA" "$s/rm-a/table_reset"
  stage_sha "$DFX_RM_B_RESET_SHA" "$s/rm-b/table_reset"
  stage_sha "$DFX_RM_A_MAIN_SHA" "$s/rm-a/main.json"
  stage_sha "$DFX_RM_B_MAIN_SHA" "$s/rm-b/main.json"
  stage_sha "$DFX_RM_A_P4INFO_SHA" "$s/rm-a/p4fab.p4info.json"
  stage_sha "$DFX_RM_B_P4INFO_SHA" "$s/rm-b/p4fab.p4info.json"
  stage_sha "$DFX_RM_A_SO_SHA" "$s/rm-a/libvitisnetp4drv.so"
  stage_sha "$DFX_RM_B_SO_SHA" "$s/rm-b/libvitisnetp4drv.so"
fi

exec 9>"$lock"
flock -n 9 || { echo DFX_GLOBAL_LOCK_BUSY >&2; exit 75; }
echo DFX_GLOBAL_LOCK_ACQUIRED

# The normal transaction and RC4 recovery are different hardware families.
# Reject an incomplete or generation-mismatched helper set before hardware
# changes begin; never mix runtime-helper with restore-helper after RC4 load.
for helper in prepare_only_07d5k.sh apply_only_07d5k.sh \
  rearm_only_07d5k.sh audit_snapshot_07d5k.sh; do
  [[ -x $h/$helper ]] || { echo "DFX_RUNTIME_HELPER_INVALID=$helper" >&2; exit 76; }
done
for helper in load_only_07d5k.sh apply_only_07d5k.sh \
  rearm_only_07d5k.sh audit_snapshot_07d5k.sh; do
  [[ -x $r/$helper ]] || { echo "DFX_RESTORE_HELPER_INVALID=$helper" >&2; exit 76; }
done
runtime_generation=$(helper_generation "$h/common_07d5k.sh") || {
  echo DFX_RUNTIME_HELPER_GENERATION_INVALID >&2; exit 76;
}
restore_generation=$(helper_generation "$r/common_07d5k.sh") || {
  echo DFX_RESTORE_HELPER_GENERATION_INVALID >&2; exit 76;
}
(( runtime_generation == DFX_GENERATION )) || {
  echo DFX_RUNTIME_HELPER_GENERATION_MISMATCH >&2; exit 76;
}
(( restore_generation == 0x07d60001 )) || {
  echo DFX_RESTORE_HELPER_GENERATION_MISMATCH >&2; exit 76;
}
echo DFX_HELPER_ABI_PREFLIGHT_PASS

# Linux syscon phandles and GEM lifecycle CSR addresses are part of the booted
# DT ABI.  Validate that ABI before setting started=1 or touching hardware.
if [[ -r $live_abi_file ]]; then
  live_abi=$(tr -d '\000' <"$live_abi_file")
else
  # Historical production DTs predate the explicit property.
  live_abi=$production_abi
fi
[[ $live_abi == "$target_abi" ]] || {
  echo "DFX_LINUX_PL_ABI_MISMATCH live=$live_abi target=$target_abi" >&2
  exit 78
}
if [[ $target_abi == "$recovery_abi" ]]; then
  recovery_mode=same-abi
else
  recovery_mode=reboot-required
  [[ $ack_reboot_recovery == 1 ]] || {
    echo "DFX_CROSS_ABI_RECOVERY_REQUIRES_ACK target=$target_abi recovery=$recovery_abi" >&2
    exit 79
  }
fi
echo "DFX_ABI_PREFLIGHT_PASS live=$live_abi target=$target_abi recovery=$recovery_abi mode=$recovery_mode"

recover_once() {
  local original_rc=${1:-1} recovery_rc=0 state gate gem
  trap - ERR HUP INT TERM
  if (( ! hardware_mutation_possible )); then
    echo "DFX_NO_RECOVERY_PRE_HARDWARE phase=$transaction_phase" >&2
    echo "DFX_RECOVERY_ATTEMPTS=$recovery_attempts" >&2
    exit "$original_rc"
  fi
  printf '0\n' >"$m/flags" || true
  if (( recovery_attempts == 0 )); then
    recovery_attempts=1
    echo DFX_RECOVERY_ATTEMPT=1 >&2
    if [[ $recovery_mode == reboot-required ]]; then
      echo "DFX_RECOVERY_REBOOT_REQUIRED live=$live_abi current_target=$target_abi recovery_target=$recovery_abi" >&2
      echo "DFX_RECOVERY_ATTEMPTS=$recovery_attempts" >&2
      exit 98
    fi
    set +e
    for gem in gem0 gem1; do
      [[ $gem == gem0 ]] && gate=$gem0_gate || gate=$gem1_gate
      state=$(cat "$gate") || { recovery_rc=90; break; }
      case $state in
        run) "$h/prepare_only_07d5k.sh" "$gem" || { recovery_rc=90; break; };;
        bootstrap) :;;
        *) recovery_rc=90; break;;
      esac
    done
    if (( recovery_rc == 0 )); then "$r/load_only_07d5k.sh"; recovery_rc=$?; fi
    if (( recovery_rc == 0 )); then
      "$r/apply_only_07d5k.sh" gem0 64 1638 8 4 && "$r/rearm_only_07d5k.sh" gem0 &&
      "$r/apply_only_07d5k.sh" gem1 64 1638 8 4 && "$r/rearm_only_07d5k.sh" gem1 &&
      "$r/audit_snapshot_07d5k.sh"
      recovery_rc=$?
    fi
    set -e
    if (( recovery_rc == 0 )); then echo DFX_REMOTE_RECOVERY_COMPLETE >&2
    else echo DFX_REMOTE_RECOVERY_FAILED >&2; exit 97; fi
  fi
  echo "DFX_RECOVERY_ATTEMPTS=$recovery_attempts" >&2
  exit "$original_rc"
}
trap 'rc=$?; recover_once "$rc"' ERR
trap 'recover_once 129' HUP
trap 'recover_once 130' INT
trap 'recover_once 143' TERM

[[ $(cat "$m/state") == operating && $(cat "$m/flags") == 0 ]]
inject_failure manager-state
[[ $(sha256sum "$recovery_file" | awk '{print $1}') == "$recovery_sha" ]]
! pgrep -x vnp4rs >/dev/null
! ss -ltn | grep -q ':50051 '

# Classify both lifecycle gates before any helper or FPGA-manager mutation.
gem0_initial=$(cat "$gem0_gate")
gem1_initial=$(cat "$gem1_gate")
case "$gem0_initial/$gem1_initial" in
  run/run) initial_state=active ;;
  bootstrap/bootstrap) initial_state=cold_boot ;;
  run/bootstrap|bootstrap/run)
    echo "DFX_LIFECYCLE_MIXED gem0=$gem0_initial gem1=$gem1_initial" >&2
    exit 80 ;;
  *)
    echo "DFX_LIFECYCLE_INVALID gem0=$gem0_initial gem1=$gem1_initial" >&2
    exit 81 ;;
esac
echo "DFX_INITIAL_STATE=$initial_state gem0=$gem0_initial gem1=$gem1_initial"

if [[ $initial_state == cold_boot ]]; then
  transaction_phase=bootstrap_guard
  inject_failure bootstrap-guard
  [[ $(cat "$m/state") == operating && $(cat "$m/flags") == 0 ]]
  # PS GEM RE/TE must remain off in the validated BOOTSTRAP contract.
  if ! gem0_ncr=$(read_csr "$gem0_ncr_addr" "$gem_ncr_width"); then
    echo "DFX_BOOTSTRAP_CSR_READ_FAILED gem=gem0 address=$gem0_ncr_addr" >&2
    exit 82
  fi
  if ! gem1_ncr=$(read_csr "$gem1_ncr_addr" "$gem_ncr_width"); then
    echo "DFX_BOOTSTRAP_CSR_READ_FAILED gem=gem1 address=$gem1_ncr_addr" >&2
    exit 82
  fi
  if (( (gem0_ncr & 0xc) != 0 )); then
    echo "DFX_BOOTSTRAP_GEM_TXRX_NOT_DISABLED gem=gem0 ncr=$gem0_ncr" >&2
    exit 83
  fi
  if (( (gem1_ncr & 0xc) != 0 )); then
    echo "DFX_BOOTSTRAP_GEM_TXRX_NOT_DISABLED gem=gem1 ncr=$gem1_ncr" >&2
    exit 83
  fi
  echo DFX_BOOTSTRAP_GUARD_PASS
  echo DFX_PREPARE_SKIPPED_COLD_BOOT
else
  transaction_phase=prepare
  inject_failure prepare
  # A helper may mutate a lifecycle gate before returning failure.
  hardware_mutation_possible=1
  for gem in gem0 gem1; do "$h/prepare_only_07d5k.sh" "$gem"; done
fi

install -D -m 0644 "$s/full/p4fab_dfx_initial_full.bit.bin" "$firmware_root/$family/full.bit.bin"
transaction_phase=full_load_started
hardware_mutation_possible=1
inject_failure full-load
printf '0\n' >"$m/flags"
printf '%s\n' "$firmware_prefix/$family/full.bit.bin" >"$m/firmware"
[[ $(cat "$m/state") == operating ]]
transaction_phase=full_audit
inject_failure fpga-state
[[ $(read_csr "$DFX_RST1_IDENTITY_ADDR") == 0x52535431 ]]
inject_failure rst1
(( $(read_csr "$DFX_RST1_GENERATION_ADDR") == DFX_GENERATION ))
inject_failure generation

activate_runtime() {
  local rm=$1 partial=$2 already_prepared=${3:-0} gem
  echo "DFX_MATCHING_RUNTIME rm=$rm stage=$s/$rm"
  if [[ $partial == 1 ]]; then
    ! pgrep -x vnp4rs >/dev/null
    ! ss -ltn | grep -q ':50051 '
    if [[ $already_prepared != 1 ]]; then
      transaction_phase=prepare
      inject_failure prepare
      hardware_mutation_possible=1
      for gem in gem0 gem1; do "$h/prepare_only_07d5k.sh" "$gem"; done
    fi
    transaction_phase=rm_load
    inject_failure partial-load
    install -D -m 0644 "$s/$rm/rm_partial.bit.bin" "$firmware_root/$family/$rm.bit.bin"
    printf '1\n' >"$m/flags"
    printf '%s\n' "$firmware_prefix/$family/$rm.bit.bin" >"$m/firmware"
    [[ $(cat "$m/state") == operating ]]
    printf '0\n' >"$m/flags"
  fi
  transaction_phase=reset
  inject_failure reset
  "$e/p4fab-reset"
  inject_failure table-reset
  "$s/$rm/table_reset"
  transaction_phase=apply
  inject_failure apply
  "$h/apply_only_07d5k.sh" gem0 64 1638 8 4
  inject_failure rearm
  "$h/rearm_only_07d5k.sh" gem0
  "$h/apply_only_07d5k.sh" gem1 64 1638 8 4
  "$h/rearm_only_07d5k.sh" gem1
  transaction_phase=audit
  inject_failure audit
  "$h/audit_snapshot_07d5k.sh"
}

if [[ ${DFX_OPERATION:-family-cycle} == single-rm ]]; then
  # The full image contains p4/main.p4, not the target observation RM.  Keep
  # GEMs PREPARED and perform no VNP4 operation until the matching partial and
  # runtime are both active.
  activate_runtime "$DFX_RM_NAME" 1 1
else
  activate_runtime rm-a 0
  activate_runtime rm-b 1
  activate_runtime rm-a 1
fi
trap - ERR HUP INT TERM
echo DFX_RECOVERY_ATTEMPTS=$recovery_attempts
echo DFX_SOURCE_FIRST_TRANSACTION_COMPLETE
REMOTE_SCRIPT
}

if [[ $operation == family-cycle ]]; then
  plan=(preflight lock server-absence initial-lifecycle-classification prepare-if-active full-load full-audit
    rm-a-reset rm-a-table-reset rm-a-apply-rearm rm-a-audit
    prepare-rm-b rm-b-partial rm-b-reset rm-b-table-reset rm-b-apply-rearm rm-b-audit
    prepare-rm-a rm-a-partial rm-a-reset-2 rm-a-table-reset-2 rm-a-apply-rearm-2
    rm-a-final-audit release-lock)
elif [[ $operation == single-rm ]]; then
  plan=(preflight lock server-absence initial-lifecycle-classification prepare-if-active full-load full-audit
    rm-partial rm-reset rm-table-reset rm-apply-rearm rm-final-audit release-lock)
else
  plan=(preflight lock server-absence prepare-restore rc3-full-load apply-rearm final-audit release-lock)
fi
printf 'SOURCE_FIRST_TRANSACTION_PLAN operation=%s mode=%s target=%s package=%s\n' "$operation" "$mode" "$target" "$package"
printf 'stage=%s\n' "${plan[@]}"

if [[ -n $emit_remote_file ]]; then
  emit_remote_shell >"$emit_remote_file"
  chmod +x "$emit_remote_file"
  echo "REMOTE_SHELL_EMITTED=$emit_remote_file"
  exit 0
fi

if [[ -n $simulate ]]; then
  allowed='lock-contention bootstrap-guard prepare full-load partial-load reset table-reset apply-rearm recovery ssh'
  [[ " $allowed " == *" $simulate "* ]] || { echo "ERROR: unsupported simulation: $simulate" >&2; exit 2; }
  recovery_attempts=0
  echo "SIMULATED_FAILURE stage=$simulate"
  if [[ $simulate != lock-contention ]]; then
    recovery_attempts=1
    echo RECOVERY_ATTEMPT=1
    if [[ $simulate == recovery ]]; then
      echo RECOVERY_RESULT=FAIL
    else
      echo RECOVERY_RESULT=PASS
    fi
  fi
  echo "RECOVERY_ATTEMPTS=$recovery_attempts"
  echo CLEANUP=PASS
  exit 20
fi

if [[ $mode == dry-run ]]; then
  echo SSH_COMMANDS_EXECUTED=0
  echo HARDWARE_CHANGES=0
  echo SOURCE_FIRST_TRANSACTION_DRY_RUN_PASS
  exit 0
fi

[[ $ack == 1 ]] || { echo 'ERROR: execute mode requires --acknowledge-hardware-change' >&2; exit 7; }
[[ -c /dev/ttyUSB1 ]] || { echo 'ERROR: UART recovery unavailable' >&2; exit 8; }

if [[ $operation == restore ]]; then
  DFX_TARGET=$target DFX_DRY_RUN=0 DFX_REMOTE_RUNTIME=$remote_runtime \
    "$repo/scripts/dfx_workflow/restore.sh"
  exit $?
fi

family_id=${LOCKED_STATIC_SHA256:0:12}
remote_stage=/tmp/p4fab-source-first-$family_id
if [[ $operation == single-rm ]]; then
  ssh -o BatchMode=yes "$target" "mkdir -p '$remote_stage/full' '$remote_stage/$RM_NAME'"
else
  ssh -o BatchMode=yes "$target" "mkdir -p '$remote_stage/full' '$remote_stage/rm-a' '$remote_stage/rm-b'"
fi
scp -q -- "$package/full/p4fab_dfx_initial_full.bit.bin" "$target:$remote_stage/full/"
for rm in "${rms[@]}"; do
  scp -q -- "$package/$rm/artifacts/rm_partial.bit.bin" \
    "$package/$rm/software/table-tools/table_reset" \
    "$package/$rm/software/table-tools/table_api_test" \
    "$package/$rm/software/driver/lib/libvitisnetp4drv.so" \
    "$package/$rm/main.json" "$package/$rm/target-config.json" \
    "$package/$rm/p4info/p4fab.p4info.json" "$target:$remote_stage/$rm/"
done

remote_log=$(mktemp)
remote_script=$(mktemp)
trap 'rm -f -- "$remote_log" "$remote_script"' EXIT
emit_remote_shell >"$remote_script"
set +e
ssh -o BatchMode=yes "$target" "sudo -n env \
  DFX_MANAGER_ROOT=/sys/class/fpga_manager/fpga0 \
  DFX_RUNTIME_ROOT=$remote_runtime \
  DFX_STAGE_ROOT=$remote_stage \
  DFX_FAMILY_ID=$family_id \
  DFX_RECOVERY_SHA=$RECOVERY_SHA256 \
  DFX_RECOVERY_FILE=/lib/firmware/xilinx/five-port/p4fab_kr260.bit.bin \
  DFX_GLOBAL_LOCK=/run/lock/p4fab-dfx-global.lock \
  DFX_FIRMWARE_ROOT=/lib/firmware/xilinx/source-first \
  DFX_FIRMWARE_PREFIX=xilinx/source-first \
  DFX_GEM0_GATE=/sys/bus/platform/devices/ff0b0000.ethernet/external_fifo_reload \
  DFX_GEM1_GATE=/sys/bus/platform/devices/ff0c0000.ethernet/external_fifo_reload \
  DFX_DEVMEM_BIN=/usr/bin/busybox \
  DFX_HARDWARE_ABI=$HARDWARE_ABI \
  DFX_RECOVERY_HARDWARE_ABI=$RECOVERY_HARDWARE_ABI \
  DFX_PRODUCTION_HARDWARE_ABI=$PRODUCTION_HARDWARE_ABI \
  DFX_ACK_REBOOT_REQUIRED_RECOVERY=$ack_reboot_recovery \
  DFX_GENERATION=$GENERATION \
  DFX_RST1_IDENTITY_ADDR=$(printf '0x%X' $((RST1_BASE + 0x10))) \
  DFX_RST1_GENERATION_ADDR=$(printf '0x%X' $((RST1_BASE + 0x0c))) \
  DFX_GEM0_CONTROL_BASE=$GEM0_CONTROL_BASE \
  DFX_GEM1_CONTROL_BASE=$GEM1_CONTROL_BASE \
  DFX_GEM0_NCR_ADDR=$GEM0_NCR_ADDR \
  DFX_GEM1_NCR_ADDR=$GEM1_NCR_ADDR \
  DFX_OPERATION=$operation \
  DFX_FULL_SHA=$FULL_BIT_BIN_SHA256 \
  DFX_RM_NAME=${RM_NAME:-} \
  DFX_RM_SHA=${RM_PARTIAL_BIT_BIN_SHA256:-} \
  DFX_RM_RESET_SHA=${rm_reset_sha:-} \
  DFX_RM_MAIN_SHA=${rm_main_sha:-} \
  DFX_RM_P4INFO_SHA=${rm_p4info_sha:-} \
  DFX_RM_SO_SHA=${rm_so_sha:-} \
  DFX_RM_A_SHA=${RM_A_PARTIAL_BIT_BIN_SHA256:-} \
  DFX_RM_B_SHA=${RM_B_PARTIAL_BIT_BIN_SHA256:-} \
  DFX_RM_A_RESET_SHA=${rm_a_reset_sha:-} \
  DFX_RM_B_RESET_SHA=${rm_b_reset_sha:-} \
  DFX_RM_A_MAIN_SHA=${rm_a_main_sha:-} \
  DFX_RM_B_MAIN_SHA=${rm_b_main_sha:-} \
  DFX_RM_A_P4INFO_SHA=${rm_a_p4info_sha:-} \
  DFX_RM_B_P4INFO_SHA=${rm_b_p4info_sha:-} \
  DFX_RM_A_SO_SHA=${rm_a_so_sha:-} \
  DFX_RM_B_SO_SHA=${rm_b_so_sha:-} \
  bash -s" <"$remote_script" >"$remote_log" 2>&1
rc=$?
set -e
cat "$remote_log"
if (( rc == 75 )); then echo 'ERROR: another DFX operation owns the global lock' >&2; exit 75; fi
(( rc == 0 )) || exit "$rc"
grep -qx DFX_SOURCE_FIRST_TRANSACTION_COMPLETE "$remote_log" || {
  echo 'ERROR: remote completion marker missing' >&2; exit 9;
}
echo SOURCE_FIRST_TRANSACTION_PASS
