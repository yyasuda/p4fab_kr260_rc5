#!/usr/bin/env bash
# make host-test.  Needs neither Vivado nor a KR260, and connects to nothing.
# Tests whose inputs are not given are reported as NOT RUN, never as passed.
#   PLATFORM_REPO=clone of p4fab_kr260_rc5_platform     RUNTIME_PACKAGE=finished runtime package
#   LOG_DIR=new directory for the logs
set -uo pipefail
r=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd); w=$(mktemp -d /tmp/p4fab-host-test.XXXXXX); trap 'rm -rf -- "$w"' EXIT; skipped=0; names=()
t() { local n=$1; shift; names+=("$n"); { "$@" > "$w/$n.log" 2>&1; echo $? > "$w/$n.rc"; } & }
not_run() { echo "NOT RUN $1"; skipped=$((skipped+1)); }
t structure "$r/scripts/check_five_port_source_structure.sh"
t standalone "$r/scripts/check_standalone.sh" "$r"
t dependencies "$r/scripts/test_five_port_dependencies.sh" "$r" "$w/build"
t platform_compatibility "$r/scripts/check_platform_compatibility.sh" ${PLATFORM_REPO:+"$PLATFORM_REPO"}
t platform_contract "$r/tests/test_platform_contract.py"
t platform_pins "$r/tests/test_platform_pins.sh"
t install "$r/scripts/test_five_port_install.sh" "$r"
t autoload "$r/scripts/test_autoload.sh" "$r"
t install_host "$r/scripts/test_install_host_mgmt_iface.sh" "$r"
t generation "$r/scripts/test_lifecycle_generation_compare.sh" "$r"
t runtime_workflow python3 -B "$r/tests/test_runtime_workflow.py"
t statistics make -s -C "$r" host-stats-test BUILD_DIR="$w/stats"
t statistics_abi "$r/scripts/test_statistics_abi.sh" "$r"
[[ ${PLATFORM_REPO:-} ]] || not_run "comparison with the platform repository (PLATFORM_REPO)"
if [[ ${RUNTIME_PACKAGE:-} ]]; then
  t package_identity "$r/scripts/test_runtime_package_identity.sh" "$RUNTIME_PACKAGE"
  t fpga_abi "$r/scripts/verify_fpga_abi.py" "$RUNTIME_PACKAGE/p4fab_kr260.xsa" "$r/linux-platform/manifests/hardware-abi.env" "$r/linux-platform/manifests/csr-register-layout.tsv" "$r" "$w/fpga-abi.txt"
else not_run "package_identity, fpga_abi (RUNTIME_PACKAGE)"; fi
wait; rc=0
for n in "${names[@]}"; do
  if [[ $(cat "$w/$n.rc" 2>/dev/null) == 0 ]]; then echo "PASS $n | $(tail -1 "$w/$n.log" | cut -c1-120)"; else rc=1; echo "FAIL $n"; tail -5 "$w/$n.log" | sed 's/^/     /'; fi
done
if [[ ${LOG_DIR:-} ]]; then mkdir "$LOG_DIR" && cp "$w"/*.log "$LOG_DIR/"; fi
if (( rc )); then echo HOST_TEST_FAIL; elif (( skipped )); then echo "HOST_TEST_INCOMPLETE nothing failed, $skipped NOT RUN"; else echo HOST_TEST_PASS; fi; exit $rc
