#!/usr/bin/env bash
set -euo pipefail
root=$(realpath "${1:-$(dirname -- "$0")/..}")
test_root=$(mktemp -d /tmp/p4fab-runtime-install-test.XXXXXX)
trap 'rm -rf -- "$test_root"' EXIT INT TERM HUP

source "$root/scripts/install_test_mocks.sh"

run_one() {
  local name=$1 fail=$2 want=$3 forbidden=$4 expected_error=${5:-}
  local d="$test_root/$name"; mkdir -p "$d"; cp -a "$test_root/package" "$d/package"
  cp "$test_root/server.bin" "$d/server.bin"; cp "$test_root/server.yaml" "$d/server.yaml"
  local log="$d/log"; : > "$log"
  export P4FAB_MOCK_LOG="$log" P4FAB_FAIL="$fail" HOME="$d/home"
  export P4FAB_SERVER_STATE="$d/server.state" P4FAB_SERVER_LISTEN="$d/listen"
  export P4FAB_SERVER_PID_FILE="$d/server.pid" P4FAB_GRPC_ADDR=192.0.2.56:50051 P4FAB_LISTEN_ADDR=0.0.0.0
  if [[ $name == grpc-addr ]]; then
    export P4FAB_GRPC_ADDR=127.0.0.1:50052 P4FAB_LISTEN_ADDR=127.0.0.1
  fi
  # RC5.2: the installer directory as runtime_stage_remote makes it, and the active platform.
  mkdir -p "$d/installer"; cp "$root/target/install_runtime_remote.sh" "$root/scripts/verify_platform_contract.py" "$root/config/platform-compatibility.env" "$d/installer/"
  export P4FAB_MOCK_PLATFORM="$d/platform" P4FAB_MOCK_LIVE_RC=0; unset P4FAB_MOCK_HOME; make_platform "$P4FAB_MOCK_PLATFORM"
  local r=$HOME/p4fab-runtime; mkdir -p "$HOME"
  case ${CASE_ROOT[$name]:-existing} in
    new) ;;
    existing) mkdir -p "$r" ;;
    kept) mkdir -m 0750 "$r"; mkdir "$r/releases" "$r/my-notes"; echo keep > "$r/my-notes/a"; ln -s my-notes/a "$r/link" ;;
    file) echo mine > "$r" ;;
    link) mkdir "$HOME/elsewhere"; ln -s elsewhere "$r" ;;
    dangling) ln -s nowhere "$r" ;;
    fifo) mkfifo "$r" ;;
    world) mkdir "$r"; chmod 0777 "$r" ;;
    foreign) mkdir "$r" ;;     # covered by a directory of another user below
    readonly) mkdir -m 0555 "$r" ;;
    sub-file) mkdir "$r"; echo mine > "$r/releases" ;;
    sub-link) mkdir "$r" "$HOME/elsewhere"; ln -s ../elsewhere "$r/servers" ;;
    current-dir) mkdir -p "$r/current" ;;
  esac
  case $name in
    platform-missing) rm -r "$P4FAB_MOCK_PLATFORM" ;;
    platform-abi) sed -i 's/^gem1_control_base=.*/gem1_control_base=0xA0006000/' "$P4FAB_MOCK_PLATFORM/platform-contract.env" ;;
    platform-descriptor) sed -i 's/^hardware_abi_descriptor_sha256=./hardware_abi_descriptor_sha256=x/' "$P4FAB_MOCK_PLATFORM/platform-contract.env" ;;
    platform-dev) sed -i 's/^platform_version=.*/platform_version=rc5.2-dev/' "$P4FAB_MOCK_PLATFORM/platform-contract.env" ;;
    platform-version) sed -i 's/^platform_version=.*/platform_version=rc6/' "$P4FAB_MOCK_PLATFORM/platform-contract.env" ;;
    platform-kernel) sed -i 's/^kernel_release=.*/kernel_release=6.8.0-1036-xilinx/' "$P4FAB_MOCK_PLATFORM/platform-contract.env" ;;
    platform-not-running) export P4FAB_MOCK_LIVE_RC=1 ;;
    platform-unverified) export P4FAB_MOCK_LIVE_RC=3 ;;
    package-abi) sed -i 's/^pl_generation=.*/pl_generation=0x07d60001/' "$d/package/runtime-manifest"; (cd "$d/package" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS) ;;
    package-rc51) sed -i '/^required_/d; s/^package_revision=.*/package_revision=1/' "$d/package/runtime-manifest"; resum "$d/package" ;;
    package-partial) sed -i '/^required_kernel_build=/d' "$d/package/runtime-manifest"; resum "$d/package" ;;
    package-kernel) sed -i 's/^required_kernel_release=.*/required_kernel_release=6.8.0-1035-xilinx-06a1k2/' "$d/package/runtime-manifest"; resum "$d/package" ;;
    package-version) sed -i 's/^required_platform_version=.*/required_platform_version=rc6/' "$d/package/runtime-manifest"; resum "$d/package" ;;
    package-revision) sed -i 's/^package_revision=.*/package_revision=1/' "$d/package/runtime-manifest"; resum "$d/package" ;;
    platform-rc51-kernel) sed -i 's/^kernel_release=.*/kernel_release=6.8.0-1035-xilinx-06a1k2/' "$P4FAB_MOCK_PLATFORM/platform-contract.env" ;;
    installer-no-check) rm "$d/installer/verify_platform_contract.py" ;;
    installer-no-table) rm "$d/installer/platform-compatibility.env" ;;
    home-other) mkdir "$d/other"; export P4FAB_MOCK_HOME="$d/other" ;;
    home-not-owned) export P4FAB_MOCK_HOME=/usr ;;
  esac
  tree() { (cd "$HOME" && find . -printf '%p %y %m %u %l\n' | sort; find "$HOME" -type f -exec sha256sum {} + | sort); }
  local before; before=$(tree)
  # 08-6-4b: GEM lifecycle per case (default BOOTSTRAP/BOOTSTRAP, the state
  # after boot and after PREPARE).  "missing" leaves the sysfs file absent.
  export P4FAB_MOCK_GATE_DIR="$d/gates"; mkdir -p "$P4FAB_MOCK_GATE_DIR"
  # 08-6-6a: the caller's MGMT_IFACE is a decoy; only --mgmt-iface may count.
  export MGMT_IFACE=decoy-leak0 P4FAB_SYSFS_NET_ROOT="$d/sys/net"; make_netroot "$d/sys"
  unset SSH_CONNECTION
  export P4FAB_RUN_ROOT="$d/run"; mkdir -p "$P4FAB_RUN_ROOT/lock"
  [[ -z ${CASE_SSH[$name]:-} ]] || export SSH_CONNECTION="198.51.100.7 50000 ${CASE_SSH[$name]} 22"
  local gems=${CASE_GEMS[$name]:-bootstrap/bootstrap}
  [[ ${gems%/*} == missing ]] || printf '%s\n' "${gems%/*}" > "$P4FAB_MOCK_GATE_DIR/gem0"
  [[ ${gems#*/} == missing ]] || printf '%s\n' "${gems#*/}" > "$P4FAB_MOCK_GATE_DIR/gem1"
  if [[ $name == prepare-failure || -n ${CASE_CURRENT[$name]:-} ]]; then
    mkdir -p "$HOME/p4fab-runtime/releases/old/runtime-helper"
    cp "$d/package/runtime-helper/prepare.sh" "$HOME/p4fab-runtime/releases/old/runtime-helper/prepare.sh"
    ln -s "releases/old" "$HOME/p4fab-runtime/current"
  fi
  [[ $name != server && $name != serverless-existing && -z ${CASE_RUNNING[$name]:-} ]] || : > "$P4FAB_SERVER_STATE"
  if [[ $name == package-mismatch ]]; then printf x >> "$d/package/main.json"; fi
  local extra=()
  if [[ $name == server || $name == existing-server-dir || $name == grpc-addr || $name == server-sha-mismatch || $name == persistent-yaml-mismatch || $name == start-failure || $name == listen-timeout || -n ${CASE_SERVER[$name]:-} ]]; then
    extra=(--server "$d/server.bin" --server-sha256 "$(sha256sum "$d/server.bin" | awk '{print $1}')" --server-config "$d/server.yaml")
    extra+=(--grpc-addr "$P4FAB_GRPC_ADDR")
  fi
  if [[ $name == server-sha-mismatch ]]; then extra[3]=$(printf '0%.0s' {1..64}); fi
  if [[ $name == persistent-yaml-mismatch ]]; then
    mkdir -p "$HOME/p4fab-runtime/server-configs/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-r10"
    printf 'targetConfig: wrong-target.json\np4Info: wrong-p4info.json\n' > "$HOME/p4fab-runtime/server-configs/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-r10/server.yaml"
  fi
  if [[ $name == existing-server-dir ]]; then
    local server_id; server_id=$(sha256sum "$d/server.bin" | awk '{print $1}')
    mkdir -p "$HOME/p4fab-runtime/servers/$server_id"
    cp "$d/server.bin" "$HOME/p4fab-runtime/servers/$server_id/vnp4rs"
  fi
  local mgmt_args=(--mgmt-iface "$MOCK_MGMT") expect_mgmt=$MOCK_MGMT
  if [[ -v CASE_MGMT[$name] ]]; then
    expect_mgmt=${CASE_MGMT[$name]}
    if [[ $expect_mgmt == @absent ]]; then mgmt_args=(); else mgmt_args=(--mgmt-iface "$expect_mgmt"); fi
  fi
  if [[ $name == real-common ]]; then
    cp "$REAL_COMMON" "$d/package/runtime-helper/common.sh"
    (cd "$d/package" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS)
    mkdir -p "$P4FAB_SYSFS_NET_ROOT/lo"; printf '1\n' > "$P4FAB_SYSFS_NET_ROOT/lo/carrier"
    ln -s "$(readlink "$P4FAB_SYSFS_NET_ROOT/$MOCK_MGMT/device")" "$P4FAB_SYSFS_NET_ROOT/lo/device"
  fi
  local as=()
  # A directory of another user: /usr/share, bind-mounted in a private namespace.
  [[ $name != root-foreign ]] || as=(unshare --user --map-root-user --mount bash -c 'mount --bind /usr/share "$1"; u=$2 g=$3; shift 3; exec unshare --user --map-user="$u" --map-group="$g" "$@"' _ "$r" "$(id -u)" "$(id -g)")
  if "${as[@]}" env PATH="$test_root/bin:$PATH" bash "$d/installer/install_runtime_remote.sh" --package "$d/package" "${mgmt_args[@]}" "${extra[@]}" >"$d/out" 2>&1; then
    [[ -z $fail ]] || { echo "$name unexpectedly passed" >&2; return 1; }
  else
    [[ -n $fail ]] || { cat "$d/out" >&2; return 1; }
  fi
  local loads; loads=$(grep -c '^LOAD$' "$log" || true)
  if [[ $name == prepare-failure || $name == package-mismatch || $name == server-sha-mismatch || $name == serverless-existing || $name == persistent-yaml-mismatch || -n ${CASE_NOLOAD[$name]:-} ]]; then
    [[ $loads -eq 0 ]] || { echo "$name expected LOAD count 0, got $loads" >&2; return 1; }
  else
    [[ $loads -eq 1 ]] || { echo "$name expected LOAD count 1, got $loads" >&2; return 1; }
  fi
  [[ -z $want || $(grep -c "$want" "$log" || true) -ge 1 ]] || { echo "$name missing $want" >&2; return 1; }
  [[ -z $forbidden || $(grep -c "$forbidden" "$log" || true) -eq 0 ]] || { echo "$name ran $forbidden" >&2; return 1; }
  [[ -z $expected_error || $(grep -F -c "$expected_error" "$d/out" || true) -ge 1 ]] || { echo "$name missing error: $expected_error" >&2; return 1; }
  # 08-6-4b: PREPARE, when run, precedes the load precondition and the load.
  local prep_line load_line pre_line
  prep_line=$( (grep -n '^HELPER_prepare' "$log" || true) | tail -1 | cut -d: -f1)
  load_line=$( (grep -n '^LOAD$' "$log" || true) | head -1 | cut -d: -f1)
  pre_line=$( (grep -n '^CHECK_require_bootstrap gem1' "$log" || true) | tail -1 | cut -d: -f1)
  if [[ -n $load_line ]]; then
    [[ -n $pre_line && $pre_line -lt $load_line ]] || { echo "$name: load without BOOTSTRAP precondition" >&2; return 1; }
    [[ -z $prep_line || $prep_line -lt $pre_line ]] || { echo "$name: PREPARE after precondition" >&2; return 1; }
  fi
  # 08-6-6a: every privileged helper and check saw exactly the --mgmt-iface value.
  local seen; seen=$(grep -o 'mgmt=[^ ]*' "$log" | sort -u | tr '\n' ' ' || true)
  if [[ $name == mgmt-helper-mismatch ]]; then
    # The modelled non-conforming helper resolves the default; the loader must reject it.
    [[ $seen == "mgmt=enx020000000001 " ]] || { echo "$name: unexpected helper resolution '$seen'" >&2; return 1; }
  elif [[ -n $seen ]]; then
    [[ $seen == "mgmt=$expect_mgmt " ]] || { echo "$name: MGMT_IFACE seen '$seen', expected '$expect_mgmt'" >&2; return 1; }
  fi
  if [[ -z $fail ]]; then
    local h; for h in 'GATE gem0' 'GATE gem1' CHECK_require_management HELPER_apply HELPER_rearm HELPER_audit; do
      grep -q "^$h.*mgmt=$expect_mgmt\$" "$log" || { echo "$name: $h did not receive mgmt=$expect_mgmt" >&2; return 1; }
    done
    [[ $gems != run/run ]] || grep -q "^HELPER_prepare gem1 mgmt=$expect_mgmt\$" "$log" || { echo "$name: PREPARE did not receive mgmt" >&2; return 1; }
    [[ $gems != bootstrap/bootstrap ]] || ! grep -q '^HELPER_prepare' "$log" || { echo "$name: PREPARE ran from BOOTSTRAP" >&2; return 1; }
    grep -q "P4FAB_REMOTE_MGMT_PASS iface=$expect_mgmt " "$d/out" || { echo "$name: no management preflight PASS" >&2; return 1; }
  fi
  if [[ -n ${CASE_MGMTFAIL[$name]:-} ]]; then
    # Rejected before any state change: no Server stop, no PREPARE, no lifecycle read, no load.
    ! grep -qE 'pkill|^HELPER_|^GATE|^LOAD$' "$log" || { echo "$name: state change before management rejection" >&2; cat "$log" >&2; return 1; }
    [[ -z ${CASE_RUNNING[$name]:-} || -e $P4FAB_SERVER_STATE ]] || { echo "$name: running Server was stopped" >&2; return 1; }
    rm -f "$P4FAB_SERVER_STATE"
  fi
  # RC5.2: a refusal leaves the home directory exactly as it was; a success checked the platform first.
  if [[ -n ${CASE_UNCHANGED[$name]:-} ]]; then
    [[ $(tree) == "$before" ]] || { echo "$name: the home directory was changed" >&2; return 1; }
  fi
  if [[ -z $fail ]]; then
    local live; live=$( (grep -n '^PLATFORM_LIVE_CHECK .*--stage running --mgmt-iface' "$log" || true) | head -1 | cut -d: -f1)
    local first; first=$( (grep -nE 'pkill|^GATE|^HELPER_|^LOAD$' "$log" || true) | head -1 | cut -d: -f1)
    [[ -n $live && $live -lt $first ]] || { echo "$name: no platform check before the first change" >&2; return 1; }
    [[ $(stat -c '%F %u' "$r") == "directory $(id -u)" ]] || { echo "$name: runtime root type or owner" >&2; return 1; }
    case ${CASE_ROOT[$name]:-} in
      new) [[ $(stat -c %a "$r") == 755 ]] && grep -q 'RUNTIME_ROOT_PASS .* state=new' "$d/out" || { echo "$name: runtime root not created" >&2; return 1; } ;;
      kept) [[ $(stat -c %a "$r") == 750 && $(<"$r/link") == keep && $(readlink "$r/link") == my-notes/a ]] || { echo "$name: existing content changed" >&2; return 1; } ;;
    esac
  fi
  [[ ${CASE_ROOT[$name]:-} != readonly ]] || chmod 0755 "$r"
  if [[ $name == real-common ]]; then
    grep -q 'P4FAB_REMOTE_MGMT_PASS iface=lo ' "$d/out" || { echo "real-common: real helper did not resolve lo" >&2; cat "$d/out" >&2; return 1; }
  fi
  if [[ -f $P4FAB_SERVER_PID_FILE ]]; then
    kill "$(cat "$P4FAB_SERVER_PID_FILE")" 2>/dev/null || true
    for _ in {1..20}; do [[ ! -e $P4FAB_SERVER_STATE ]] && break; sleep 0.05; done
    [[ ! -e $P4FAB_SERVER_STATE && ! -e $P4FAB_SERVER_LISTEN ]] || { echo "$name server residue" >&2; return 1; }
  fi
  printf 'CASE_PASS case=%s lifecycle=%s current=%s result=%s load_count=%s required=%s forbidden=%s expected_error=%s server_residue=0 mgmt=%s\n' \
    "$name" "$gems" "$([[ $name == prepare-failure || -n ${CASE_CURRENT[$name]:-} ]] && echo present || echo absent)" \
    "$([[ -n $fail ]] && echo expected-failure || echo PASS)" "$loads" \
    "${want:-none}" "${forbidden:-none}" "${expected_error:-none}" "${expect_mgmt}"
}

