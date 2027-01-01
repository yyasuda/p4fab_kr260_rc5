#!/usr/bin/env bash
set -euo pipefail

[[ $# == 1 || $# == 2 ]] || { echo "usage: $0 RUNTIME_DIRECTORY [REPORT]" >&2; exit 2; }
runtime=$(realpath "$1")
report=${2:-/dev/stdout}
for file in p4fab-stats statistics-abi.env runtime-manifest SHA256SUMS; do
  [[ -f $runtime/$file && ! -L $runtime/$file ]] || { echo "missing runtime statistics input: $file" >&2; exit 1; }
done

(cd "$runtime" && sha256sum --check --strict SHA256SUMS >/dev/null)
verification=$(mktemp)
trap 'rm -f -- "$verification"' EXIT INT TERM HUP
"$(dirname -- "${BASH_SOURCE[0]}")/verify_statistics_abi.sh" \
  "$runtime/p4fab-stats" "$runtime/statistics-abi.env" "$verification" >/dev/null

get_one() {
  local file=$1 key=$2 found
  found=$(sed -n "s/^${key}=//p" "$file")
  [[ -n $found && $(grep -c "^${key}=" "$file") == 1 ]] || {
    echo "missing or duplicate runtime key: $key" >&2
    exit 1
  }
  printf '%s' "$found"
}

manifest="$runtime/runtime-manifest"
metadata="$runtime/statistics-abi.env"
for key in statistics_abi_version statistics_port_count statistics_counter_count \
           statistics_recirc_drop_packets_offset \
           statistics_source_identity statistics_executable_sha256; do
  [[ $(get_one "$manifest" "$key") == $(get_one "$metadata" "$key") ]] || {
    echo "runtime statistics metadata mismatch: $key" >&2
    exit 1
  }
done
[[ $(get_one "$manifest" endpoint_count) == 5 ]] || { echo "runtime endpoint count mismatch" >&2; exit 1; }
[[ $(get_one "$manifest" statistics_slot_j10b) == 0 &&
   $(get_one "$manifest" statistics_slot_j10a) == 1 &&
   $(get_one "$manifest" statistics_slot_cpu_gem2) == 2 &&
   $(get_one "$manifest" statistics_slot_j10c) == 3 &&
   $(get_one "$manifest" statistics_slot_j10d) == 4 ]] || {
  echo "runtime statistics slot mapping mismatch" >&2
  exit 1
}
actual_abi_sha=$(sha256sum "$metadata" | cut -d' ' -f1)
[[ $(get_one "$manifest" statistics_abi_descriptor_sha256) == "$actual_abi_sha" ]] || {
  echo "runtime statistics ABI descriptor SHA-256 mismatch" >&2
  exit 1
}

{
  echo "RUNTIME_STATISTICS_PASS"
  cat "$verification"
  echo "endpoint_count=5"
  echo "statistics_abi_descriptor_sha256=$actual_abi_sha"
} > "$report"
cat "$report"
