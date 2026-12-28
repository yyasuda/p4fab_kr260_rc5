#!/usr/bin/env bash
set -euo pipefail

root=$(realpath "${1:?project root is required}")
build=$(realpath "${2:?build root is required}")
provenance="$build/p4/provenance.env"
test -s "$provenance"
source "$provenance"

xci="$build/p4/vivado_project/ip/vitis_net_p4_core/vitis_net_p4_core.xci"
main_json="${xci%/*}/main.json"
p4info="$build/p4/p4info/p4fab.p4info.json"
runtime_env="$build/p4/runtime-config.env"

check_hash() {
  local label=$1 expected=$2 file=$3 actual
  test -s "$file"
  actual=$(sha256sum "$file" | cut -d' ' -f1)
  test "$actual" = "$expected" || {
    echo "P4 provenance mismatch: $label expected=$expected actual=$actual file=$file" >&2
    exit 1
  }
}

check_hash p4_source "$p4_source_sha256" "$root/p4/main.p4"
check_hash xci "$xci_sha256" "$xci"
check_hash main_json "$main_json_sha256" "$main_json"
check_hash p4info "$p4info_sha256" "$p4info"
check_hash runtime_env "$runtime_env_sha256" "$runtime_env"

current_input=$(
  tmp=$(mktemp)
  "$root/scripts/p4_input_identity.sh" "$root" "$tmp" >/dev/null
  value=$(sed -n 's/^p4_input_identity=//p' "$tmp")
  rm -f "$tmp"
  printf '%s' "$value"
)
test "$current_input" = "$p4_input_identity" || {
  echo "P4 input identity mismatch: recorded=$p4_input_identity current=$current_input" >&2
  exit 1
}
echo "P4_PROVENANCE_PASS compile_identity=$p4_compile_identity"
