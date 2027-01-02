#!/usr/bin/env bash
set -euo pipefail
[[ $# == 2 ]]
root=$(realpath "$1")
build=$(realpath -m "$2")
rule=$(sed -n '/^$(P4_OUTPUTS) &:/,/^[[:space:]]*@mkdir/p' "$root/Makefile")
for dep in p4/main.p4 tcl/generate_p4_ip.tcl tcl/vnp4_table_ram_style_policy.tcl config/platform.mk; do
  token=$(basename "$dep")
  if [[ $dep == tcl/vnp4_table_ram_style_policy.tcl ]]; then
    grep -Fq 'P4_POLICY :=' "$root/Makefile" && grep -Fq '$(P4_POLICY)' <<<"$rule" || { echo "missing P4 dependency: $dep" >&2; exit 1; }
  else
    grep -Fq "$token" <<<"$rule" || { echo "missing P4 dependency: $dep" >&2; exit 1; }
  fi
done
grep -Fq 'tcl/build_five_port.tcl' "$root/Makefile"
grep -Fq 'P4FAB_VNP4_XCI=' "$root/Makefile"
grep -Fq 'P4FAB_GENERATION=' "$root/Makefile"
grep -Fq 'P4FAB_FIT_CONFIGURATION=' "$root/Makefile"
grep -Fq 'P4_INPUT_IDENTITY' "$root/Makefile"
grep -Fq 'P4_PROVENANCE' "$root/Makefile"
grep -Fq 'FIVE_PORT_RTL_SOURCES' "$root/Makefile"
grep -Fq 'verify_p4_provenance.sh' "$root/Makefile"
for x in check_platform_compatibility.sh verify_platform_contract.py verify_fpga_abi.py; do
  grep -Fq "$x" "$root/Makefile"
  grep -Fq "$x" "$root/scripts/package_five_port_runtime.sh"
done
grep -Fq 'STATS_ABI :=' "$root/Makefile"
grep -Fq '$(STATS_TOOL) $(STATS_ABI)' "$root/Makefile"
grep -Fq 'verify_statistics_abi.sh' "$root/Makefile"
grep -Fq 'verify_runtime_statistics.sh' "$root/Makefile"
grep -Fq 'stats="$software/statistics-tools/p4fab-stats"' "$root/scripts/package_five_port_runtime.sh"
grep -Fq 'stats_abi="$software/statistics-tools/statistics-abi.env"' "$root/scripts/package_five_port_runtime.sh"
! grep -Fq '05e4c_final_checkpoint' "$root/tcl/build_five_port.tcl"
grep -Fq '$(FIVE_PORT_RUNTIME_STAMP): $(STAGE_B_MARKER)' "$root/Makefile"
echo DEPENDENCY_GRAPH_PASS