make_package "$test_root/package"; make_fakebin "$test_root/bin"
cp "$test_root/bin/vnp4rs" "$test_root/server.bin"
cat > "$test_root/server.yaml" <<'EOF'
targetConfig: target-config.json
p4Info: p4fab.p4info.json
EOF

# 08-6-4b case configuration (lifecycle gem0/gem1, current present, server mode, no load expected).
declare -A CASE_GEMS=(
  [prepare-failure]=run/run
  [bootstrap-no-current]=bootstrap/bootstrap [bootstrap-with-current]=bootstrap/bootstrap [run-with-current]=run/run
  [mixed-run-bootstrap]=run/bootstrap [mixed-bootstrap-run]=bootstrap/run [unknown-state]=prepare/prepare
  [state-read-failure]=missing/bootstrap [run-no-current]=run/run
  [prepare-gem1-failure]=run/run [bootstrap-check-failure]=bootstrap/bootstrap [role-check-failure]=bootstrap/bootstrap
  [prepare-leaves-run]=run/run
)
declare -A CASE_CURRENT=(
  [bootstrap-with-current]=1 [run-with-current]=1 [mixed-run-bootstrap]=1 [mixed-bootstrap-run]=1 [unknown-state]=1
  [state-read-failure]=1 [prepare-gem1-failure]=1 [bootstrap-check-failure]=1 [role-check-failure]=1 [prepare-leaves-run]=1
)
declare -A CASE_SERVER=([bootstrap-no-current]=1 [bootstrap-with-current]=1 [run-with-current]=1)
# 08-6-6a: management interface cases.  Failures run in server mode, RUN/RUN with
# a current package and a running Server, so any state change would be visible.
declare -A CASE_MGMT=(
  [mgmt-absent]=@absent [mgmt-empty]='' [mgmt-metachar]='usb0;id' [mgmt-space]='usb 0' [mgmt-path]='../usb0'
  [mgmt-too-long]=usbmgmt901234567 [mgmt-gem-name]=eth1 [mgmt-cpu-name]=eth2 [mgmt-not-found]=nosuch0
  [mgmt-carrier-down]=usbdown0 [mgmt-gem-device]=fakegem0 [mgmt-cpu-device]=cpuport0 [mgmt-not-usb]=pcinic0
  [mgmt-virtual]=virt0 [mgmt-ssh-mismatch]=usbmgmt9 [mgmt-helper-mismatch]=usbmgmt9 [real-common]=lo
)
declare -A CASE_SSH=([mgmt-ssh-mismatch]=203.0.113.9 [mgmt-ssh-match]=192.0.2.56 [mgmt-run-ssh-match]=192.0.2.56)
declare -A CASE_RUNNING=()
declare -A CASE_MGMTFAIL=()
for c in mgmt-absent mgmt-empty mgmt-metachar mgmt-space mgmt-path mgmt-too-long mgmt-gem-name mgmt-cpu-name mgmt-not-found \
         mgmt-carrier-down mgmt-gem-device mgmt-cpu-device mgmt-not-usb mgmt-virtual mgmt-ssh-mismatch mgmt-helper-mismatch; do
  CASE_SERVER[$c]=1; CASE_GEMS[$c]=run/run; CASE_CURRENT[$c]=1; CASE_RUNNING[$c]=1; CASE_MGMTFAIL[$c]=1
