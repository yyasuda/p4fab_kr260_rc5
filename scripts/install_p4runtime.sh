#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<USAGE
usage: $0 --package DIR --server BIN --server-sha256 SHA --server-config YAML --grpc-addr HOST:PORT

  environment (required): TARGET_HOST, TARGET_USER, MGMT_IFACE, P4RUNTIME_PYTHON
  MGMT_IFACE is the name of the KR260's USB management interface (on the KR260,
  not on this Host).  The install stops unless it exists, is USB, carries the
  SSH session and has carrier.
  environment (optional): TARGET_STAGE_DIR (default /tmp/p4fab-p4runtime)
  P4RUNTIME_PYTHON is a Python with p4runtime-shell 0.0.6, used on this Host
  to run scripts/check_p4runtime_connection.py after the install.
USAGE
  exit 2
}
die() { echo "$*" >&2; exit 2; }
package= server= server_sha= server_config= grpc_addr=
while [[ $# -gt 0 ]]; do
  case $1 in
    --package) package=${2:?}; shift 2;;
    --server) server=${2:?}; shift 2;;
    --server-sha256) server_sha=${2:?}; shift 2;;
    --server-config) server_config=${2:?}; shift 2;;
    --grpc-addr) grpc_addr=${2:?}; shift 2;;
    *) usage;;
  esac
done
[[ -n $package && -n $server && -n $server_sha && -n $server_config && -n $grpc_addr ]] || usage

# Everything below up to runtime_stage_remote is a Host-only pre-check: nothing
# is sent to the KR260 until all required settings and the checker are usable.
for tool in realpath scp ssh sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "missing install command: $tool"
done
# Same address rule as target/install_runtime_remote.sh, checked before transfer.
[[ $grpc_addr =~ ^[A-Za-z0-9._-]+:[0-9]+$ ]] || die "invalid --grpc-addr (HOST:PORT): $grpc_addr"
(( 10#${grpc_addr##*:} >= 1 && 10#${grpc_addr##*:} <= 65535 )) || die "invalid gRPC port: $grpc_addr"
target_user=${TARGET_USER:-}; target_host=${TARGET_HOST:-}; stage_base=${TARGET_STAGE_DIR:-/tmp/p4fab-p4runtime}
[[ -n $target_host && $target_host =~ ^[A-Za-z0-9._:-]+$ ]] || die "unsafe TARGET_HOST"
[[ -n $target_user && $target_user =~ ^[a-z_][a-z0-9_-]*$ ]] || die "unsafe TARGET_USER"
[[ $stage_base =~ ^/tmp/[A-Za-z0-9._/-]+$ && $stage_base != *..* ]] || die "TARGET_STAGE_DIR must be a safe absolute path below /tmp"
mgmt_iface=${MGMT_IFACE:-}

package=$(realpath "$package"); server=$(realpath "$server"); server_config=$(realpath "$server_config")
source "$(dirname "$0")/install_runtime_host_common.sh"
# 08-6-6a: KR260 USB management interface, required (no implicit default).
runtime_mgmt_iface_validate "$mgmt_iface" || exit 2
runtime_package_validate "$package"
[[ -f $server && $server_sha =~ ^[0-9a-f]{64}$ ]] || die "invalid Server or SHA-256"
printf '%s  %s\n' "$server_sha" "$server" | sha256sum --check --status || die "Server SHA-256 mismatch"
grep -Eq '^[[:space:]]*targetConfig:' "$server_config" || die "Server YAML lacks targetConfig"
grep -Eq '^[[:space:]]*p4Info:' "$server_config" || die "Server YAML lacks p4Info"
grep -q '/tmp/' "$server_config" && die "Server YAML depends on temporary staging"

# The remote loader's listen check is only a transport check.  After the
# install, the checker confirms StreamChannel arbitration and P4Info retrieval.
# Confirm here, before any transfer, that it can run with this package.
checker="$(dirname "$0")/check_p4runtime_connection.py"
[[ -n ${P4RUNTIME_PYTHON:-} ]] || die "P4RUNTIME_PYTHON is not set (Python with p4runtime-shell 0.0.6)"
python_bin=$(command -v -- "$P4RUNTIME_PYTHON") || die "P4RUNTIME_PYTHON is not executable: $P4RUNTIME_PYTHON"
[[ -f $checker ]] || die "P4Runtime checker is missing: $checker"
"$python_bin" "$checker" --offline-check --p4info-json "$package/p4fab.p4info.json" \
  || die "P4Runtime checker cannot run with P4RUNTIME_PYTHON=$python_bin"

target="$target_user@$target_host"; package_id=$(sed -n 's/^package_id=//p' "$package/runtime-manifest")
stage_dir="${stage_base}-${package_id%-r*}-$$"
echo "P4FAB_P4RUNTIME_INSTALL_TRANSFER package=$package_id target=$target:$stage_dir mgmt_iface=$mgmt_iface"
runtime_stage_remote "$target" "$stage_dir" "$package" "$(dirname "$0")/../target/install_runtime_remote.sh" "$server" "$server_config"
runtime_remote_run "$target" "$stage_dir" "$package" "$mgmt_iface" "$server" "$server_sha" "$grpc_addr"

"$python_bin" "$checker" --grpc-addr "$grpc_addr" --p4info-json "$package/p4fab.p4info.json"
echo "P4FAB_P4RUNTIME_INSTALL_PASS package=$package_id"
