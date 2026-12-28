#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"
work_dir="$(mktemp -d /tmp/p4fab-05a2-id.XXXXXX)"
trap 'rm -rf "${work_dir}"' EXIT

iverilog -g2012 -Wall -s tb_p4fab_rc2_fabric_id \
  -o "${work_dir}/simv" \
  "${repo_dir}/rtl/p4fab_vnp4_input_adapter.sv" \
  "${repo_dir}/rtl/p4fab_vnp4_output_adapter.sv" \
  "${script_dir}/tb_p4fab_rc2_fabric_id.sv"
vvp "${work_dir}/simv"
