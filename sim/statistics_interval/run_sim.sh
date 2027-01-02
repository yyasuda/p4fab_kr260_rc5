#!/usr/bin/env bash
# CONTROL=3 splits the traffic into intervals without losing or repeating an event.  Needs iverilog only.
# usage: run_sim.sh [RTL_DIR]   RTL_DIR: another rtl directory, e.g. of RC5.5, which fails this test
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); rtl=$(realpath "${1:-$here/../../rtl}")
work=$(mktemp -d /tmp/p4fab-statistics-interval.XXXXXX); trap 'rm -rf -- "$work"' EXIT
old=(); grep -q restart_pulse "$rtl/p4fab_statistics_axil.sv" || old=(-DBEFORE_RC5_6)
rc=0
for mode in 1 0; do
  echo "=== egress commit mode $mode ==="
  iverilog -g2012 "${old[@]}" -P "tb_p4fab_statistics_interval.COMMIT=$mode" -s tb_p4fab_statistics_interval -o "$work/sim$mode" \
    "$rtl/p4fab_live_counters.sv" "$rtl/p4fab_counter_snapshot.sv" "$rtl/p4fab_statistics_axil.sv" "$here/tb_p4fab_statistics_interval.sv"
  vvp -n "$work/sim$mode" | tee "$work/log$mode"
  grep -q '^STATISTICS_INTERVAL_PASS' "$work/log$mode" || rc=1
done
exit $rc
