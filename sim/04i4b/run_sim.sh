#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "${script_dir}/../.." && pwd)"
work_dir="$(mktemp -d /tmp/p4fab-04i4b.XXXXXX)"
trap 'rm -rf "${work_dir}"' EXIT

iverilog -g2012 -Wall -s tb_p4fab_statistics_reset_boundary \
  -o "${work_dir}/reset_boundary" \
  "${repo_dir}/rtl/p4fab_reset_sync.sv" \
  "${repo_dir}/rtl/p4fab_live_counters.sv" \
  "${repo_dir}/rtl/p4fab_counter_snapshot.sv" \
  "${repo_dir}/rtl/p4fab_statistics_axil.sv" \
  "${script_dir}/tb_p4fab_statistics_reset_boundary.sv"
vvp "${work_dir}/reset_boundary"

echo "=== production top/interface elaboration ==="
iverilog -g2012 -Wall -i -s stage1g4_hw_top -tnull \
  "${repo_dir}/rtl/p4fab_reset_sync.sv" \
  "${repo_dir}/rtl/p4fab_vnp4_input_adapter.sv" \
  "${repo_dir}/rtl/p4fab_vnp4_output_adapter.sv" \
  "${repo_dir}/rtl/p4fab_live_counters.sv" \
  "${repo_dir}/rtl/p4fab_counter_snapshot.sv" \
  "${repo_dir}/rtl/p4fab_statistics_axil.sv" \
  "${repo_dir}/rtl/p4fab_packet_fabric_3port.sv" \
  "${repo_dir}/rtl/stage1g4_hw_top.sv"
echo "04I4B_TOP_INTERFACE_ELABORATION_PASS"
