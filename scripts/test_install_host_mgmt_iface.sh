#!/usr/bin/env bash
# 08-6-6a: Host-side MGMT_IFACE contract of the standard installers.
# - Valid MGMT_IFACE reaches the KR260 loader command as --mgmt-iface on every
#   standard entry point (install_five_port_runtime.sh, install_runtime.sh,
#   install_p4runtime.sh, make install in environment and command-line form).
# - Missing, empty or unsafe values are rejected on the Host with exit 2 and
#   zero ssh/scp invocations.
# ssh/scp/P4RUNTIME_PYTHON are mocks; nothing is sent anywhere and no build runs
# (`make -o runtime` keeps the runtime target untouched).
set -euo pipefail
root=$(realpath "${1:-$(dirname -- "$0")/..}")
t=$(mktemp -d /tmp/p4fab-mgmt-host-test.XXXXXX)
trap 'rm -rf -- "$t"' EXIT INT TERM HUP
log=$t/calls.log

pkg=$t/package; mkdir -p "$pkg/runtime-helper"
for n in p4fab_kr260.bit.bin p4fab_kr260.xsa main.json p4fab.p4info.json libvitisnetp4drv.a vitis_net_p4_core_defs.h \
         runtime-config.env target-config.json hardware-abi.env table_info table_reset table_api_test p4fab-stats p4fab-load \
         main.p4 p4-provenance.env statistics-abi.env; do printf '%s\n' "$n" > "$pkg/$n"; done
for n in common apply rearm prepare audit wait-management; do printf '%s\n' "$n" > "$pkg/runtime-helper/$n.sh"; done
printf 'format_version=5\nendpoint_count=5\ngeneration_id=0x085E0001\npackage_revision=10\npackage_id=%s-r10\nmatching_identity_version=2\n' "$(printf 'a%.0s' {1..64})" > "$pkg/runtime-manifest"
abi=$root/linux-platform/manifests/hardware-abi.env
{ grep -v '^\(format_version\|endpoint_count\)=' "$abi"; echo "hardware_abi_descriptor_sha256=$(sha256sum "$abi" | cut -d' ' -f1)"
  sed -n 's/^\(platform_version\|csr_register_layout_sha256\|kernel_release\|kernel_build\)=/required_&/p' "$root/config/platform-compatibility.env"; } >> "$pkg/runtime-manifest"
(cd "$pkg" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS)
server=$t/vnp4rs; printf 'server\n' > "$server"; server_sha=$(sha256sum "$server" | awk '{print $1}')
yaml=$t/server.yaml; printf 'targetConfig: target-config.json\np4Info: p4fab.p4info.json\n' > "$yaml"

bin=$t/bin; mkdir -p "$bin"
cat > "$bin/ssh" <<'EOF'
#!/usr/bin/env bash
echo "SSH $*" >> "$MOCK_LOG"
while [[ $1 == -* && $1 != -- ]]; do shift; done; [[ $1 == -- ]] && shift
shift   # target
cmd=$*
if [[ $cmd == *install_runtime_remote.sh* ]]; then
  python3 -I -c 'import shlex,sys; a=shlex.split(sys.argv[1].split("&&",1)[1]); print("REMOTE_ARGV\t" + "\t".join(a))' "$cmd" >> "$MOCK_LOG"
fi
exit 0
EOF
cat > "$bin/scp" <<'EOF'
#!/usr/bin/env bash
echo "SCP $*" >> "$MOCK_LOG"
EOF
cat > "$bin/checker-python" <<'EOF'
#!/usr/bin/env bash
echo "CHECKER $*" >> "$MOCK_LOG"
EOF
chmod 0755 "$bin"/*
export MOCK_LOG=$log PATH="$bin:$PATH"
pass=0

# want: 0 for success, otherwise the expected Host error text.
# Common environment for each case: the Host session's own MGMT_IFACE is always
# replaced, never inherited from the caller.
run() {  # name expected_rc mgmt(@unset for unset) command...
  local name=$1 want=$2 mgmt=$3; shift 3
  : > "$log"; local rc=0 out=$t/$name.out
  if [[ $mgmt == @unset ]]; then
    env -u MGMT_IFACE TARGET_HOST=kr260-test TARGET_USER=ubuntu TARGET_STAGE_DIR=/tmp/p4fab-mgmt-host-stage \
      P4RUNTIME_PYTHON="$bin/checker-python" "$@" > "$out" 2>&1 || rc=$?
  else
    env MGMT_IFACE="$mgmt" TARGET_HOST=kr260-test TARGET_USER=ubuntu TARGET_STAGE_DIR=/tmp/p4fab-mgmt-host-stage \
      P4RUNTIME_PYTHON="$bin/checker-python" "$@" > "$out" 2>&1 || rc=$?
  fi
  local ssh scp; ssh=$(grep -c '^SSH ' "$log" || true); scp=$(grep -c '^SCP ' "$log" || true)
  if [[ $want == 0 ]]; then
    [[ $rc == 0 ]] || { echo "$name: rc=$rc" >&2; cat "$out" >&2; exit 1; }
    local argv; argv=$(grep '^REMOTE_ARGV' "$log") || { echo "$name: no remote loader command" >&2; exit 1; }
    [[ $(grep -c '^REMOTE_ARGV' "$log") == 1 ]] || { echo "$name: loader run more than once" >&2; exit 1; }
    # exactly one --mgmt-iface, immediately followed by the exact value
    [[ $(tr '\t' '\n' <<<"$argv" | grep -cx -- '--mgmt-iface') == 1 ]] || { echo "$name: --mgmt-iface count" >&2; exit 1; }
    [[ $(tr '\t' '\n' <<<"$argv" | grep -x -A1 -- '--mgmt-iface' | tail -1) == "$mgmt" ]] || { echo "$name: wrong --mgmt-iface value: $argv" >&2; exit 1; }
    # RC5.2: the platform check travels with the loader
    grep -q '^SCP .*/scripts/verify_platform_contract.py .*/config/platform-compatibility.env ' "$log" || { echo "$name: platform check not sent" >&2; exit 1; }
    echo "HOST_CASE_PASS case=$name rc=0 ssh=$ssh scp=$scp mgmt_iface=$mgmt"
  else
    [[ $rc != 0 ]] || { echo "$name: unexpectedly passed" >&2; exit 1; }
    [[ $ssh == 0 && $scp == 0 ]] || { echo "$name: ssh=$ssh scp=$scp before rejection" >&2; exit 1; }
    grep -q -- "$want" "$out" || { echo "$name: missing error '$want'" >&2; cat "$out" >&2; exit 1; }
    echo "HOST_CASE_PASS case=$name rc=$rc ssh=0 scp=0 error=$(head -1 "$out")"
  fi
  pass=$((pass + 1))
}

