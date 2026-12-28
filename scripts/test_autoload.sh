#!/usr/bin/env bash
# p4fab-autoload with the real installer (install_runtime_remote.sh) on a mock KR260.  Host only: package
# helpers, FPGA load, Server, systemctl and the platform's own check are stubs; nothing is connected.
# usage: test_autoload.sh [ROOT [CASE...]]
set -euo pipefail
root=$(realpath "${1:-$(dirname -- "$0")/..}"); shift || true
test_root=$(mktemp -d /tmp/p4fab-autoload-test.XXXXXX); trap 'rm -rf -- "${test_root:?}" "${machines:?}"' EXIT INT TERM HUP
machines=$(mktemp -d /dev/shm/p4fab-autoload-test.XXXXXX)      # not in /tmp: the installer refuses a Server YAML that refers to it
source "$root/scripts/install_test_mocks.sh"
K=$(sed -n 's/^kernel_release=//p' "$root/config/platform-compatibility.env")
id=$(printf 'a%.0s' {1..64})-r10

make_package "$test_root/package"; make_fakebin "$test_root/bin"; b=$test_root/bin
cp "$b/vnp4rs" "$test_root/server.bin"; printf 'targetConfig: t.json\np4Info: p.json\n' > "$test_root/server.yaml"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$b/$1"; chmod 0755 "$b/$1"; }
stub uname 'echo "$MOCK_KERNEL"'
stub sleep 'case $1 in 1|0.25) exec /bin/sleep 0.02;; *) exec /bin/sleep "$1";; esac'
# P4FAB_HOOK runs between the checks of p4fab-autoload and its copy of the package
stub systemctl 'echo "SYSTEMCTL $*" >> "$P4FAB_MOCK_LOG"; [[ $* != "start p4fab-kernel-log.service" || -z ${P4FAB_HOOK:-} ]] || eval "$P4FAB_HOOK"; [[ $* != "start p4fab-kernel-log.service" || ${P4FAB_FAIL:-} != kernel-log ]]'
# user name -> home below the fake root; uid (asked by the installer) -> the real directory
stub getent '[[ $1 == passwd ]] || exit 2; case $2 in [0-9]*) h=$HOME;; u) h=/home/u;; *) exit 2;; esac; echo "u:x:$2:$2::$h:/bin/bash"'
stub runuser '[[ $1 == -u && $2 == u && $3 == -- ]] || exit 9; shift 3
[[ " $* " != *" mktemp "* ]] || exec > >(tee -a "$P4FAB_MOCK_LOG.stages")
exec unshare --user --map-user=1000 --map-group=1000 -- "$@"'
stub id 'case $* in -un) echo u;; *) exec /usr/bin/id "$@";; esac'

