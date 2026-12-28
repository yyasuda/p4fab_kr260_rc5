#!/usr/bin/env bash
set -euo pipefail

root=$(realpath "${1:-$(dirname -- "$0")/..}")
common=$root/runtime/five_port/common_07d5k.sh
[[ -f $common ]] || { echo "missing common helper: $common" >&2; exit 2; }

run_case() {
  local expectation=$1 value=$2 output rc=0
  output=$(bash -c 'source "$1"; require_generation_readback "$2"' bash "$common" "$value" 2>&1) || rc=$?
  case $expectation in
    pass)
      (( rc == 0 )) || { echo "expected PASS: $value: $output" >&2; exit 1; }
      ;;
    fail)
      (( rc != 0 )) || { echo "expected FAIL: $value" >&2; exit 1; }
      ;;
    *) echo "invalid test expectation: $expectation" >&2; exit 2;;
  esac
}

run_case pass 'status=0x0 generation=0x07d50003'
run_case pass 'status=0x0 generation=0x07D50003'
run_case fail 'status=0x0 generation=0x07d5003'
run_case fail 'status=0x0 generation=0x007d50003'
run_case fail 'status=0x0 generation=07d50003'
run_case fail 'status=0x0 generation=0x07d5000g'
run_case fail 'status=0x0 generation=0x07d50004'
run_case fail 'status=0x0'
run_case fail 'generation=0x07d50003 generation=0x07D50003'

echo LIFECYCLE_GENERATION_COMPARE_PASS
