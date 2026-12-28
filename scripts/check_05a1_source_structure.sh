#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "$0")/.." && pwd)"
top="$root_dir/rtl/stage1g4_hw_top.sv"
build="$root_dir/tcl/build.tcl"

require() {
  local pattern=$1 file=$2
  rg -q "$pattern" "$file" || {
    echo "missing required pattern '$pattern' in $file" >&2
    exit 1
  }
}

for module in \
  p4fab_gem2_gmii_rx_frontend \
  p4fab_rx_frame_store_8to32 \
  p4fab_tx_frame_store_32to8 \
  p4fab_gem2_gmii_rx_backend; do
  require "$module" "$top"
done

require 'PSU__ENET2__PERIPHERAL__ENABLE 1' "$build"
require 'PSU__ENET2__PERIPHERAL__IO EMIO' "$build"
require 'PSU__ENET2__GRP_MDIO__ENABLE 0' "$build"
require 'gem2_gmii_clk_125m' "$build"
require 'gmii_idle_terminator' "$build"
require 'no_ila_synthesis_guard' "$build"
require "s_axis_tuser\(\{\{3'd7, cpu_rx_ingress_timestamp, cpu_rx_packet_length\}" "$top"
require 'CONFIG.TUSER_WIDTH \{83\} CONFIG.TDEST_WIDTH \{0\}' "$build"
require 'CONFIG.TUSER_WIDTH \{2\} CONFIG.TDEST_WIDTH \{3\}' "$build"
require 'CONFIG.M02_AXIS_BASETDEST \{0x00000007\}' "$build"
require 'p4fab_packet_fabric_3port' "$top"
require 'p4fab_global_timebase' "$top"
require 'p4fab_statistics_axil' "$root_dir/rtl/p4fab_packet_fabric_3port.sv"
require 'USER_META_DATA_WIDTH 98' "$build"
require "3'd7: ingress_port = 9'd7" "$root_dir/rtl/p4fab_vnp4_input_adapter.sv"
require "9'd7: first_route_egress = 3'd7" "$root_dir/rtl/p4fab_vnp4_output_adapter.sv"
require 'p4fab_live_counters #\(.NUM_PORTS\(3\)\)' "$root_dir/rtl/p4fab_packet_fabric_3port.sv"

if rg -q 'user_metadata_in\[33:25\].*\[2:0\]|user_metadata_in\[27:25\]' \
    "$root_dir/rtl/p4fab_vnp4_output_adapter.sv"; then
  echo "9-bit egress_port is truncated before routing" >&2
  exit 1
fi

if rg -q 'axi_dma|u_cpu_dma_endpoint|cpu_packet_aresetn|M_AXIS_MM2S|S_AXIS_S2MM' "$top" "$build"; then
  echo "active production topology still contains AXI DMA CPU transport" >&2
  exit 1
fi
if rg -q 'ila_04d2|ila_04j7|P4FAB_04J7_DIAGNOSTIC' "$top" "$build"; then
  echo "production topology restored a diagnostic ILA" >&2
  exit 1
fi

echo "05A2_SOURCE_STRUCTURE_PASS"
