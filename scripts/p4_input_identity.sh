#!/usr/bin/env bash
set -euo pipefail

root=$(realpath "${1:?project root is required}")
out=${2:?output file is required}
tmp="${out}.tmp"

files=(
  p4/main.p4
  tcl/generate_p4_ip.tcl
  tcl/vnp4_table_ram_style_policy.tcl
  config/platform.mk
)

mkdir -p "$(dirname "$out")"
{
  echo 'format_version=1'
  for rel in "${files[@]}"; do
    test -f "$root/$rel"
    printf 'input_sha256[%s]=%s\n' "$rel" "$(sha256sum "$root/$rel" | cut -d' ' -f1)"
  done
} > "$tmp"
identity=$(sha256sum "$tmp" | cut -d' ' -f1)
echo "p4_input_identity=$identity" >> "$tmp"

if test -f "$out" && cmp -s "$tmp" "$out"; then
  rm -f "$tmp"
else
  mv "$tmp" "$out"
fi
echo "$identity"
