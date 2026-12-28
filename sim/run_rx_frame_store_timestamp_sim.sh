#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
work_dir=$(mktemp -d /tmp/p4fab-04h1-sim.XXXXXX)
trap 'rm -rf "$work_dir"' EXIT HUP INT TERM

iverilog -g2012 -s tb_p4fab_rx_frame_store_timestamp \
  -o "$work_dir/sim" \
  "$script_dir/../rtl/p4fab_frame_bank_ram.sv" \
  "$script_dir/../rtl/p4fab_rx_frame_store_8to32.sv" \
  "$script_dir/tb_p4fab_rx_frame_store_timestamp.sv"
vvp "$work_dir/sim"