as_root() { unshare --user --map-root-user -- "$@"; }
auto() { as_root bash "$D/usr/lib/p4fab-autoload/p4fab-autoload" "$1" >> "$D/out" 2>&1; }
lines() { grep -cE -- "$1" "$P4FAB_MOCK_LOG" || true; }
fail() { echo "FAIL $name: $*" >&2; tail -15 "$D/out" >&2; exit 1; }
said() { grep -qF -- "$1" "$D/out" || fail "not said: $1"; }
untouched() { [[ $(lines '^LOAD$|^SERVER_START|^HELPER_|^GATE|pkill') == 0 ]] || { cat "$P4FAB_MOCK_LOG" >&2; fail "something was changed"; }; }
status_has() {
  bash "$D/usr/lib/p4fab-autoload/p4fab-autoload" status > "$D/status" 2>&1 || fail "status failed"
  grep -qE -- "$1" "$D/status" || { cat "$D/status" >&2; fail "status lacks $1"; }
}
stop_server() {
  [[ -f $P4FAB_SERVER_PID_FILE ]] || return 0
  kill "$(cat "$P4FAB_SERVER_PID_FILE")" 2>/dev/null || true
  for _ in {1..80}; do [[ -e $P4FAB_SERVER_STATE ]] || return 0; /bin/sleep 0.05; done; fail "Server did not end"
}
gems() { echo "$1" > "$P4FAB_MOCK_GATE_DIR/gem0"; echo "$1" > "$P4FAB_MOCK_GATE_DIR/gem1"; }
reboot() { stop_server; rm -rf -- "${D:?}/run"; mkdir -p "$D/run/lock"; gems bootstrap; : > "$P4FAB_MOCK_LOG"; : > "$D/out"; export P4FAB_FAIL=; }
# The sed makes "/" of the scripts a directory of this case; everything else is the delivered file.
setup() {
  mkdir "$D/setup"; cp "$root"/target/autoload/* "$root/target/install_runtime_remote.sh" "$root/scripts/verify_platform_contract.py" "$root/config/platform-compatibility.env" "$D/setup/"
  sed -i "s|^readonly R=\$|readonly R=$D|" "$D/setup/"{p4fab-autoload,setup.sh}; as_root bash "$D/setup/setup.sh" >> "$D/out" 2>&1; rm -r -- "${D:?}/setup"
}
manual_install() {
  HOME=$D/home/u bash "$D/usr/lib/p4fab-autoload/install_runtime_remote.sh" --package "$test_root/package" --mgmt-iface "$MOCK_MGMT" --server "$test_root/server.bin" \
    --server-sha256 "$(sha256sum < "$test_root/server.bin" | cut -d' ' -f1)" --server-config "$test_root/server.yaml" --grpc-addr 192.0.2.56:50051 >> "$D/out" 2>&1
}
order() { # these log lines, in this order
  local last=0 p n
  for p in "$@"; do n=$(awk -v l=$last -v p="$p" 'NR > l && $0 ~ p {print NR; exit}' "$P4FAB_MOCK_LOG"); [[ -n $n ]] || { cat "$P4FAB_MOCK_LOG" >&2; fail "order: $p"; }; last=$n; done
}
begin() { # a KR260 with p4fab-autoload just installed
  D=$machines/$name; mkdir -p "$D"/{home/u,run/lock,boot/firmware,gates,etc}
  export P4FAB_MOCK_LOG=$D/log P4FAB_FAIL= P4FAB_HOOK= P4FAB_MOCK_PLATFORM=$D/platform P4FAB_MOCK_LIVE_RC=0 P4FAB_MOCK_GATE_DIR=$D/gates P4FAB_RUN_ROOT=$D/run
  export P4FAB_SERVER_STATE=$D/server.state P4FAB_SERVER_LISTEN=$D/listen P4FAB_SERVER_PID_FILE=$D/server.pid P4FAB_GRPC_ADDR=192.0.2.56:50051 P4FAB_LISTEN_ADDR=0.0.0.0
  export P4FAB_SYSFS_NET_ROOT=$D/sys/class/net MOCK_KERNEL=$K PATH=$b:$PATH; unset SSH_CONNECTION MGMT_IFACE
  : > "$D/log"; : > "$D/out"; make_platform "$D/platform"; make_netroot "$D/sys/class"; gems bootstrap
  carrier=$D/sys/class/net/$MOCK_MGMT/carrier rt=$D/home/u/p4fab-runtime etc=$D/etc/p4fab-autoload; P=$rt/releases/$id
  setup || fail setup; [[ ! -e $etc/automatic ]] || fail "setup chose Automatic"
}
installed() { begin; manual_install || fail "manual install"; chmod 0644 "$P/p4fab-load"; }   # the real release keeps it 0644
enabled() { installed; auto automatic || fail "automatic"; reboot; }
refused() { # TEXT: the boot loads nothing and says why
  auto boot || fail "boot must not fail"; untouched; said "$1"; said P4FAB_AUTOLOAD_FAIL
  status_has '^last attempt: +FAIL by=automatic'; status_has '^FPGA load: +none .*do not read PL'
}
not_enabled() { # TEXT: automatic refuses, and leaves neither mode nor settings
  : > "$D/out"; if auto automatic; then fail "automatic accepted it"; fi; said "$1"; [[ ! -e $etc/automatic && ! -e $etc/settings.env ]] || fail left
}
broke() { # MOCK-FAILURE STEP DONE [SERVER-STARTS]: a step fails; no running Server, no second load
  enabled; export P4FAB_FAIL=$1; auto boot || fail "boot must not fail"
  [[ $(lines '^LOAD$') == 1 && $(lines '^SERVER_START') == "${4:-0}" ]] || fail "loads/Server"
  stop=0; for _ in {1..60}; do [[ -e $P4FAB_SERVER_STATE ]] || { stop=1; break; }; /bin/sleep 0.05; done; [[ $stop == 1 ]] || fail "Server runs"
  status_has "^last install: +FAIL by=automatic done=$3 step=$2 "; status_has 'P4Runtime Server: not running'; said "P4FAB_REMOTE_FAIL done=$3 failed=$2"
  auto boot || fail second; [[ $(lines '^LOAD$') == 1 ]] || fail "loaded again"; said 'already done in this boot'
}

declare -A T
T[manual-default]='installed; reboot; auto boot; untouched; status_has "^mode: +Manual"; status_has "^last attempt: +none"; [[ ! -e $D/run/p4fab-autoload ]] || fail left'
T[auto-order]='enabled; status_has "^mode: +Automatic"; auto boot
  order "^SYSTEMCTL start p4fab-kernel-log.service" "^PLATFORM_LIVE_CHECK .*--stage running" "^GATE gem0" "^CHECK_require_bootstrap gem1" "^LOAD$" "^HELPER_apply gem0 64 1638 8 4" "^HELPER_apply gem1" "^HELPER_rearm gem0" "^HELPER_rearm gem1" "^HELPER_audit" "^TABLE_RESET" "^SERVER_START"
  [[ $(lines "^LOAD$") == 1 && $(lines "^SERVER_START") == 1 && $(lines "^HELPER_prepare") == 0 && -e $P4FAB_SERVER_STATE ]] || fail counts
  status_has "^last install: +PASS by=automatic done=server_start step=none"; status_has "^FPGA load: +20..-.*, 0 h 0 min ago"; status_has "Server: running"; said P4FAB_AUTOLOAD_PASS
  auto boot; [[ $(lines "^LOAD$") == 1 ]] || fail "loaded twice"'
T[auto-then-manual-install]='enabled; auto boot; gems run; manual_install || fail "manual install after automatic"; [[ $(lines "^LOAD$") == 2 && $(lines "^HELPER_prepare") == 2 ]] || fail counts; status_has "^last install: +PASS by=manual"'
T[next-boot-again]='enabled; auto boot; reboot; auto boot; [[ $(lines "^LOAD$") == 1 && $(lines "^SERVER_START") == 1 ]] || fail counts'
# nothing is loaded when a check does not pass
T[no-package]='enabled; mv "$P" "$D/gone"; refused "the package is missing"'
T[no-current]='enabled; rm "$rt/current"; refused "current is not the package"'
T[other-current]='enabled; mkdir "$rt/releases/other"; ln -sfn releases/other "$rt/current"; refused "current is not the package"; status_has "DIFFERENT from current: releases/other"'
T[package-damaged]='enabled; echo x >> "$P/p4fab_kr260.bit.bin"; refused "the package is damaged"'
T[package-sums-changed]='enabled; echo x >> "$P/main.json"; resum "$P"; refused "the package is missing or was changed"'
T[server-missing]='enabled; rm "$rt"/servers/*/vnp4rs; refused "the Server is missing or was changed"'
T[server-changed]='enabled; echo "#" >> "$(echo "$rt"/servers/*/vnp4rs)"; refused "the Server is missing or was changed"'
T[config-changed]='enabled; echo "#" >> "$rt/server-configs/$id/server.yaml"; refused "the Server configuration is missing or was changed"'
T[installer-changed]='enabled; echo "#" >> "$D/usr/lib/p4fab-autoload/install_runtime_remote.sh"; refused "p4fab-autoload was updated"'
T[settings-missing]='enabled; rm "$etc/settings.env"; refused "there are no settings"'
T[settings-invalid]='enabled; sed -i "s/^mgmt_iface=.*/mgmt_iface=eth0;reboot/" "$etc/settings.env"; refused "invalid mgmt_iface"'
T[settings-truncated]='enabled; sed -i "/^server_sha256=/d" "$etc/settings.env"; refused "invalid server_sha256"'
T[platform-abi]='enabled; sed -i "s/^pl_generation=.*/pl_generation=0x07d60001/" "$D/platform/platform-contract.env"; refused "the Linux platform check did not pass"'
T[platform-kernel]='enabled; sed -i "s/^kernel_release=.*/kernel_release=6.8.0-1036-xilinx/" "$D/platform/platform-contract.env"; refused "the Linux platform check did not pass"'
T[platform-missing]='enabled; mv "$D/platform" "$D/gone"; refused "the Linux platform check did not pass"'
T[platform-fail]='enabled; export P4FAB_MOCK_LIVE_RC=1; refused "the Linux platform check did not pass"'
T[platform-unverified]='enabled; export P4FAB_MOCK_LIVE_RC=3; refused "the Linux platform check did not pass"'
T[kernel-log-fail]='enabled; export P4FAB_FAIL=kernel-log; refused "the kernel log could not be examined"; [[ $(lines PLATFORM_LIVE) == 0 ]] || fail "went on"'
T[no-usb]='enabled; echo 0 > "$carrier"; refused "management interface carrier is not up"'
T[late-usb]='enabled; echo 0 > "$carrier"; (/bin/sleep 0.4; echo 1 > "$carrier") & auto boot; wait; status_has "^last install: +PASS by=automatic"'
T[gem-running]='enabled; gems run; auto boot; [[ $(lines "^LOAD$|^HELPER_|^SERVER_START") == 0 ]] || fail changed; said "the GEMs are in use"; status_has "FAIL by=automatic done=server_stop step=prepare"'
# a step fails
T[load-fails]='broke load fpga_load prepare; said "The FPGA content is unknown. Do not read PL"; status_has "^FPGA load: +started .*not finished.*do not read PL"; [[ $(lines "^HELPER_") == 0 ]] || fail "PL was used"'
T[apply-fails]='broke apply apply fpga_load; status_has "^FPGA load: +20.*min ago"'
T[rearm-fails]='broke rearm rearm apply'
T[audit-fails]='broke audit audit rearm'
T[table-reset-fails]='broke table_reset table_reset audit'
T[server-start-fails]='broke start server_start table_reset 1'
T[server-no-listen]='broke listen-timeout server_start table_reset 1'
T[rerun-after-failure]='broke rearm rearm apply; export P4FAB_FAIL=; gems bootstrap; auto run || fail run; [[ $(lines "^LOAD$") == 2 ]] || fail counts; status_has "^last install: +PASS by=manual"; status_has "^last attempt: +PASS by=manual"'
T[manual-install-after-failure]='broke audit audit rearm; export P4FAB_FAIL=; gems run; manual_install || fail manual; status_has "^last install: +PASS by=manual"'
# competition
T[load-in-progress]='enabled; lk=$D/run/lock/p4fab-runtime.lock; : > "$lk"; exec 8< "$lk"; flock -n 8; refused "another P4Fab load is running"; if manual_install; then fail "manual install ignored the lock"; fi; untouched; exec 8<&-; manual_install || fail "after the lock"'
T[manual-first]='enabled; manual_install || fail manual; stop_server; auto boot; [[ $(lines "^LOAD$") == 1 ]] || fail "second load"; said "an FPGA load was already started in this boot"'
T[manual-failed-first]='enabled; export P4FAB_FAIL=load; if manual_install; then fail unexpected; fi; export P4FAB_FAIL=; auto boot; [[ $(lines "^LOAD$") == 1 ]] || fail "second load"; said "an FPGA load was already started in this boot"'
T[server-already-running]='enabled; : > "$P4FAB_SERVER_STATE"; refused "a P4Runtime Server is already running"; [[ -e $P4FAB_SERVER_STATE ]] || fail "Server was stopped"; rm "$P4FAB_SERVER_STATE"'
T[both-at-once]='enabled; auto boot & /bin/sleep 0.2; manual_install || true; wait $!; [[ $(lines "^LOAD$") == 1 && $(lines "^SERVER_START") == 1 ]] || { [[ $(lines "^LOAD$") == 2 ]] && status_has "^last install: +PASS by=manual"; } || fail "loads: $(lines "^LOAD$")"'
T[lock-not-inherited]='enabled; auto boot; [[ -e $P4FAB_SERVER_STATE ]] || fail "no Server"; flock -n "$D/run/lock/p4fab-runtime.lock" true || fail "the Server holds the lock"'
T[interrupted]='enabled; auto boot; sed -i "s/^result=.*/result=running/; s/^pid=.*/pid=99999999/" "$D/run/p4fab-runtime/load.env"; status_has "^last install: +INTERRUPTED"'
T[no-state-file]='enabled; : > "$D/run/p4fab-runtime"; auto boot; [[ $(lines "^LOAD$") == 0 ]] || fail "loaded without a record"; said "cannot be written"'
# other kernels, switches
T[ubuntu-kernel]='enabled; export MOCK_KERNEL=6.8.0-1036-xilinx; refused "this is not the P4Fab kernel"; [[ $(lines .) == 0 ]] || fail "did something"; status_has "not used under this kernel"; if auto run; then fail "run worked"; fi; untouched; auto manual || fail "manual must work"; [[ ! -e $etc/automatic ]] || fail flag'
T[rc51-kernel]='enabled; export MOCK_KERNEL=6.8.0-1035-xilinx-06a1k2; refused "this is not the P4Fab kernel"; if auto automatic; then fail "automatic worked"; fi'
T[back-to-manual]='enabled; auto manual; auto boot; untouched; status_has "^mode: +Manual"; auto run || fail "run in Manual"; [[ $(lines "^LOAD$") == 1 && $(lines "^SERVER_START") == 1 ]] || fail counts; [[ ! -e $etc/automatic ]] || fail "run changed the mode"'
T[manual-keeps-running]='enabled; auto boot; auto manual; [[ -e $P4FAB_SERVER_STATE ]] || fail "Server stopped"; [[ $(lines "^SYSTEMCTL (stop|restart|disable)") == 0 ]] || fail systemctl'
T[manual-while-waiting]='enabled; echo 0 > "$carrier"; (/bin/sleep 0.3; auto manual; echo 1 > "$carrier") & auto boot; wait; untouched; said "switched to Manual in the meantime"'
T[off-file]='enabled; : > "$D/boot/firmware/p4fab-autoload-off"; auto boot; untouched; status_has "disabled by .*/boot/firmware/p4fab-autoload-off"'
T[enable-needs-success]='installed; reboot; if auto automatic; then fail "without an install in this boot"; fi; said "first install the package"; [[ ! -e $etc/automatic && ! -e $etc/settings.env ]] || fail left'
T[enable-after-failure]='begin; export P4FAB_FAIL=audit; if manual_install; then fail unexpected; fi; if auto automatic; then fail enabled; fi; said "first install the package"; [[ ! -e $etc/automatic ]] || fail flag'
T[enable-stale-record]='installed; sed -i "s/^boot_id=.*/boot_id=old/" "$D/run/p4fab-runtime/load.env"; if auto automatic; then fail enabled; fi; said "first install the package"'
# what is registered is what the installer recorded, not what is there now
T[enable-records-identity]='installed; auto automatic || fail automatic; r=$D/run/p4fab-runtime/load.env
  for k in user package_id package_sums_sha256 server_sha256 server_config_sha256 grpc_addr mgmt_iface installer_sha256; do v=$(sed -n "s/^$k=//p" "$r"); [[ -n $v && $(sed -n "s/^$k=//p" "$etc/settings.env") == "$v" ]] || fail "$k"; done
  [[ $(sed -n "s/^package_sums_sha256=//p" "$r") == "$(sha256sum < "$test_root/package/SHA256SUMS" | cut -d" " -f1)" ]] || fail "not the package that was given"'
T[enable-package-changed]='installed; echo x >> "$P/main.json"; not_enabled "the package is damaged"'
T[enable-package-resummed]='installed; echo x >> "$P/main.json"; resum "$P"; not_enabled "the package is missing or was changed"'
T[enable-sums-changed]='installed; sort -r -o "$P/SHA256SUMS" "$P/SHA256SUMS"; not_enabled "the package is missing or was changed"'
T[enable-yaml-changed]='installed; echo "#" >> "$rt/server-configs/$id/server.yaml"; not_enabled "the Server configuration is missing or was changed"'
T[enable-server-changed]='installed; echo "#" >> "$(echo "$rt"/servers/*/vnp4rs)"; not_enabled "the Server is missing or was changed"'
T[enable-other-current]='installed; mkdir "$rt/releases/other"; ln -sfn releases/other "$rt/current"; not_enabled "current is not the package"'
T[enable-record-without-identity]='installed; sed -i "/^package_sums_sha256=/d" "$D/run/p4fab-runtime/load.env"; not_enabled "invalid package_sums_sha256"'
T[enable-while-loading]='installed; exec 8< "$D/run/lock/p4fab-runtime.lock"; flock -n 8; not_enabled "a P4Fab load is running"; exec 8<&-; auto automatic || fail "after the lock"; flock -n "$D/run/lock/p4fab-runtime.lock" true || fail "lock kept"'
T[enable-changed-keeps-old]='enabled; gems bootstrap; manual_install || fail manual; auto automatic || fail again; cp "$etc/settings.env" "$D/before"; echo "#" >> "$rt/server-configs/$id/server.yaml"; if auto automatic; then fail accepted; fi; cmp "$D/before" "$etc/settings.env" || fail "settings changed"; reboot; refused "the Server configuration is missing or was changed"'
T[install-config-changes]='begin; export P4FAB_FAIL=config-changes; if manual_install; then fail unexpected; fi; said "installed files changed during the installation"; status_has "^last install: +FAIL by=manual"; status_has "Server: not running"; export P4FAB_FAIL=; not_enabled "first install the package"'
# the copy that the installer gets is compared, not only its origin
T[copy-changed]='enabled; export P4FAB_HOOK="echo x >> $P/main.json; (cd $P && find . -type f ! -name SHA256SUMS -printf %P\\\\n | sort | xargs sha256sum > SHA256SUMS)"; refused "the package is not the expected one"'
T[copy-damaged]='enabled; export P4FAB_HOOK="echo x >> $P/main.json"; refused "package SHA256SUMS failed"'
T[config-changed-late]='enabled; export P4FAB_HOOK="echo \\# >> $rt/server-configs/$id/server.yaml"; refused "the Server configuration is not the expected one"'
T[server-changed-late]='enabled; export P4FAB_HOOK="echo \\# >> $rt/servers/*/vnp4rs"; refused "server SHA-256 mismatch"'
T[enable-server-gone]='installed; stop_server; if auto automatic; then fail enabled; fi; said "Server is not running"'
T[enable-changes-nothing]='installed; n=$(wc -l < "$D/log"); auto automatic || fail automatic; [[ $(wc -l < "$D/log") == "$n" ]] || fail "acted at once"; [[ $(stat -c %a "$etc/settings.env") == 644 ]] || fail mode'
T[needs-root]='installed; for c in automatic manual run boot uninstall; do if bash "$D/usr/lib/p4fab-autoload/p4fab-autoload" $c >> "$D/out" 2>&1; then fail "$c without root"; fi; done; said "run with sudo"'
T[setup-again]='enabled; setup || fail setup; said "mode=Automatic (unchanged)"; ! grep -q "the installer was updated" "$D/out" || fail note; auto boot; [[ $(lines "^LOAD$") == 1 ]] || fail counts'
T[setup-files]='installed; u=$D/etc/systemd/system; grep -qx "ConditionKernelVersion=$K" "$u/p4fab-autoload.service" && grep -qx "ConditionKernelVersion=$K" "$u/p4fab-autoload.timer" || fail kernel; [[ $(readlink -f "$u/timers.target.wants/p4fab-autoload.timer") == "$u/p4fab-autoload.timer" ]] || fail link; [[ $(lines "^SYSTEMCTL start") == 0 ]] || fail started'
T[uninstall]='enabled; auto boot; auto uninstall || fail uninstall; [[ -e $P4FAB_SERVER_STATE && -d $P ]] || fail "removed too much"; [[ -z $(find "$D/etc" "$D/usr" ! -type d) ]] || fail "left: $(find "$D/etc" "$D/usr" ! -type d)"'

run_case() {
  ( name=$1; trap 'stop_server 2>/dev/null || true' EXIT; eval "${T[$name]}"
    for d in $(cat "$D/log.stages" 2>/dev/null); do [[ $d == /tmp/p4fab-autoload.* && ! -e $d ]] || fail "a copy of the package was left: $d"; done; echo "CASE_PASS $name" ) > "$test_root/result.$1" 2>&1 || echo "CASE_FAIL $1" >> "$test_root/result.$1"
}
[[ $# -gt 0 ]] || set -- "${!T[@]}"
for n in "$@"; do while (( $(jobs -rp | wc -l) >= 8 )); do wait -n || true; done; run_case "$n" & done; wait

# The units: no path from multi-user.target or the network to the load, and nothing that repeats it.
u=$root/target/autoload bad=0
check() { grep -qxF -- "$2" "$u/$1" || { echo "FAIL unit $1 lacks $2"; bad=1; }; }
for l in 'ConditionPathExists=/etc/p4fab-autoload/automatic' 'ConditionPathExists=!/boot/firmware/p4fab-autoload-off' 'ConditionKernelVersion=@KERNEL_RELEASE@' 'RequiresMountsFor=/boot/firmware' \
  'After=multi-user.target' 'RefuseManualStop=yes' 'Type=oneshot' 'RemainAfterExit=yes'; do check p4fab-autoload.service "$l"; done
check p4fab-autoload.timer 'ConditionKernelVersion=@KERNEL_RELEASE@'; check p4fab-autoload.timer 'OnBootSec=90s'
if grep -nE '^(Before|Requires=|Wants|BindsTo|PartOf|Restart|OnUnit|OnCalendar|WatchdogSec|WantedBy=multi-user)' "$u"/p4fab-autoload.{service,timer}; then echo 'FAIL unit: forbidden dependency or repetition'; bad=1; fi
# The Host script: refuses unsafe values before any connection; sends every file that setup.sh needs, then runs it.
h=$test_root/host; mkdir "$h"; for c in ssh scp; do printf '#!/bin/bash\necho "%s $*" >> %q\n' "$c" "$h/log" > "$h/$c"; chmod 0755 "$h/$c"; done
send() { : > "$h/log"; env PATH="$h:$PATH" "$@" "$root/scripts/install_autoload.sh" > "$h/out" 2>&1; }
for v in 'TARGET_HOST= TARGET_USER=u' 'TARGET_HOST=h;id TARGET_USER=u' 'TARGET_HOST=h TARGET_USER=' 'TARGET_HOST=h TARGET_USER=u;id' 'TARGET_HOST=h TARGET_USER=u TARGET_STAGE_DIR=/home/x' 'TARGET_HOST=h TARGET_USER=u TARGET_STAGE_DIR=/tmp/../etc'; do
  read -ra e <<< "$v"; if send "${e[@]}" || [[ -s $h/log ]]; then echo "FAIL host script accepted $v"; bad=1; fi
done
send TARGET_HOST=h TARGET_USER=u || { echo 'FAIL host script'; bad=1; }
[[ $(cut -d' ' -f1 "$h/log" | tr '\n' ' ') == 'ssh scp ssh ' && $(tail -1 "$h/log") == *"sudo -n bash '/tmp/p4fab-autoload-setup-"*"/setup.sh'"* ]] || { echo 'FAIL host script order'; bad=1; }
for f in p4fab-autoload README setup.sh p4fab-autoload.service p4fab-autoload.timer install_runtime_remote.sh verify_platform_contract.py platform-compatibility.env; do grep -q "^scp .*/$f " "$h/log" || { echo "FAIL host script does not send $f"; bad=1; }; done
grep -hv '^CASE_PASS' "$test_root"/result.* || true
for _ in {1..40}; do left=$(pgrep -f "^bash $machines/" || true); [[ -n $left ]] || break; /bin/sleep 0.05; done
[[ -z $left ]] || { echo "FAIL mock Servers left: $left"; kill $left; bad=1; }
ok=$(cat "$test_root"/result.* | grep -c '^CASE_PASS' || true)
[[ $ok == "$#" && $bad == 0 ]] || { echo "AUTOLOAD_TEST_FAIL passed=$ok of $#"; exit 1; }
echo "AUTOLOAD_TEST_PASS cases=$ok units=ok host_script=ok"
