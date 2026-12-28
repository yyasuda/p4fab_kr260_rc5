#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "${script_dir}/../.." && pwd)"
work_dir="$(mktemp -d /tmp/p4fab-04i4a.XXXXXX)"
trap 'rm -rf "${work_dir}"' EXIT

run_test() {
  local top=$1
  shift
  iverilog -g2012 -Wall -s "${top}" -o "${work_dir}/${top}" "$@"
  vvp "${work_dir}/${top}"
}

echo "=== output adapter drop pulse ==="
run_test tb_p4fab_vnp4_output_adapter_drop \
  "${repo_dir}/rtl/p4fab_vnp4_output_adapter.sv" \
  "${script_dir}/tb_p4fab_vnp4_output_adapter_drop.sv"

echo "=== production live counters ==="
run_test tb_p4fab_live_counters_production \
  "${repo_dir}/rtl/p4fab_live_counters.sv" \
  "${script_dir}/tb_p4fab_live_counters_production.sv"

echo "=== packet fabric statistics integration ==="
run_test tb_p4fab_packet_fabric_statistics \
  "${script_dir}/p4fab_packet_fabric_sim_stubs.sv" \
  "${repo_dir}/rtl/p4fab_vnp4_input_adapter.sv" \
  "${repo_dir}/rtl/p4fab_vnp4_output_adapter.sv" \
  "${repo_dir}/rtl/p4fab_live_counters.sv" \
  "${repo_dir}/rtl/p4fab_counter_snapshot.sv" \
  "${repo_dir}/rtl/p4fab_statistics_axil.sv" \
  "${repo_dir}/rtl/p4fab_packet_fabric_3port.sv" \
  "${script_dir}/tb_p4fab_packet_fabric_statistics.sv"

echo "04I4A_ALL_SIMULATIONS_PASS"