five=("$root/scripts/install_five_port_runtime.sh" "$pkg")
compat=("$root/scripts/install_runtime.sh" "$pkg")
p4r=("$root/scripts/install_p4runtime.sh" --package "$pkg" --server "$server" --server-sha256 "$server_sha" --server-config "$yaml" --grpc-addr 192.0.2.56:50051)
mk=(make -s -C "$root" -o runtime install FIVE_PORT_RUNTIME_DIR="$pkg")

run five-valid 0 usbmgmt9 "${five[@]}"
run compat-valid 0 usbmgmt9 "${compat[@]}"
run p4runtime-valid 0 usbmgmt9 "${p4r[@]}"
run make-env-valid 0 usbmgmt9 "${mk[@]}"
: > "$log"; rc=0
env -u MGMT_IFACE TARGET_HOST=kr260-test TARGET_USER=ubuntu TARGET_STAGE_DIR=/tmp/p4fab-mgmt-host-stage \
  "${mk[@]}" MGMT_IFACE=usbcli7 > "$t/make-cli.out" 2>&1 || rc=$?
[[ $rc == 0 ]] && grep -q "$(printf '^REMOTE_ARGV\t.*\t--mgmt-iface\tusbcli7')" "$log" || { echo "make-cli-valid failed rc=$rc" >&2; cat "$t/make-cli.out" >&2; exit 1; }
echo "HOST_CASE_PASS case=make-cli-valid rc=0 mgmt_iface=usbcli7"; pass=$((pass + 1))

for entry in five compat p4r; do
  declare -n cmd=$entry
  run "$entry-unset" "MGMT_IFACE is not set" @unset "${cmd[@]}"
  run "$entry-empty" "MGMT_IFACE is not set" '' "${cmd[@]}"
  run "$entry-metachar" "invalid MGMT_IFACE: must match" 'usb0;id' "${cmd[@]}"
  run "$entry-subst" "invalid MGMT_IFACE: must match" '$(id)' "${cmd[@]}"
  run "$entry-quote" "invalid MGMT_IFACE: must match" "usb0'x" "${cmd[@]}"
  run "$entry-space" "invalid MGMT_IFACE: must match" 'usb 0' "${cmd[@]}"
  run "$entry-path" "invalid MGMT_IFACE: must match" '../usb0' "${cmd[@]}"
  run "$entry-too-long" "invalid MGMT_IFACE: must match" usbmgmt901234567 "${cmd[@]}"
  run "$entry-eth0" "is a GEM datapath/CPU interface" eth0 "${cmd[@]}"
  run "$entry-eth1" "is a GEM datapath/CPU interface" eth1 "${cmd[@]}"
  run "$entry-eth2" "is a GEM datapath/CPU interface" eth2 "${cmd[@]}"
  unset -n cmd
done
run make-unset "MGMT_IFACE is not set" @unset "${mk[@]}"
# RC5.2: a package of another hardware ABI, for another platform, or of RC5.1 is refused before anything is sent.
for change in 's/^pl_generation=.*/pl_generation=0x07d60001/' 's/^hardware_abi_descriptor_sha256=./&0/' '/^gem0_role=/d' '/^required_/d' 's/^required_kernel_release=.*/required_kernel_release=6.8.0-1035-xilinx-06a1k2/' '/^required_platform_version=/d' 's/^package_revision=.*/package_revision=1/'; do
  bad=$t/bad-$pass; cp -r "$pkg" "$bad"; sed -i "$change" "$bad/runtime-manifest"
  (cd "$bad" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS)
  run "five-abi-$pass" PLATFORM_CONTRACT_FAIL usbmgmt9 "$root/scripts/install_five_port_runtime.sh" "$bad"
  run "p4r-abi-$pass" PLATFORM_CONTRACT_FAIL usbmgmt9 "$root/scripts/install_p4runtime.sh" --package "$bad" --server "$server" --server-sha256 "$server_sha" --server-config "$yaml" --grpc-addr 192.0.2.56:50051
done
echo "HOST_MGMT_IFACE_TEST_PASS cases=$pass"
