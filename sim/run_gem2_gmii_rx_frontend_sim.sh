#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
sim_dir="$(mktemp -d /tmp/p4fab-04d3-sim.XXXXXX)"
trap 'rm -rf "$sim_dir"' EXIT

cd "$sim_dir"
xvlog -sv \
  "$script_dir/../rtl/p4fab_gem2_gmii_rx_frontend.sv" \
  "$script_dir/tb_p4fab_gem2_gmii_rx_frontend.sv"
xelab tb_p4fab_gem2_gmii_rx_frontend -s gem2_gmii_rx_frontend_sim
xsim gem2_gmii_rx_frontend_sim -runall
