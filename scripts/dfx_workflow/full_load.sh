#!/usr/bin/env bash
set -euo pipefail
target=${DFX_TARGET:-ubuntu@kria}; dry=${DFX_DRY_RUN:-1}; e=${DFX_REMOTE_RUNTIME:-/home/ubuntu/08a_reset_run6}
echo "DFX_FULL_LOAD_PLAN target=$target dry_run=$dry lock=/run/lock/p4fab-dfx-global.lock"
if [[ $dry != 0 ]]; then echo DFX_FULL_LOAD_DRY_RUN_PASS; exit 0; fi
[[ -c /dev/ttyUSB1 ]] || { echo 'ERROR: UART recovery unavailable' >&2; exit 6; }
log=$(mktemp); trap 'rm -f -- "$log"' EXIT
set +e
ssh -o BatchMode=yes "$target" "sudo -n bash -s" >"$log" 2>&1 <<REMOTE
set -euo pipefail
e=$e; h=\$e/runtime-helper; r=\$e/restore-helper; m=/sys/class/fpga_manager/fpga0
exec 9>/run/lock/p4fab-dfx-global.lock
flock -n 9 || { echo DFX_GLOBAL_LOCK_BUSY >&2; exit 75; }
echo DFX_GLOBAL_LOCK_ACQUIRED
started=0
recover() { rc=\$?; trap - ERR; printf '0\n' > \$m/flags || true; if (( started )); then
  for gem in gem0 gem1; do if [[ \$gem == gem0 ]]; then gate=/sys/bus/platform/devices/ff0b0000.ethernet/external_fifo_reload; else gate=/sys/bus/platform/devices/ff0c0000.ethernet/external_fifo_reload; fi; state=\$(cat \$gate); case \$state in run) \$h/prepare_only_07d5k.sh \$gem;; bootstrap) :;; *) return 90;; esac; done
  \$r/load_only_07d5k.sh; \$h/apply_only_07d5k.sh gem0 64 1638 8 4; \$h/rearm_only_07d5k.sh gem0; \$h/apply_only_07d5k.sh gem1 64 1638 8 4; \$h/rearm_only_07d5k.sh gem1; \$h/audit_snapshot_07d5k.sh; echo DFX_REMOTE_RECOVERY_COMPLETE; fi; exit \$rc; }
trap recover ERR
[[ \$(cat \$m/state) == operating && \$(cat \$m/flags) == 0 ]]
started=1
\$h/prepare_only_07d5k.sh gem0; \$h/prepare_only_07d5k.sh gem1
\$h/load_only_07d5k.sh
\$e/table_reset; \$e/table_api_test
\$h/apply_only_07d5k.sh gem0 64 1638 8 4; \$h/rearm_only_07d5k.sh gem0
\$h/apply_only_07d5k.sh gem1 64 1638 8 4; \$h/rearm_only_07d5k.sh gem1
\$h/audit_snapshot_07d5k.sh
trap - ERR
echo DFX_REMOTE_FULL_LOAD_COMPLETE
REMOTE
rc=$?; set -e; cat "$log"
if (( rc == 75 )); then echo 'ERROR: another DFX hardware operation holds the global lock' >&2; exit 75; fi
(( rc == 0 )) || exit 7
grep -qx DFX_REMOTE_FULL_LOAD_COMPLETE "$log" || exit 8
echo DFX_FULL_LOAD_PASS
