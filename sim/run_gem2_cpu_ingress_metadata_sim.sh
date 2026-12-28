#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
sim_dir="$(mktemp -d /tmp/p4fab-04d5a-sim.XXXXXX)"
trap 'rm -rf "$sim_dir"' EXIT

cd "$sim_dir"
xvlog -sv \
  "$script_dir/../rtl/p4fab_gem2_gmii_rx_frontend.sv" \
  "$script_dir/../rtl/p4fab_frame_bank_ram.sv" \
  "$script_dir/../rtl/p4fab_rx_frame_store_8to32.sv" \
  "$script_dir/../rtl/p4fab_live_counters.sv" \
  "$script_dir/tb_p4fab_gem2_cpu_ingress_metadata.sv"
xelab tb_p4fab_gem2_cpu_ingress_metadata -s gem2_cpu_ingress_metadata_sim
xsim gem2_cpu_ingress_metadata_sim -runall
