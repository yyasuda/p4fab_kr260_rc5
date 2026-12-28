#!/usr/bin/env bash
set -euo pipefail

: "${VIVADO_SETTINGS:?VIVADO_SETTINGS is required}"
: "${BOOTGEN:=bootgen}"
: "${CROSS_COMPILE:=aarch64-linux-gnu-}"
if [[ ! -r "$VIVADO_SETTINGS" ]]; then
  echo "Missing Vivado settings: $VIVADO_SETTINGS" >&2
  exit 2
fi
source "$VIVADO_SETTINGS"
command -v vivado >/dev/null
command -v "$BOOTGEN" >/dev/null
for tool in gcc ar readelf; do
  command -v "${CROSS_COMPILE}${tool}" >/dev/null
done
vivado -version | head -n 2
echo "BOOTGEN=$(command -v "$BOOTGEN")"
echo "CROSS_GCC=$(command -v "${CROSS_COMPILE}gcc")"
echo "P4FAB_CHECK_TOOLS_PASS"
