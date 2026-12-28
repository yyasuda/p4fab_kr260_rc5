#!/usr/bin/env bash
# check_platform_compatibility.sh must notice every single difference (works on a small copy).
set -uo pipefail
r=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd); w=$(mktemp -d /tmp/p4fab-pins.XXXXXX); trap 'rm -rf -- "$w"' EXIT; n=0; bad=0
f=(Makefile config/platform.mk config/platform-compatibility.env linux-platform/manifests/hardware-abi.env linux-platform/manifests/csr-register-layout.tsv runtime/five_port/common_07d5k.sh scripts/check_platform_compatibility.sh)
fresh() { rm -rf "$w/c"; mkdir "$w/c"; (cd "$r" && cp --parents "${f[@]}" "$w/c"); }
one() { # NAME WANT_RC FILE SED
  fresh; [[ -z $3 ]] || { sed -i "$4" "$w/c/$3"; ! cmp -s "$w/c/$3" "$r/$3" || { echo "FAIL $1: the change does not apply"; bad=$((bad+1)); }; }
  "$w/c/scripts/check_platform_compatibility.sh" > "$w/o" 2>&1; local rc=$?; n=$((n+1))
  if [[ $rc == "$2" ]]; then echo "PASS $1 | $(tail -1 "$w/o" | cut -c1-110)"; else bad=$((bad+1)); echo "FAIL $1 rc=$rc"; fi; }
one unchanged 0 "" ""
one descriptor 1 linux-platform/manifests/hardware-abi.env 's/^endpoint_count=5/endpoint_count=6/'
one layout 1 linux-platform/manifests/csr-register-layout.tsv 's/0x14/0x24/'
for k in VNP4_PHYS_BASE VNP4_PLATFORM_RANGE STATS_PHYS_BASE STATS_PLATFORM_RANGE GEM{0,1}_{CONTROL,FIFO_STATUS,PAUSE_CONFIG}_BASE; do one "$k" 1 config/platform.mk "s/^$k := .*/$k := 0xB0000000/"; done
one generation 1 Makefile 's/^FIVE_PORT_GENERATION ?= .*/FIVE_PORT_GENERATION ?= 0x07d60001/'
one fit_configuration 1 Makefile 's/^FIVE_PORT_FIT_CONFIGURATION ?= .*/FIVE_PORT_FIT_CONFIGURATION ?= conf-2/'
one helper_release 1 runtime/five_port/common_07d5k.sh 's/^readonly expected_release=.*/readonly expected_release=6.8.0-1036-xilinx/'
one helper_build 1 runtime/five_port/common_07d5k.sh 's/^readonly expected_build=.*/readonly expected_build=41/'
one revision 1 config/platform.mk 's/^P4FAB_PACKAGE_REVISION ?= .*/P4FAB_PACKAGE_REVISION ?= 1/'
one pin_missing 1 config/platform-compatibility.env '/^csr_register_layout_sha256=/d'
one pin_twice 1 config/platform-compatibility.env 's/^kernel_build=40/&\n&/'
echo "TOTAL pins $n FAILED $bad"; [[ $bad == 0 ]]
