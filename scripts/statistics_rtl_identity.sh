#!/usr/bin/env bash
# Ties a five-port bitstream to the statistics RTL it was built from, so that an older bitstream is
# never packaged with a p4fab-stats of another statistics ABI.
#   sources   PROJECT_ROOT RECORD             before the Vivado build: record the RTL
#   bitstream PROJECT_ROOT BITSTREAM RECORD   after the build: the RTL must be unchanged; add the bitstream
#   verify    PROJECT_ROOT BITSTREAM RECORD   before packaging: both must still match
set -euo pipefail
usage() { sed -n '2,6s/^# \{0,1\}//p' "$0" >&2; exit 2; }
fail() { echo "STATISTICS_RTL_IDENTITY_FAIL $*" >&2; exit 1; }
rtl=(rtl/p4fab_live_counters.sv rtl/p4fab_counter_snapshot.sv rtl/p4fab_statistics_axil.sv
     rtl/five_port/p4fab_axis_atomic_multicast_1to6_recirc.sv rtl/five_port/p4fab_packet_fabric_5port.sv)
[[ $# -ge 3 ]] || usage
mode=$1; root=$(realpath "$2")
sources() { (cd "$root" && sha256sum -- "${rtl[@]}"); }
bitstream() { echo "$(sha256sum < "$1" | cut -d' ' -f1)  bitstream"; }
case $mode in
  sources) [[ $# == 3 ]] || usage; sources > "$3";;
  bitstream) [[ $# == 4 ]] || usage
    cmp -s <(sources) "$4" || fail "the statistics RTL changed during the build"
    bitstream "$3" >> "$4";;
  verify) [[ $# == 4 ]] || usage
    [[ -f $4 ]] || fail "no record of the statistics RTL for this bitstream; rebuild the FPGA"
    cmp -s <(sources; bitstream "$3") "$4" || fail "the bitstream was not built from the statistics RTL of this source; rebuild the FPGA"
    echo STATISTICS_RTL_IDENTITY_PASS;;
  *) usage;;
esac