done
CASE_SERVER[mgmt-ssh-match]=1
CASE_SERVER[mgmt-run-ssh-match]=1; CASE_GEMS[mgmt-run-ssh-match]=run/run; CASE_CURRENT[mgmt-run-ssh-match]=1; CASE_RUNNING[mgmt-run-ssh-match]=1
CASE_GEMS[real-common]=bootstrap/bootstrap
declare -A CASE_NOLOAD=(
  [mixed-run-bootstrap]=1 [mixed-bootstrap-run]=1 [unknown-state]=1 [state-read-failure]=1 [run-no-current]=1
  [prepare-gem1-failure]=1 [bootstrap-check-failure]=1 [role-check-failure]=1 [prepare-leaves-run]=1
)
# RC5.2: ~/p4fab-runtime (D17) and the Linux platform check.  Refusals run like the management
# cases above: running Server, RUN/RUN, so that any change of state would be seen.
declare -A CASE_ROOT=([root-new]=new [root-new-server]=new [root-kept]=kept [root-kept-server]=kept
  [root-file]=file [root-link]=link [root-dangling]=dangling [root-fifo]=fifo [root-world]=world [root-readonly]=readonly
  [root-sub-file]=sub-file [root-sub-link]=sub-link [root-current-dir]=current-dir [root-foreign]=foreign [home-other]=new [home-not-owned]=new)
