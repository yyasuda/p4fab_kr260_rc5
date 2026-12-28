#!/usr/bin/env bash
set -euo pipefail

root=$(realpath "${1:?project root is required}")
build=$(realpath "${2:?build root is required}")
out=${3:?output file is required}
input="$build/p4/input-identity.env"
xci="$build/p4/vivado_project/ip/vitis_net_p4_core/vitis_net_p4_core.xci"
main_json="${xci%/*}/main.json"
p4info="$build/p4/p4info/p4fab.p4info.json"
runtime_env="$build/p4/runtime-config.env"

for f in "$input" "$xci" "$main_json" "$p4info" "$runtime_env"; do
  test -s "$f" || { echo "missing P4 provenance input: $f" >&2; exit 1; }
done

tmp="${out}.tmp"
{
  echo 'format_version=1'
  grep '^p4_input_identity=' "$input"
  printf 'p4_source_sha256=%s\n' "$(sha256sum "$root/p4/main.p4" | cut -d' ' -f1)"
  printf 'xci_sha256=%s\n' "$(sha256sum "$xci" | cut -d' ' -f1)"
  printf 'main_json_sha256=%s\n' "$(sha256sum "$main_json" | cut -d' ' -f1)"
  printf 'p4info_sha256=%s\n' "$(sha256sum "$p4info" | cut -d' ' -f1)"
  printf 'runtime_env_sha256=%s\n' "$(sha256sum "$runtime_env" | cut -d' ' -f1)"
} > "$tmp"
compile_identity=$(sha256sum "$tmp" | cut -d' ' -f1)
echo "p4_compile_identity=$compile_identity" >> "$tmp"
mv "$tmp" "$out"
echo "$compile_identity"
