#!/usr/bin/env bash
# Recirc drop unit test (B1..B13, T1..T12, random) with XSim.  usage: run_sim.sh [SEED...]   Needs the Vivado settings in the shell.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); rtl=$here/../../rtl; [[ $# -gt 0 ]] || set -- 1 2 3 4
work=$(mktemp -d /tmp/p4fab-recirc-drop.XXXXXX); trap 'rm -rf -- "$work"' EXIT; cd "$work"
xvlog -sv -nolog "${RECIRC_CONTROLLER:-$rtl/five_port/p4fab_axis_atomic_multicast_1to6_recirc.sv}" "$rtl/p4fab_recirc_frame_store_32.sv" "$rtl/p4fab_live_counters.sv" "$rtl/p4fab_counter_snapshot.sv" \
  "$here/recirc_drop_checker.sv" "$here/tb_recirc_drop_unit.sv" > compile.log || { cat compile.log; exit 1; }
xelab -nolog tb_recirc_drop_unit -s unit > elab.log 2>&1 || { cat elab.log; exit 1; }
for s in "$@"; do mkdir "r$s"; cp -a xsim.dir "r$s/"; (cd "r$s"; xsim unit -R -nolog -testplusarg "SEED=$s" > out.log 2>&1) & done; wait
rc=0; for s in "$@"; do grep -vE '^(\*|#|INFO|$)|^ *(Time|exit|run)|source ' "r$s/out.log"; grep -q "^RECIRC_DROP_UNIT_PASS" "r$s/out.log" || rc=1; done; exit $rc
