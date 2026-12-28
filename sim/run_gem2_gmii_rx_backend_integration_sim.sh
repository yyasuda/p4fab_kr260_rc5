#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
sim_dir="$(mktemp -d /tmp/p4fab-04d8-sim.XXXXXX)"
trap 'rm -rf "$sim_dir"' EXIT

cd "$sim_dir"
xvlog -sv \
  "$script_dir/../rtl/p4fab_frame_bank_ram.sv" \
  "$script_dir/../rtl/p4fab_tx_frame_store_32to8.sv" \
  "$script_dir/../rtl/p4fab_gem2_gmii_rx_backend.sv" \
  "$script_dir/tb_p4fab_gem2_gmii_rx_backend_integration.sv"
xelab tb_p4fab_gem2_gmii_rx_backend_integration \
  -s gem2_gmii_rx_backend_integration_sim
xsim gem2_gmii_rx_backend_integration_sim -runall
