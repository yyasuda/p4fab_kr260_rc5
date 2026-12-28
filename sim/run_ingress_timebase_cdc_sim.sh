#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
work_dir=$(mktemp -d /tmp/p4fab-04h2-sim.XXXXXX)
trap 'rm -rf "$work_dir"' EXIT HUP INT TERM

iverilog -g2012 -s tb_p4fab_ingress_timebase_cdc \
  -o "$work_dir/sim" \
  "$script_dir/../rtl/p4fab_global_timebase.sv" \
  "$script_dir/../rtl/p4fab_gray_time_cdc.sv" \
  "$script_dir/../rtl/p4fab_frame_bank_ram.sv" \
  "$script_dir/../rtl/p4fab_rx_frame_store_8to32.sv" \
  "$script_dir/tb_p4fab_ingress_timebase_cdc.sv"
vvp "$work_dir/sim"
