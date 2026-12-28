# Mock runtime package, commands, platform and network of the installer tests.  Sourced by
# test_five_port_install.sh and test_autoload.sh, which set root and test_root.
# RC5.2: the ABI part of a manifest or contract, from this repository's descriptor.
abi_values() {
  local d=$root/linux-platform/manifests/hardware-abi.env
  grep -v '^\(format_version\|endpoint_count\)=' "$d"; echo "hardware_abi_descriptor_sha256=$(sha256sum "$d" | cut -d' ' -f1)"
}
required_values() { sed -n 's/^\(platform_version\|csr_register_layout_sha256\|kernel_release\|kernel_build\)=/required_&/p' "$root/config/platform-compatibility.env"; }
resum() { (cd "$1" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS); }
# RC5.2: an installed Linux platform.  Its own check of the running system is a stub that
# returns P4FAB_MOCK_LIVE_RC (0 PASS, 1 FAIL, 3 UNVERIFIED).
make_platform() {
  local p=$1; mkdir -p "$p"
  { echo contract_version=1; echo endpoint_count=5; abi_values; grep -v '^#\|^format_version=\|^hardware_abi' "$root/config/platform-compatibility.env"; } > "$p/platform-contract.env"
  cat > "$p/check-platform.py" <<'EOF'
#!/usr/bin/env bash
echo "PLATFORM_LIVE_CHECK $*" >> "$P4FAB_MOCK_LOG"
echo "mock live check rc=${P4FAB_MOCK_LIVE_RC:-0}"; exit "${P4FAB_MOCK_LIVE_RC:-0}"
EOF
  chmod 0755 "$p/check-platform.py"
}

make_package() {
  local p=$1; mkdir -p "$p/runtime-helper"
  local names=(p4fab_kr260.bit.bin p4fab_kr260.xsa main.json p4fab.p4info.json libvitisnetp4drv.a vitis_net_p4_core_defs.h runtime-config.env target-config.json hardware-abi.env table_info table_reset table_api_test p4fab-stats main.p4 p4-provenance.env statistics-abi.env)
  local n; for n in "${names[@]}"; do printf '%s\n' "$n" > "$p/$n"; done
  cat > "$p/runtime-manifest" <<'EOF'
format_version=5
endpoint_count=5
generation_id=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
package_revision=10
package_id=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-r10
matching_identity_version=2
EOF
  { abi_values; required_values; } >> "$p/runtime-manifest"
  for n in common.sh apply.sh rearm.sh prepare.sh audit.sh wait-management.sh; do
    cat > "$p/runtime-helper/$n" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo HELPER_PLACEHOLDER "$*" "mgmt=${MGMT_IFACE:-UNSET}" >> "$P4FAB_MOCK_LOG"
[[ ${P4FAB_FAIL:-} != PLACEHOLDER ]] || { echo "mock helper failure: PLACEHOLDER" >&2; exit 17; }
EOF
    sed -i "s/PLACEHOLDER/${n%.sh}/g" "$p/runtime-helper/$n"
    if [[ $n == prepare.sh ]]; then
      # 08-6-4b: like the real helper, PREPARE requires RUN and leaves BOOTSTRAP.
      cat >> "$p/runtime-helper/$n" <<'EOF'
[[ ${P4FAB_FAIL:-} != prepare-gem1 || $1 != gem1 ]] || { echo "mock helper failure: prepare gem1" >&2; exit 17; }
[[ $(cat "$P4FAB_MOCK_GATE_DIR/$1") == run ]] || { echo "$1 is not RUN" >&2; exit 1; }
[[ ${P4FAB_FAIL:-} == prepare-leaves-run ]] || printf 'bootstrap\n' > "$P4FAB_MOCK_GATE_DIR/$1"
EOF
    fi
    if [[ $n == common.sh ]]; then
      # 08-6-4b: the loader sources the staged package's common.sh for the GEM
      # lifecycle (line/gem_gate) and the load precondition checks.
      cat > "$p/runtime-helper/$n" <<'EOF'
#!/usr/bin/env bash
mock_log() { echo "$*" >> "$P4FAB_MOCK_LOG"; }
# 08-6-6a: same resolution as the real common.sh.
# P4FAB_FAIL=helper-ignores-mgmt models a helper that does not honour MGMT_IFACE.
if [[ ${P4FAB_FAIL:-} == helper-ignores-mgmt ]]; then readonly mgmt_iface=enx020000000001
else readonly mgmt_iface=${MGMT_IFACE:-}; fi
die() { echo "ERROR: $*" >&2; exit 1; }
line() { local v; IFS= read -r v < "$1" || die "read failed: $1"; printf '%s\n' "$v"; }
gem_gate() { mock_log "GATE $1 mgmt=${MGMT_IFACE:-UNSET}"; case $1 in gem0|gem1) echo "$P4FAB_MOCK_GATE_DIR/$1";; *) die 'device must be gem0 or gem1';; esac; }
require_root() { mock_log CHECK_require_root; }
require_kernel() { mock_log CHECK_require_kernel; }
# Like the real helper, read the carrier of the resolved interface (mock sysfs).
require_management() { mock_log "CHECK_require_management mgmt=$mgmt_iface"; [[ $(line "$P4FAB_SYSFS_NET_ROOT/$mgmt_iface/carrier") == 1 ]] || die 'USB management carrier down'; }
require_both_roles() { mock_log CHECK_require_both_roles; [[ ${P4FAB_FAIL:-} != role-check ]] || die 'mock dual DATAPATH role failure'; }
require_bootstrap() {
  mock_log "CHECK_require_bootstrap $1"
  [[ $(line "$(gem_gate "$1")") == bootstrap ]] || die "$1 is not BOOTSTRAP"
  [[ ${P4FAB_FAIL:-} != bootstrap-check ]] || die "mock $1 RE/TE is on"
}
EOF
    fi
    # Match the real package contract: helpers are data files and are invoked
    # through sudo bash by the remote loader.
    chmod 0644 "$p/runtime-helper/$n"
  done
