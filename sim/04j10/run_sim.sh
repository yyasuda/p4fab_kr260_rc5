#!/bin/bash
set -euo pipefail
script_dir="$(cd "$(dirname "$0")" && pwd)"
vivado -mode batch -nolog -nojournal -notrace -source "$script_dir/run_sim.tcl"
log="$script_dir/work/packet_reset_tree_sim.sim/sim_1/behav/xsim/simulate.log"
grep -q '^04J10_PACKET_RESET_TREE_PASS$' "$log"