declare -A CASE_UNCHANGED=()
for c in root-new-server root-kept-server; do CASE_SERVER[$c]=1; done
platform_cases=(platform-missing platform-abi platform-descriptor platform-version platform-dev platform-kernel platform-not-running platform-unverified package-abi package-rc51 package-partial package-kernel package-version package-revision platform-rc51-kernel installer-no-check installer-no-table)
for c in "${platform_cases[@]}" home-other home-not-owned; do CASE_ROOT[$c]=new; done
for c in "${!CASE_ROOT[@]}"; do case $c in root-new*|root-kept*) ;; *) CASE_SERVER[$c]=1; CASE_GEMS[$c]=run/run; CASE_RUNNING[$c]=1; CASE_MGMTFAIL[$c]=1; CASE_UNCHANGED[$c]=1;; esac; done
for c in "${!CASE_MGMTFAIL[@]}" real-common; do CASE_NOLOAD[$c]=1; done
REAL_COMMON=${P4FAB_REAL_COMMON:-$root/runtime/five_port/common_07d5k.sh}

cases=0; run_case() { cases=$((cases + 1)); run_one "$@"; }
run_case serverless '' HELPER_audit ''
run_case server '' HELPER_audit ''
run_case existing-server-dir '' SERVER_START ''
run_case grpc-addr '' SERVER_START ''
run_case serverless-existing serverless '' LOAD 'Serverless mode requires vnp4rs to be stopped'
run_case package-mismatch load '' HELPER_apply 'package SHA256SUMS failed'
run_case server-sha-mismatch load '' HELPER_apply 'server SHA-256 mismatch'
run_case persistent-yaml-mismatch yaml '' LOAD 'persistent YAML mismatch'
run_case prepare-failure prepare '' LOAD 'mock helper failure: prepare'
run_case load-failure load '' HELPER_apply 'p4fab-load failed'
run_case apply-failure apply '' HELPER_rearm 'mock helper failure: apply'
run_case rearm-failure rearm '' HELPER_audit 'mock helper failure: rearm'
run_case audit-failure audit '' table_reset 'mock helper failure: audit'
run_case table-reset-failure table_reset '' server 'table_reset failed'
run_case start-failure start '' '' 'Server exited during startup'
run_case listen-timeout listen-timeout SERVER_START '' 'Server listen timeout'