cat > "$p/table_reset" <<'EOF'
#!/usr/bin/env bash
echo "Nothing to reset." >> "$P4FAB_MOCK_LOG"
echo TABLE_RESET >> "$P4FAB_MOCK_LOG"
[[ ${P4FAB_FAIL:-} != table_reset ]] || { echo 'mock table_reset failure' >&2; exit 19; }
EOF
  chmod 0755 "$p/table_reset"
  cat > "$p/p4fab-load" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo LOAD >> "$P4FAB_MOCK_LOG"
[[ ${P4FAB_FAIL:-} != load ]] || { echo 'mock p4fab-load failure' >&2; exit 18; }
id=$(sed -n 's/^package_id=//p' "$1/runtime-manifest")
[[ ${P4FAB_PLATFORM_CHECKED:-} == "$id" ]] || { echo 'mock p4fab-load: not checked' >&2; exit 21; }
mkdir -p "$HOME/p4fab-runtime/releases/$id"
cp -a "$1/." "$HOME/p4fab-runtime/releases/$id/"
ln -sfn "releases/$id" "$HOME/p4fab-runtime/current"
EOF
  chmod 0755 "$p/p4fab-load"
  (cd "$p" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS)
}

make_fakebin() {
  local b=$1; mkdir -p "$b"
  cat > "$b/sudo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "SUDO $*" >> "$P4FAB_MOCK_LOG"
while [[ ${1:-} == -* ]]; do shift; done
# 08-6-6a: model sudo env_reset.  The caller's MGMT_IFACE (a decoy in this
# test) must not reach the privileged side; only PATH, HOME and the mock's own
# P4FAB_* plumbing are kept.
keep=(PATH="$PATH" HOME="$HOME")
while IFS= read -r -d '' kv; do [[ $kv == P4FAB_* ]] && keep+=("$kv"); done < <(env -0)
# RC5.2: the loader has no option for another platform directory; only this mock adds one.
[[ "$*" != *verify_platform_contract.py* ]] || set -- "$@" --platform-dir "$P4FAB_MOCK_PLATFORM"
exec env -i "${keep[@]}" "$@"
EOF
  cat > "$b/getent" <<'EOF'
#!/usr/bin/env bash
[[ $1 == passwd ]] && printf 'user:x:%s:%s::%s:/bin/bash\n' "$2" "$2" "${P4FAB_MOCK_HOME:-$HOME}"
EOF
  cat > "$b/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ -e "$P4FAB_SERVER_STATE" ]] && { echo 1234; exit 0; }
exit 1
EOF
  cat > "$b/pkill" <<'EOF'
#!/usr/bin/env bash
[[ ${P4FAB_FAIL:-} == stop ]] && exit 1
[[ ! -f ${P4FAB_SERVER_PID_FILE:-} ]] || { p=$(cat "$P4FAB_SERVER_PID_FILE"); kill "$p" 2>/dev/null; while kill -0 "$p" 2>/dev/null; do /bin/sleep 0.02; done; }
rm -f "$P4FAB_SERVER_STATE"
EOF
cat > "$b/ss" <<'EOF'
#!/usr/bin/env bash
[[ -e "$P4FAB_SERVER_LISTEN" ]] || exit 1
printf 'LISTEN 0 128 %s:%s 0.0.0.0:*\n' "${P4FAB_LISTEN_ADDR:-0.0.0.0}" "${P4FAB_GRPC_ADDR##*:}"
EOF
  cat > "$b/vnp4rs" <<'EOF'
#!/usr/bin/env bash
echo SERVER_START >> "$P4FAB_MOCK_LOG"
[[ ${P4FAB_FAIL:-} == start ]] && exit 1
touch "$P4FAB_SERVER_STATE"
[[ ${P4FAB_FAIL:-} != config-changes ]] || echo "#" >> "$2"
[[ ${P4FAB_FAIL:-} == listen-timeout ]] || touch "$P4FAB_SERVER_LISTEN"
echo $$ > "$P4FAB_SERVER_PID_FILE"
trap 'rm -f "$P4FAB_SERVER_STATE" "$P4FAB_SERVER_LISTEN" "$P4FAB_SERVER_PID_FILE"' EXIT
while :; do sleep 1; done
EOF
  cat > "$b/ip" <<'EOF'
#!/usr/bin/env bash
# mock: ip -o addr show dev IFACE
[[ $1 == -o && $2 == addr && $3 == show && $4 == dev ]] || exit 2
f="$P4FAB_SYSFS_NET_ROOT/$5/mock_addr"
[[ -f $f ]] && printf '2: %s    inet %s/24 brd 0.0.0.0 scope global %s\n' "$5" "$(cat "$f")" "$5"
exit 0
EOF
  chmod 0755 "$b"/*
}

# 08-6-6a: mock /sys/class/net.  MOCK_MGMT is deliberately not the validation
# NIC name.  Each entry: carrier and a device link (USB, GEM, non-USB, none).
MOCK_MGMT=usbmgmt9
make_netroot() {
  local d=$1 net=$1/net dev=$1/devices
  mkdir -p "$net" "$dev/platform/axi/fe200000.usb/xhci-hcd.1.auto/usb1/1-1/1-1:1.0" \
    "$dev/platform/axi/ff0c0000.ethernet" "$dev/platform/axi/ff0e0000.ethernet" "$dev/pci0000:00/0000:00:01.0"
  local usbdev=$dev/platform/axi/fe200000.usb/xhci-hcd.1.auto/usb1/1-1/1-1:1.0
  add_if() { mkdir -p "$net/$1"; printf '%s\n' "$2" > "$net/$1/carrier"; [[ -z $3 ]] || ln -s "$3" "$net/$1/device"; [[ -z ${4:-} ]] || printf '%s\n' "$4" > "$net/$1/mock_addr"; }
  add_if "$MOCK_MGMT" 1 "$usbdev" 192.0.2.56
  add_if enx020000000001 1 "$usbdev"
  add_if usbdown0 0 "$usbdev"
  add_if fakegem0 1 "$dev/platform/axi/ff0c0000.ethernet"
  add_if cpuport0 1 "$dev/platform/axi/ff0e0000.ethernet"
  add_if pcinic0 1 "$dev/pci0000:00/0000:00:01.0"
  add_if virt0 1 ""
}
