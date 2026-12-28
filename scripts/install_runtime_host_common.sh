#!/usr/bin/env bash
set -euo pipefail

# Host-side transport only.  The lifecycle sequence lives in
# target/install_runtime_remote.sh and is executed on the KR260.

# 08-6-6a: KR260-side USB management interface name (MGMT_IFACE).  It is
# required on every standard install path and has no implicit default.  The
# name rule (Linux IFNAMSIZ, no path or shell metacharacters) is the same as
# in target/install_runtime_remote.sh.  The GEM interfaces eth0/eth1 (J10D/J10C
# DATAPATH) and eth2 (CPU port) can never be the management interface.
runtime_mgmt_iface_validate() {
  local name=$1
  [[ -n $name ]] || { echo "MGMT_IFACE is not set (KR260 USB management interface name)" >&2; return 2; }
  [[ $name =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,14}$ ]] || { echo "invalid MGMT_IFACE: must match [A-Za-z0-9][A-Za-z0-9_.-]{0,14}" >&2; return 2; }
  case $name in
    eth0|eth1|eth2) echo "invalid MGMT_IFACE: $name is a GEM datapath/CPU interface" >&2; return 2;;
  esac
}

installer_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

runtime_package_validate() {
  local package_dir=$1
  [[ -d $package_dir && ! -L $package_dir ]] || { echo "invalid runtime package: $package_dir" >&2; return 2; }
  local required=(p4fab_kr260.bit.bin p4fab_kr260.xsa main.json p4fab.p4info.json
    libvitisnetp4drv.a vitis_net_p4_core_defs.h runtime-config.env target-config.json hardware-abi.env
    table_info table_reset table_api_test p4fab-stats p4fab-load runtime-manifest SHA256SUMS
    main.p4 p4-provenance.env statistics-abi.env runtime-helper/common.sh
    runtime-helper/apply.sh runtime-helper/rearm.sh runtime-helper/prepare.sh runtime-helper/audit.sh
    runtime-helper/wait-management.sh)
  local name
  for name in "${required[@]}"; do
    [[ -f $package_dir/$name && ! -L $package_dir/$name ]] || { echo "invalid package file: $name" >&2; return 2; }
  done
  (cd "$package_dir" && sha256sum --check --strict SHA256SUMS)
  local format endpoints
  format=$(sed -n 's/^format_version=//p' "$package_dir/runtime-manifest")
  endpoints=$(sed -n 's/^endpoint_count=//p' "$package_dir/runtime-manifest")
  [[ $format == 5 ]] || { echo "unsupported runtime manifest format: ${format:-missing}" >&2; return 2; }
  [[ $endpoints == 5 ]] || { echo "runtime package is not five-port" >&2; return 2; }
  # RC5.2: refuse a package of another hardware ABI before anything is sent.  The KR260
  # itself is checked by target/install_runtime_remote.sh.
  python3 -I -B "$installer_root/scripts/verify_platform_contract.py" build --manifest "$package_dir/runtime-manifest" \
    --compat "$installer_root/config/platform-compatibility.env" --descriptor "$installer_root/linux-platform/manifests/hardware-abi.env" \
    --layout "$installer_root/linux-platform/manifests/csr-register-layout.tsv" || return 2
}

runtime_stage_remote() {
  local target=$1 stage=$2 package_dir=$3 loader=$4 server=${5:-} config=${6:-}
  [[ $stage =~ ^/tmp/[A-Za-z0-9._/-]+$ && $stage != *..* ]] || { echo "unsafe stage" >&2; return 2; }
  ssh -- "$target" "umask 077 && test ! -e '$stage' && mkdir -p '$stage/package'"
  scp -r -- "$package_dir"/* "$target:$stage/package/"
  scp -- "$loader" "$target:$stage/install_runtime_remote.sh"
  scp -- "$installer_root/scripts/verify_platform_contract.py" "$installer_root/config/platform-compatibility.env" "$target:$stage/"
  if [[ -n $server ]]; then scp -- "$server" "$target:$stage/server.bin"; fi
  if [[ -n $config ]]; then scp -- "$config" "$target:$stage/server.yaml"; fi
}

runtime_remote_run() {
  local target=$1 stage=$2 package_dir=$3 mgmt_iface=$4 server=${5:-} server_sha=${6:-} grpc_addr=${7:-}
  runtime_mgmt_iface_validate "$mgmt_iface" || return 2
  local command="bash '$stage/install_runtime_remote.sh' --package '$stage/package' --mgmt-iface '$mgmt_iface'"
  if [[ -n $server ]]; then
    command+=" --server '$stage/server.bin' --server-sha256 '$server_sha' --server-config '$stage/server.yaml'"
    [[ -n $grpc_addr ]] && command+=" --grpc-addr '$grpc_addr'"
  fi
  ssh -t -- "$target" "cd '$stage' && $command"
}