# Tableless P4 still requires table_reset to succeed; the result is not ignored.
run_case tableless '' TABLE_RESET ''

# 08-6-4b: lifecycle-driven PREPARE decision.
run_case bootstrap-no-current '' 'CHECK_require_bootstrap gem1' HELPER_prepare
run_case bootstrap-with-current '' 'CHECK_require_bootstrap gem1' HELPER_prepare
run_case run-with-current '' 'HELPER_prepare gem1' ''
run_case mixed-run-bootstrap state '' LOAD 'unsupported GEM lifecycle state: gem0=run gem1=bootstrap'
run_case mixed-bootstrap-run state '' LOAD 'unsupported GEM lifecycle state: gem0=bootstrap gem1=run'
run_case unknown-state state '' LOAD 'unsupported GEM lifecycle state: gem0=prepare gem1=prepare'
run_case state-read-failure state '' LOAD 'GEM lifecycle read failed: gem0'
run_case run-no-current state '' LOAD 'GEM lifecycle is RUN/RUN but no current package exists'
run_case prepare-gem1-failure prepare-gem1 '' LOAD 'PREPARE failed: gem1'
run_case bootstrap-check-failure bootstrap-check '' LOAD 'BOOTSTRAP load precondition failed'
run_case role-check-failure role-check '' LOAD 'BOOTSTRAP load precondition failed'
run_case prepare-leaves-run prepare-leaves-run '' LOAD 'BOOTSTRAP load precondition failed'

