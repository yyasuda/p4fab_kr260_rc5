#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
program=${DFX_PROGRAM:-main}; dry=${DFX_DRY_RUN:-1}; target=${DFX_TARGET:-ubuntu@kria}
remote_runtime=${DFX_REMOTE_RUNTIME:-/home/ubuntu/08a_reset_run6}
recovery_sha256=${DFX_RECOVERY_SHA256:-d91603124132738fcfbe3f410e4daf69287e309b422d6d9713a2fcc0fe8754ab}
config=${DFX_TABLE_CONFIG:-}
root=$repo/build/dfx/$program
[[ -s $root/latest-success ]] || { echo "ERROR: no successful build for $program" >&2; exit 2; }
run=$root/runs/$(<"$root/latest-success")
[[ -f $run/SUCCESS && -f $run/artifact.env ]] || { echo 'ERROR: selected build is not successful' >&2; exit 3; }
source "$run/artifact.env"
[[ $LOCKED_STATIC_SHA256 == 1a59cf6cb6fd1d9021f764934144d38510122a9433a8a772daf55b57d92f4730 && $RP_BOUNDARY == 390 && $CSR_ABI == RST1 ]] || { echo 'ERROR: static compatibility gate failed' >&2; exit 4; }
[[ -n $config && -f $config && -x $config ]] || { echo 'ERROR: DFX_TABLE_CONFIG must name an executable program-specific table script' >&2; exit 5; }
(cd "$run" && sha256sum -c SHA256SUMS >/dev/null)
cat <<EOF
DEPLOY_PLAN target=$target dry_run=$dry program=$PROGRAM
artifact=$run/artifacts/rm_partial.bit.bin
static_sha256=$LOCKED_STATIC_SHA256
sequence=preflight,PREPARE,partial-flag/load/restore,software-reset,TableReset,table-config,APPLY/rearm,status
table_config=$config
EOF
if [[ $dry != 0 ]]; then echo DFX_DEPLOY_DRY_RUN_PASS; exit 0; fi
[[ -c /dev/ttyUSB1 ]] || { echo 'ERROR: UART recovery unavailable' >&2; exit 6; }
remote_stage=/tmp/p4fab-dfx-$PROGRAM-$BUILD_RUN
ssh -o BatchMode=yes "$target" "mkdir -p '$remote_stage'"
scp -q -- "$run/artifacts/rm_partial.bit.bin" "$run/software/table-tools/table_reset" "$run/software/table-tools/table_api_test" "$config" "$target:$remote_stage/"
remote_log=$(mktemp)
trap 'rm -f -- "$remote_log"' EXIT
set +e
ssh -o BatchMode=yes "$target" "sudo -n bash -s" >"$remote_log" 2>&1 <<REMOTE
set -euo pipefail
m=/sys/class/fpga_manager/fpga0
e=$remote_runtime
s=$remote_stage
lock=/run/lock/p4fab-dfx-global.lock
exec 9>"\$lock"
flock -n 9 || { echo DFX_GLOBAL_LOCK_BUSY >&2; exit 75; }
echo DFX_GLOBAL_LOCK_ACQUIRED
started=0
recover_on_error() {
  rc=\$?
  trap - ERR
  printf '0\n' > "\$m/flags" || true
  if (( started )); then
    echo 'ERROR: deploy transaction failed; restoring validated RC3 while lock is held' >&2
    h=\$e/runtime-helper; r=\$e/restore-helper
    for gem in gem0 gem1; do
      if [[ \$gem == gem0 ]]; then gate=/sys/bus/platform/devices/ff0b0000.ethernet/external_fifo_reload
      else gate=/sys/bus/platform/devices/ff0c0000.ethernet/external_fifo_reload; fi
      state=\$(cat "\$gate")
      case \$state in run) "\$h/prepare_only_07d5k.sh" "\$gem";; bootstrap) :;; *) return 90;; esac
    done
    "\$r/load_only_07d5k.sh"
    "\$h/apply_only_07d5k.sh" gem0 64 1638 8 4; "\$h/rearm_only_07d5k.sh" gem0
    "\$h/apply_only_07d5k.sh" gem1 64 1638 8 4; "\$h/rearm_only_07d5k.sh" gem1
    "\$h/audit_snapshot_07d5k.sh"
    echo DFX_REMOTE_RECOVERY_COMPLETE
  fi
  exit "\$rc"
}
trap recover_on_error ERR
[[ \$(cat "\$m/state") == operating && \$(cat "\$m/flags") == 0 ]]
[[ \$(sha256sum /lib/firmware/xilinx/five-port/p4fab_kr260.bit.bin | awk '{print \$1}') == $recovery_sha256 ]]
[[ \$(busybox devmem 0xA0009010 32) == 0x52535431 ]]
[[ \$(busybox devmem 0xA000900C 32) == 0x07D60001 ]]
started=1
"\$e/runtime-helper/prepare_only_07d5k.sh" gem0
"\$e/runtime-helper/prepare_only_07d5k.sh" gem1
install -D -m 0644 "\$s/rm_partial.bit.bin" "/lib/firmware/xilinx/08a-workflow/$PROGRAM/$BUILD_RUN.bit.bin"
printf '1\n' > "\$m/flags"
printf '%s\n' "xilinx/08a-workflow/$PROGRAM/$BUILD_RUN.bit.bin" > "\$m/firmware"
[[ \$(cat "\$m/state") == operating ]]
printf '0\n' > "\$m/flags"
trap - EXIT
"\$e/p4fab-reset"
"\$s/table_reset"
P4FAB_DFX_STAGE="\$s" "\$s/$(basename "$config")"
"\$e/runtime-helper/apply_only_07d5k.sh" gem0 64 1638 8 4
"\$e/runtime-helper/rearm_only_07d5k.sh" gem0
"\$e/runtime-helper/apply_only_07d5k.sh" gem1 64 1638 8 4
"\$e/runtime-helper/rearm_only_07d5k.sh" gem1
"\$e/runtime-helper/audit_snapshot_07d5k.sh"
[[ \$(cat /sys/bus/platform/devices/ff0b0000.ethernet/external_fifo_reload) == run ]]
[[ \$(cat /sys/bus/platform/devices/ff0c0000.ethernet/external_fifo_reload) == run ]]
(( (\$(busybox devmem 0xA0003000 32) & 7) == 7 ))
(( (\$(busybox devmem 0xA0006000 32) & 7) == 7 ))
trap - ERR
echo DFX_REMOTE_DEPLOY_COMPLETE
REMOTE
rc=$?
set -e
cat "$remote_log"
if (( rc == 75 )); then echo 'ERROR: another DFX hardware operation holds the global lock' >&2; exit 75; fi
(( rc == 0 )) || exit 7
grep -qx DFX_REMOTE_DEPLOY_COMPLETE "$remote_log" || { echo 'ERROR: remote completion marker missing' >&2; exit 8; }
echo DFX_DEPLOY_PASS
