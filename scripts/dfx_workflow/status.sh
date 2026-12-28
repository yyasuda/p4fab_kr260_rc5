#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd); program=${DFX_PROGRAM:-main}; dry=${DFX_DRY_RUN:-1}; target=${DFX_TARGET:-ubuntu@kria}
remote_runtime=${DFX_REMOTE_RUNTIME:-/home/ubuntu/08a_reset_run6}
contract=${DFX_HARDWARE_CONTRACT:-}
if [[ -n $contract ]]; then
  [[ -s $contract ]] || { echo "ERROR: DFX_HARDWARE_CONTRACT missing: $contract" >&2; exit 2; }
  # shellcheck disable=SC1090
  source "$contract"
else
  P4FAB_RST1_BASE=0xA0009000
  P4FAB_GEM0_CONTROL_BASE=0xA0003000
  P4FAB_GEM1_CONTROL_BASE=0xA0006000
fi
rst_generation=$(printf '0x%X' $((P4FAB_RST1_BASE + 0x0c)))
rst_identity=$(printf '0x%X' $((P4FAB_RST1_BASE + 0x10)))
rst_sequence=$(printf '0x%X' $((P4FAB_RST1_BASE + 0x08)))
[[ $remote_runtime =~ ^/[A-Za-z0-9._/-]+$ && $remote_runtime != *..* ]] || {
  echo 'ERROR: DFX_REMOTE_RUNTIME must be a safe absolute path' >&2
  exit 2
}
root=$repo/build/dfx/$program
if [[ -s $root/latest-success ]]; then run=$root/runs/$(<"$root/latest-success"); echo "latest_success=$run"; cat "$run/artifact.env"; else echo "latest_success=NONE"; fi
if [[ $dry != 0 ]]; then
  cat <<EOF
hardware_status=DRY_RUN_NOT_QUERIED
target=$target
would_read=fpga_manager_state,flags,reset_generation,reset_abi,reset_sequence,gem0/gem1_lifecycle,handshake,fault,axi_timeout
EOF
  exit 0
fi
ssh -o BatchMode=yes "$target" "sudo -n env DFX_REMOTE_RUNTIME='$remote_runtime' DFX_STATUS_ADDRS='$rst_generation $rst_identity $rst_sequence $P4FAB_GEM0_CONTROL_BASE $P4FAB_GEM1_CONTROL_BASE' bash -s" <<'REMOTE'
set -euo pipefail
printf 'fpga_manager_state='; cat /sys/class/fpga_manager/fpga0/state
printf 'fpga_manager_flags='; cat /sys/class/fpga_manager/fpga0/flags
for x in $DFX_STATUS_ADDRS; do busybox devmem "$x" 32; done
runtime=${DFX_REMOTE_RUNTIME:?}
if [[ -x $runtime/runtime-helper/audit_snapshot_07d5k.sh ]]; then
  "$runtime/runtime-helper/audit_snapshot_07d5k.sh"
fi
REMOTE