# 08-6-6a: management interface (MGMT_IFACE) cases.
run_case mgmt-ssh-match '' HELPER_audit ''
run_case mgmt-run-ssh-match '' 'HELPER_prepare gem1' ''
run_case mgmt-absent mgmt '' LOAD 'is required (KR260 USB management interface)'
run_case mgmt-empty mgmt '' LOAD 'is required (KR260 USB management interface)'
run_case mgmt-metachar mgmt '' LOAD 'install_runtime_remote: invalid -'
run_case mgmt-space mgmt '' LOAD 'install_runtime_remote: invalid -'
run_case mgmt-path mgmt '' LOAD 'install_runtime_remote: invalid -'
run_case mgmt-too-long mgmt '' LOAD 'install_runtime_remote: invalid -'
run_case mgmt-gem-name mgmt '' LOAD 'is a GEM datapath/CPU interface'
run_case mgmt-cpu-name mgmt '' LOAD 'is a GEM datapath/CPU interface'
run_case mgmt-not-found mgmt '' LOAD 'management interface not found: nosuch0'
run_case mgmt-carrier-down mgmt '' LOAD 'management interface carrier is not up: usbdown0'
run_case mgmt-gem-device mgmt '' LOAD 'management interface is a GEM (datapath/CPU) interface: fakegem0'
run_case mgmt-cpu-device mgmt '' LOAD 'management interface is a GEM (datapath/CPU) interface: cpuport0'
run_case mgmt-not-usb mgmt '' LOAD 'management interface is not a USB device: pcinic0'
run_case mgmt-virtual mgmt '' LOAD 'management interface is not a physical device: virt0'
run_case mgmt-ssh-mismatch mgmt '' LOAD 'does not use management interface usbmgmt9'
run_case mgmt-helper-mismatch helper-ignores-mgmt '' LOAD "runtime helper resolved management interface 'enx020000000001', expected 'usbmgmt9'"
# The real common.sh (Host sysfs read of lo only) resolves the value across the env-reset sudo.
run_case real-common realhelper '' LOAD 'GEM lifecycle read failed: gem0'

