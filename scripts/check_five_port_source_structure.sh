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

echo "FIVE_PORT_SOURCE_STRUCTURE_PASS metadata=106"
