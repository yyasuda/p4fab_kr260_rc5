#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"
work_dir="$(mktemp -d /tmp/p4fab-04h3-transport.XXXXXX)"
trap 'rm -rf "${work_dir}"' EXIT
iverilog -g2012 -s tb_p4fab_timestamp_metadata_transport \
  -o "${work_dir}/simv" \
  "${repo_dir}/rtl/p4fab_vnp4_input_adapter.sv" \
  "${repo_dir}/rtl/p4fab_vnp4_output_adapter.sv" \
  "${script_dir}/tb_p4fab_timestamp_metadata_transport.sv"
vvp "${work_dir}/simv"