# RC5.2 (D17): the runtime root.
run_case root-new '' HELPER_audit ''
run_case root-new-server '' SERVER_START ''
run_case root-kept '' HELPER_audit ''
run_case root-kept-server '' SERVER_START ''
run_case root-file root '' LOAD 'p4fab-runtime is not a directory'
run_case root-link root '' LOAD 'p4fab-runtime is a symbolic link'
run_case root-dangling root '' LOAD 'p4fab-runtime is a symbolic link'
run_case root-fifo root '' LOAD 'p4fab-runtime is not a directory'
run_case root-world root '' LOAD 'is writable by everyone'
run_case root-readonly root '' LOAD 'is not owned and writable by'
run_case root-foreign root '' LOAD 'is not owned and writable by'
run_case root-sub-file root '' LOAD 'p4fab-runtime/releases is not a directory'
run_case root-sub-link root '' LOAD 'p4fab-runtime/servers is a symbolic link'
run_case root-current-dir root '' LOAD 'current is not a symbolic link'
run_case home-other home '' LOAD 'not the home directory of'
run_case home-not-owned home '' LOAD 'is missing or not owned by'

# RC5.2: the Linux platform check comes before every change and cannot be skipped.
run_case platform-missing platform '' LOAD 'Build and install p4fab_kr260_rc5_platform first'
run_case platform-abi platform '' LOAD 'gem1_control_base: runtime=0xA0104000 platform=0xA0006000'
run_case platform-descriptor platform '' LOAD 'hardware_abi_descriptor_sha256: runtime='
run_case platform-version platform '' LOAD 'platform_version: supported=rc5.2 platform=rc6'
run_case platform-dev platform '' LOAD 'platform_version: supported=rc5.2 platform=rc5.2-dev'
run_case platform-kernel platform '' LOAD 'kernel_release: supported='
run_case platform-not-running platform '' LOAD 'the running system does not match its contract'
run_case platform-unverified platform '' LOAD 'mock live check rc=3'
run_case package-abi platform '' LOAD 'pl_generation: runtime=0x07d60001'
run_case package-rc51 platform '' LOAD 'RC5.1 or older'
run_case package-partial platform '' LOAD 'lacks required_kernel_build'
run_case package-kernel platform '' LOAD 'kernel_release: package requires 6.8.0-1035-xilinx-06a1k2'
run_case package-version platform '' LOAD 'platform_version: package requires rc6'
run_case package-revision platform '' LOAD 'package_revision 1 is not allowed'
run_case platform-rc51-kernel platform '' LOAD 'kernel_release: supported='
run_case installer-no-check platform '' LOAD 'verify_platform_contract.py is missing'
run_case installer-no-table platform '' LOAD 'platform-compatibility.env is missing'

# RC5.2: the real p4fab-load refuses to run without the check, before it touches anything.
d=$test_root/direct-load; cp -a "$test_root/package" "$d"; install -m 0755 "$root/target/p4fab-load" "$d/p4fab-load"
(cd "$d" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS); before=$(find "$d" -type f -exec sha256sum {} + | sort)
for v in '' wrong; do
  if P4FAB_PLATFORM_CHECKED=$v HOME=$test_root/direct-home "$d/p4fab-load" "$d" > "$test_root/direct.out" 2>&1; then echo 'direct p4fab-load ran' >&2; exit 1; fi
  grep -q 'do not run this helper directly' "$test_root/direct.out" || { cat "$test_root/direct.out" >&2; exit 1; }
  [[ $(find "$d" -type f -exec sha256sum {} + | sort) == "$before" && ! -e $test_root/direct-home ]] || { echo 'direct p4fab-load changed something' >&2; exit 1; }
  cases=$((cases + 1)); echo "CASE_PASS case=direct-p4fab-load checked='$v' result=expected-failure"
done
echo "FIVE_PORT_INSTALL_MOCK_PASS cases=$cases"
