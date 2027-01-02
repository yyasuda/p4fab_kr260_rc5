#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "$0")/.." && pwd)"

require() {
  local pattern=$1 file=$2
  rg -q "$pattern" "$file" || {
    echo "missing required pattern '$pattern' in $file" >&2
    exit 1
  }
}

# Current 08-5e/08-5f production path: five-port, 106-bit VNP4 metadata.
require 'CONFIG.USER_META_DATA_WIDTH \{106\}' "$root_dir/tcl/generate_p4_ip.tcl"
require 'CONFIG.S_AXI_ADDR_WIDTH \{20\}' "$root_dir/tcl/generate_p4_ip.tcl"
require 'USER_META_DATA_WIDTH 106' "$root_dir/tcl/build.tcl"
require 'USER_META_DATA_WIDTH 106' "$root_dir/tcl/build_five_port.tcl"
require 'user_metadata_in 106 user_metadata_out 106' "$root_dir/tcl/vnp4_integration_guard.tcl"
require '\[105:0\]' "$root_dir/rtl/five_port/p4fab_vnp4_input_adapter_5port.sv"
require '\[105:0\]' "$root_dir/rtl/five_port/p4fab_vnp4_output_adapter_5port.sv"
require 'p4fab_packet_fabric_5port' "$root_dir/rtl/five_port/p4fab_packet_fabric_5port.sv"

# The statistics RTL, the utility and the package check must describe the same ABI (five-port-v2).
stats_rtl="$root_dir/rtl/p4fab_statistics_axil.sv"
require "12'h008: read_register = shadow_recirc_drop_packets\\[31:0\\]" "$stats_rtl"
require "12'h00c: read_register = shadow_recirc_drop_packets\\[63:32\\]" "$stats_rtl"
require "12'h010: read_register = shadow_p4_drop_packets\\[31:0\\]" "$stats_rtl"
require '\.recirc_drop_pulse\(recirc_drop_pulse\)' "$root_dir/rtl/five_port/p4fab_packet_fabric_5port.sv"
# CONTROL=3 starts a new interval on the SNAPSHOT edge (sim/statistics_interval).
require '\.restart\(restart_pulse\)' "$root_dir/rtl/five_port/p4fab_packet_fabric_5port.sv"
require '\.restart_pulse\(restart_pulse\)' "$root_dir/rtl/five_port/p4fab_packet_fabric_5port.sv"
require 'P4FAB_STATS_ABI_VERSION "five-port-v2"' "$root_dir/tools/statistics_runtime/stats_abi.h"
require 'P4FAB_STATS_RECIRC_DROP_PACKETS_LOW 0x008u' "$root_dir/tools/statistics_runtime/stats_abi.h"
require '^expect statistics_abi_version five-port-v2$' "$root_dir/scripts/verify_statistics_abi.sh"
require '^statistics_abi_version=five-port-v2$' "$root_dir/scripts/package_five_port_runtime.sh"

echo "FIVE_PORT_SOURCE_STRUCTURE_PASS metadata=106"
