#!/usr/bin/env bash
set -euo pipefail

[[ $# -eq 1 ]] || { echo "usage: $0 <five-port-runtime-release-directory>" >&2; exit 2; }
package_dir=$(realpath "$1")
target_host=${TARGET_HOST:-}
target_user=${TARGET_USER:-}
stage_base=${TARGET_STAGE_DIR:-/tmp/p4fab-five-port}
mgmt_iface=${MGMT_IFACE:-}

for tool in realpath scp ssh sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || { echo "missing install command: $tool" >&2; exit 2; }
done
[[ -n $target_host && $target_host =~ ^[A-Za-z0-9._:-]+$ ]] || { echo 'unsafe TARGET_HOST' >&2; exit 2; }
[[ -n $target_user && $target_user =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo 'unsafe TARGET_USER' >&2; exit 2; }
[[ $stage_base =~ ^/tmp/[A-Za-z0-9._/-]+$ && $stage_base != *..* ]] || {
  echo 'TARGET_STAGE_DIR must be a safe absolute path below /tmp' >&2; exit 2;
}

source "$(dirname "$0")/install_runtime_host_common.sh"
# 08-6-6a: KR260 USB management interface, required (no implicit default).
runtime_mgmt_iface_validate "$mgmt_iface" || exit 2
runtime_package_validate "$package_dir"
generation=$(sed -n 's/^generation_id=//p' "$package_dir/runtime-manifest")

target="$target_user@$target_host"
stage_dir="${stage_base}-${generation#0x}-$$"
echo "P4FAB_FIVE_PORT_INSTALL_TRANSFER generation=$generation target=$target:$stage_dir mgmt_iface=$mgmt_iface"
runtime_stage_remote "$target" "$stage_dir" "$package_dir" "$(dirname "$0")/../target/install_runtime_remote.sh"
runtime_remote_run "$target" "$stage_dir" "$package_dir" "$mgmt_iface"
echo "P4FAB_FIVE_PORT_INSTALL_PASS generation=$generation"
