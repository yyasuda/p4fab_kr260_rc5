#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work_parent="$(mktemp -d /tmp/p4fab-04h3-vnp4.XXXXXX)"
trap 'rm -rf "${work_parent}"' EXIT
export P4FAB_04H3_SIM_WORK="${work_parent}/project"
source "${VIVADO_SETTINGS:?set VIVADO_SETTINGS to the settings64.sh of Vivado 2026.1}"
vivado -mode batch -nolog -nojournal -notrace \
  -source "${script_dir}/run_04h3_sim.tcl"
