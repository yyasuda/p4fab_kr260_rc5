#!/usr/bin/env bash
set -euo pipefail

[[ $# == 2 || $# == 3 ]] || {
  echo "usage: $0 P4FAB_STATS STATISTICS_ABI_ENV [REPORT]" >&2
  exit 2
}

stats=$(realpath "$1")
metadata=$(realpath "$2")
report=${3:-/dev/stdout}
[[ -f $stats && ! -L $stats && -x $stats ]] || { echo "invalid statistics executable" >&2; exit 1; }
[[ -f $metadata && ! -L $metadata ]] || { echo "invalid statistics ABI metadata" >&2; exit 1; }

declare -A value=()
while IFS='=' read -r key item; do
  [[ -n $key && -n $item && $key =~ ^[a-z0-9_]+$ ]] || {
    echo "malformed statistics ABI metadata" >&2
    exit 1
  }
  [[ ! -v "value[$key]" ]] || { echo "duplicate statistics ABI key: $key" >&2; exit 1; }
  value[$key]=$item
done < "$metadata"

expect() {
  local key=$1 expected=$2
  [[ ${value[$key]+present} == present && ${value[$key]} == "$expected" ]] || {
    echo "statistics ABI mismatch: $key expected=$expected actual=${value[$key]-missing}" >&2
    exit 1
  }
}

expect statistics_abi_version five-port-v2
expect statistics_port_count 5
expect statistics_counter_count 22
expect statistics_control_offset 0x000
expect statistics_drop_packets_offset 0x010
expect statistics_recirc_drop_packets_offset 0x008
expect statistics_port_stride 0x020
expect statistics_port_0 J10B,0,0,0x020
expect statistics_port_1 J10A,1,1,0x040
expect statistics_port_2 CPU/GEM2,2,7,0x060
expect statistics_port_3 J10C/GEM1,3,2,0x080
expect statistics_port_4 J10D/GEM0,4,3,0x0a0

source_identity=${value[statistics_source_identity]-}
executable_sha=${value[statistics_executable_sha256]-}
[[ $source_identity =~ ^[0-9a-f]{64}$ ]] || { echo "invalid statistics source identity" >&2; exit 1; }
[[ $executable_sha =~ ^[0-9a-f]{64}$ ]] || { echo "invalid statistics executable SHA-256" >&2; exit 1; }
actual_sha=$(sha256sum "$stats" | cut -d' ' -f1)
[[ $actual_sha == "$executable_sha" ]] || { echo "statistics executable SHA-256 mismatch" >&2; exit 1; }
grep -aFq "p4fab_stats_source_identity=$source_identity" "$stats" || {
  echo "statistics executable/source identity mismatch" >&2
  exit 1
}

{
  echo "STATISTICS_ABI_PASS"
  echo "statistics_abi_version=${value[statistics_abi_version]}"
  echo "statistics_port_count=${value[statistics_port_count]}"
  echo "statistics_counter_count=${value[statistics_counter_count]}"
  echo "statistics_source_identity=$source_identity"
  echo "statistics_executable_sha256=$actual_sha"
} > "$report"
cat "$report"
