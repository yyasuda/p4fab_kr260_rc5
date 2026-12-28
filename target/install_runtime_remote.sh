#!/usr/bin/env bash
set -euo pipefail

# This is the single KR260-side non-DFX runtime load sequence.  It is run as
# the normal p4fab target user; privileged operations are delegated to sudo.
# It is used both by the Host installers and, with --by automatic, by p4fab-autoload.

reason=
die() { reason=$*; echo "install_runtime_remote: $*" >&2; exit 2; }
package_dir= server= server_sha= server_config= grpc_addr= mgmt_iface= by=manual want_sums= want_config=
while [[ $# -gt 0 ]]; do
  case $1 in
    --package) package_dir=${2:?}; shift 2;;
    --server) server=${2:?}; shift 2;;
    --server-sha256) server_sha=${2:?}; shift 2;;
    --server-config) server_config=${2:?}; shift 2;;
    --grpc-addr) grpc_addr=${2:?}; shift 2;;
    --mgmt-iface) mgmt_iface=${2?}; shift 2;;
    --by) by=${2:?}; shift 2;;
    --expect-package-sums-sha256) want_sums=${2:?}; shift 2;;
    --expect-server-config-sha256) want_config=${2:?}; shift 2;;
    *) die "unknown argument: $1";;
  esac
done
[[ -n $package_dir && $package_dir =~ ^/tmp/[A-Za-z0-9._/-]+$ && $package_dir != *..* ]] || die "unsafe package path"
# 08-6-6a: the KR260 USB management interface is an explicit, required
# argument (no implicit default).  Same name rule as the Host installer:
# Linux IFNAMSIZ, no path or shell metacharacters, never a GEM interface.
[[ -n $mgmt_iface ]] || die "--mgmt-iface is required (KR260 USB management interface)"
[[ $mgmt_iface =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,14}$ ]] || die "invalid --mgmt-iface"
case $mgmt_iface in eth0|eth1|eth2) die "--mgmt-iface $mgmt_iface is a GEM datapath/CPU interface";; esac
[[ -d $package_dir ]] || die "package directory not found"
[[ $by == manual || $by == automatic ]] || die "invalid --by"
[[ ${EUID:-$(id -u)} -ne 0 ]] || die "run as target user, not root"
for x in flock pgrep sha256sum sudo awk grep install mkdir mktemp mv nohup readlink cmp ss sleep kill getent stat python3; do command -v "$x" >/dev/null || die "missing command: $x"; done

manifest_value() { sed -n "s/^$1=//p" "$package_dir/runtime-manifest"; }
format=$(manifest_value format_version); [[ $format == 5 ]] || die "unsupported manifest format"
package_id=$(manifest_value package_id); [[ $package_id =~ ^[0-9a-f]{64}-r[1-9][0-9]*$ ]] || die "invalid package id"
sha() { local v; v=$(sha256sum < "$1") && echo "${v%% *}"; }
(cd "$package_dir" && sha256sum --check --strict SHA256SUMS) || die "package SHA256SUMS failed"
# RC5.2: the identity of this installation.  SHA256SUMS names every other file, so its own SHA-256 is
# that of the whole package.  p4fab-autoload passes the values it expects; they are compared with the
# files that are really used here, not with the ones they were copied from.
package_sums_sha=$(sha "$package_dir/SHA256SUMS") || die "SHA256SUMS cannot be read"
[[ -z $want_sums || $package_sums_sha == "$want_sums" ]] || die "the package is not the expected one; nothing was changed"
server_config_sha=

# RC5.2: the installer brings its own platform check, so that it also covers packages
# that were built before the check existed.
installer_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
for x in verify_platform_contract.py platform-compatibility.env; do
  [[ -f $installer_dir/$x && ! -L $installer_dir/$x ]] || die "installer is incomplete: $x is missing"
done

# RC5.2: one load at a time, whoever starts it.  The lock is held until this loader ends; the
# Server must not inherit it.  P4FAB_RUN_ROOT exists only for the Host mock regression.
run_root=${P4FAB_RUN_ROOT:-/run}
state_file=$run_root/p4fab-runtime/load.env
lock=$run_root/lock/p4fab-runtime.lock
[[ -e $lock ]] || (umask 022; : > "$lock") 2>/dev/null || true
exec 9< "$lock" || die "cannot open $lock"
flock -n 9 || die "another P4Fab load is running; nothing was changed"
if [[ $by == automatic ]]; then
  # Only the first load of a boot may be automatic.
  [[ ! -e $state_file ]] || die "an FPGA load was already started in this boot; nothing was changed"
  ! pgrep -x vnp4rs >/dev/null 2>&1 || die "a P4Runtime Server is already running; nothing was changed"
fi

# RC5.2: how far this load got, for people and for p4fab-autoload.  Written from the first change on.
# "done" is the last completed step; "step" is the one that runs or failed.  The clock may be wrong
# soon after a boot, so the uptime is recorded as well.
recording=0 step=none completed=none load_started= load_finished= result=running
write_state() {
  local u; read -r u _ < /proc/uptime
  { echo format=1; echo "boot_id=$(</proc/sys/kernel/random/boot_id)"; echo "by=$by"; echo "pid=$$"; echo "user=$user"; echo "package_id=$package_id"
    echo "package_sums_sha256=$package_sums_sha"; echo "server_sha256=$server_sha"; echo "server_config_sha256=$server_config_sha"; echo "grpc_addr=$grpc_addr"; echo "mgmt_iface=$mgmt_iface"; echo "installer_sha256=$installer_sha"
    echo "result=$result"; echo "done=$completed"; echo "step=$step"; echo "fpga_load_started=$load_started"; echo "fpga_load_finished=$load_finished"
    echo "updated=$(date --iso-8601=seconds) uptime=$u"; echo "reason=${reason//$'\n'/ }"
  } | sudo bash -c 'set -e; umask 022; mkdir -p "${1%/*}"; cat > "$1.new"; mv -f "$1.new" "$1"' p4fab_state "$state_file"
}
begin() {   # without a record there is no FPGA load; after the load a missing record changes nothing
  step=$1; write_state && return
  [[ -n $load_finished ]] || die "$state_file cannot be written"
  echo "install_runtime_remote: $state_file could not be written" >&2
}
finished() { completed=$step; step=none; }
now() { local u; read -r u _ < /proc/uptime; echo "$(date --iso-8601=seconds) uptime=$u"; }
at_exit() {
  local rc=$?; trap - EXIT
  [[ -z ${expected_config:-} ]] || rm -f -- "$expected_config"
  if (( recording )); then
    if (( rc )); then result=FAIL; [[ -n $reason ]] || reason="step $step failed"; else result=PASS reason=; fi
    write_state || echo "install_runtime_remote: the state file could not be written" >&2
    (( rc == 0 )) || echo "P4FAB_REMOTE_FAIL done=$completed failed=$step fpga_load_started=${load_started:-no}" >&2
    [[ -z $load_started || -n $load_finished ]] || echo "The FPGA content is unknown. Do not read PL addresses (audit.sh, p4fab-stats, devmem)." >&2
  fi
  exit "$rc"
}
trap at_exit EXIT

server_mode=0
grpc_host= grpc_port=
if [[ -n $server || -n $server_sha || -n $server_config ]]; then
  [[ -n $server && -n $server_sha && -n $server_config ]] || die "server arguments are incomplete"
  [[ -f $server && -f $server_config ]] || die "server artifact missing"
  [[ $server_sha =~ ^[0-9a-f]{64}$ ]] || die "invalid server SHA-256"
  printf '%s  %s\n' "$server_sha" "$server" | sha256sum --check --status - || die "server SHA-256 mismatch"
  grep -Eq '^[[:space:]]*targetConfig:' "$server_config" || die "server YAML lacks targetConfig"
  grep -Eq '^[[:space:]]*p4Info:' "$server_config" || die "server YAML lacks p4Info"
  grep -q '/tmp/' "$server_config" && die "server YAML depends on temporary staging"
  [[ $grpc_addr == *:* && ${grpc_addr##*:} =~ ^[0-9]+$ ]] || die "invalid gRPC address"
  grpc_host=${grpc_addr%:*}; grpc_port=${grpc_addr##*:}
  (( grpc_port >= 1 && grpc_port <= 65535 )) || die "invalid gRPC port"
  server_mode=1
fi

# RC5.2 (D17): the runtime root is ~/p4fab-runtime of the user who runs this loader, and is
# created below when it does not exist.  p4fab-load uses $HOME, so HOME must be that directory.
user=$(id -un)
home=$(getent passwd "$(id -u)" | cut -d: -f6) || home=
[[ -n $home && -d $home && -O $home ]] || die "home directory of $user is missing or not owned by $user"
[[ ${HOME:-} == "$home" ]] || die "HOME is '${HOME:-}', not the home directory of $user ($home); run as that user, e.g. sudo -H -u $user"
runtime_root=$home/p4fab-runtime
current=$runtime_root/current
real_directory() {
  [[ ! -L $1 ]] || die "$1 is a symbolic link; move it away and run again"
  [[ -d $1 ]] || die "$1 is not a directory; move it away and run again"
}
runtime_root_state=new
if [[ -e $runtime_root || -L $runtime_root ]]; then
  runtime_root_state=existing
  real_directory "$runtime_root"
  [[ -O $runtime_root && -r $runtime_root && -w $runtime_root && -x $runtime_root ]] || die "$runtime_root is not owned and writable by $user"
  (( (8#$(stat -c %a "$runtime_root") & 2) == 0 )) || die "$runtime_root is writable by everyone"
  for x in releases servers server-configs server-logs; do
    [[ ! -e $runtime_root/$x && ! -L $runtime_root/$x ]] || real_directory "$runtime_root/$x"
  done
  [[ ! -e $current || -L $current ]] || die "$current is not a symbolic link; move it away and run again"
fi
server_root= config_root= persistent_config= expected_config=
if (( server_mode )); then
  server_root=$runtime_root/servers/$server_sha
  config_root=$runtime_root/server-configs/$package_id
  persistent_config=$config_root/server.yaml
  expected_config=$(mktemp)
  trap 'rm -f -- "$expected_config"' INT TERM HUP
  awk -v tc="$runtime_root/releases/$package_id/target-config.json" \
      -v pi="$runtime_root/releases/$package_id/p4fab.p4info.json" '
    /^[[:space:]]*targetConfig:/ {sub(/targetConfig:.*/, "targetConfig: " tc); tc_n++; print; next}
    /^[[:space:]]*p4Info:/ {sub(/p4Info:.*/, "p4Info: " pi); pi_n++; print; next}
    {print}
    END {if (tc_n != 1 || pi_n != 1) exit 3}
  ' "$server_config" > "$expected_config" || die "invalid server YAML"
  server_config_sha=$(sha "$expected_config") || die "invalid server YAML"
  [[ -z $want_config || $server_config_sha == "$want_config" ]] || die "the Server configuration is not the expected one; nothing was changed"
  if [[ -e $persistent_config ]]; then
    cmp -s "$expected_config" "$persistent_config" || die "persistent YAML mismatch"
  fi
  sudo -n true || die "sudo non-interactive check failed"
  if [[ -e $server_root/vnp4rs ]]; then
    printf '%s  %s\n' "$server_sha" "$server_root/vnp4rs" | sha256sum --check --status - || die "stored server SHA mismatch"
  fi
fi

if (( ! server_mode )) && pgrep -x vnp4rs >/dev/null 2>&1; then
  die "Serverless mode requires vnp4rs to be stopped before FPGA load"
fi

# 08-6-6a: management interface preflight, before any state change (Server
# stop, PREPARE, FPGA load).  sysfs and `ip` reads only; no PL CSR access.
# P4FAB_SYSFS_NET_ROOT exists only for the Host mock regression; the
# privileged check below always uses the package's require_management, which
# reads the real /sys/class/net.
helper_common=$package_dir/runtime-helper/common.sh
[[ -f $helper_common && ! -L $helper_common ]] || die "package lacks runtime-helper/common.sh"
net_root=${P4FAB_SYSFS_NET_ROOT:-/sys/class/net}
mgmt_sys=$net_root/$mgmt_iface
[[ -e $mgmt_sys ]] || die "management interface not found: $mgmt_iface"
mgmt_carrier=$(cat "$mgmt_sys/carrier" 2>/dev/null) || mgmt_carrier=
[[ $mgmt_carrier == 1 ]] || die "management interface carrier is not up: $mgmt_iface"
mgmt_device=$(readlink -f "$mgmt_sys/device" 2>/dev/null) || mgmt_device=
[[ -n $mgmt_device && -e $mgmt_device ]] || die "management interface is not a physical device: $mgmt_iface"
case $mgmt_device in
  *ff0b0000.ethernet*|*ff0c0000.ethernet*|*ff0d0000.ethernet*|*ff0e0000.ethernet*|*.ethernet/*|*.ethernet)
    die "management interface is a GEM (datapath/CPU) interface: $mgmt_iface";;
esac
[[ $mgmt_device == */usb[0-9]*/* ]] || die "management interface is not a USB device: $mgmt_iface"
if [[ -n ${SSH_CONNECTION:-} ]]; then
  # The session running this loader must use the management interface;
  # otherwise the DATAPATH switch could cut the only access path.
  command -v ip >/dev/null || die "missing command: ip"
  ssh_local=$(awk '{print $3}' <<<"$SSH_CONNECTION"); ssh_local=${ssh_local%%%*}
  [[ -n $ssh_local ]] || die "cannot read the SSH session address"
  ip -o addr show dev "$mgmt_iface" | awk -v a="$ssh_local" '{split($4, x, "/"); if (x[1] == a) f=1} END {exit !f}' \
    || die "SSH session ($ssh_local) does not use management interface $mgmt_iface"
fi
# The package's own helper must resolve the same interface across sudo.  The
# name is a positional argument and exported inside the privileged shell, so it
# never depends on sudo env_keep and is never parsed as shell code.
mgmt_resolved=$(sudo bash -c 'set -euo pipefail; export MGMT_IFACE=$2; source "$1"; require_management; printf "%s\n" "$mgmt_iface"' \
  mgmt_check "$helper_common" "$mgmt_iface") || die "management interface check failed in runtime helper: $mgmt_iface"
[[ $mgmt_resolved == "$mgmt_iface" ]] || die "runtime helper resolved management interface '$mgmt_resolved', expected '$mgmt_iface'"
echo "P4FAB_REMOTE_MGMT_PASS iface=$mgmt_iface device=$mgmt_device"

# RC5.2: the active Linux platform (contract file, running kernel, device tree, GEMs) must
# match this package.  Nothing has been changed so far, and there is no option to skip this.
sudo python3 -I -B "$installer_dir/verify_platform_contract.py" install --manifest "$package_dir/runtime-manifest" \
  --compat "$installer_dir/platform-compatibility.env" --mgmt-iface "$mgmt_iface" \
  || die "the Linux platform check did not pass; nothing was changed"
echo "P4FAB_REMOTE_PLATFORM_PASS"

# From here on the system is changed.
installer_sha=$(cat "$installer_dir"/{install_runtime_remote.sh,verify_platform_contract.py,platform-compatibility.env} | sha256sum); installer_sha=${installer_sha%% *}
recording=1; begin runtime_root
if [[ $runtime_root_state == new ]]; then
  mkdir -m 0755 -- "$runtime_root" || die "cannot create $runtime_root"
fi
echo "P4FAB_REMOTE_RUNTIME_ROOT_PASS path=$runtime_root state=$runtime_root_state"
finished

# Privileged runtime helper with MGMT_IFACE set inside sudo (see above).
priv_helper() {
  sudo bash -c 'set -euo pipefail; export MGMT_IFACE=$1; shift; exec bash "$@"' p4fab_helper "$mgmt_iface" "$@"
}

if (( server_mode )); then
  begin server_stop
  # Stop before PREPARE.  A failed stop is never hidden, and no lifecycle
  # operation is attempted after it.
  if pgrep -x vnp4rs >/dev/null 2>&1; then
    sudo pkill -x vnp4rs || die "Server stop failed"
    for _ in {1..20}; do pgrep -x vnp4rs >/dev/null 2>&1 || break; sleep 0.25; done
    pgrep -x vnp4rs >/dev/null 2>&1 && die "Server did not stop"
  fi
  echo "P4FAB_REMOTE_SERVER_STOP_PASS"
  finished
fi

# 08-6-4b: decide PREPARE from the observed GEM lifecycle, not from the mere
# existence of `current`.  After a warm/cold boot the GEMs come up in
# BOOTSTRAP while `current` still names the last package, and prepare.sh
# (which requires RUN) would refuse.  The lifecycle is read through the staged,
# SHA-verified package's helper library (sysfs only; no PL CSR access, since
# the PL may not be loaded).  RUN/RUN keeps the existing PREPARE path;
# BOOTSTRAP/BOOTSTRAP skips it; anything else stops before any load.
gem_lifecycle() {
  sudo bash -c 'set -euo pipefail; export MGMT_IFACE=$3; source "$1"; line "$(gem_gate "$2")"' gem_lifecycle "$helper_common" "$1" "$mgmt_iface"
}
begin prepare
gem0_state=$(gem_lifecycle gem0) || die "GEM lifecycle read failed: gem0"
gem1_state=$(gem_lifecycle gem1) || die "GEM lifecycle read failed: gem1"
current_state=absent; [[ -e $current || -L $current ]] && current_state=present
echo "P4FAB_REMOTE_LIFECYCLE gem0=$gem0_state gem1=$gem1_state current=$current_state"
case "$gem0_state/$gem1_state" in
  run/run)
    [[ $by == manual ]] || die "the GEMs are in use (RUN); an automatic load starts only after a boot"
    [[ $current_state == present ]] || die "GEM lifecycle is RUN/RUN but no current package exists"
    [[ -f $current/runtime-helper/prepare.sh ]] || die "current package lacks prepare helper"
    priv_helper "$current/runtime-helper/prepare.sh" gem0 || die "PREPARE failed: gem0"
    priv_helper "$current/runtime-helper/prepare.sh" gem1 || die "PREPARE failed: gem1"
    prepare_mode=run-prepare
    ;;
  bootstrap/bootstrap)
    prepare_mode=bootstrap-skip
    ;;
  *)
    die "unsupported GEM lifecycle state: gem0=$gem0_state gem1=$gem1_state"
    ;;
esac
# Safe load precondition for every path (same checks as the package's own
# load helper): kernel, management link, dual DATAPATH role, and BOOTSTRAP
# with MAC RE/TE off on both GEMs.  PS registers and sysfs only.
sudo bash -c 'set -euo pipefail; export MGMT_IFACE=$2; source "$1"; require_root; require_kernel; require_management; require_both_roles; require_bootstrap gem0; require_bootstrap gem1' \
  load_precondition "$helper_common" "$mgmt_iface" || die "BOOTSTRAP load precondition failed"
echo "P4FAB_REMOTE_PREPARE_PASS mode=$prepare_mode"
finished

# Exactly one non-DFX FPGA load.  Do not call runtime-helper/load.sh here.
load_started=$(now); begin fpga_load
P4FAB_PLATFORM_CHECKED=$package_id "$package_dir/p4fab-load" "$package_dir" || die "p4fab-load failed"
load_finished=$(now)
current=$runtime_root/current
[[ -d $current && $(readlink "$current") == releases/$package_id ]] || die "current package mismatch"
(cd "$current" && sha256sum --check --strict SHA256SUMS) || die "current package audit failed"
[[ $(sha "$current/SHA256SUMS") == "$package_sums_sha" ]] || die "the installed package is not the one that was loaded"
echo "P4FAB_REMOTE_LOAD_PASS package=$package_id"
finished

begin apply
priv_helper "$current/runtime-helper/apply.sh" gem0 64 1638 8 4
priv_helper "$current/runtime-helper/apply.sh" gem1 64 1638 8 4
echo "P4FAB_REMOTE_APPLY_PASS"
finished; begin rearm
priv_helper "$current/runtime-helper/rearm.sh" gem0
priv_helper "$current/runtime-helper/rearm.sh" gem1
echo "P4FAB_REMOTE_REARM_PASS"
finished; begin audit
priv_helper "$current/runtime-helper/audit.sh"
echo "P4FAB_REMOTE_AUDIT_PASS"
finished; begin table_reset
sudo "$current/table_reset" || die "table_reset failed"
echo "P4FAB_REMOTE_TABLE_RESET_PASS"
finished

if (( server_mode )); then
  begin server_start
  for x in servers server-configs; do [[ -d $runtime_root/$x ]] || mkdir -m 0755 -- "$runtime_root/$x"; done
  sudo install -d -o "$(id -u)" -g "$(id -g)" -m 0755 "$server_root" "$config_root" "$runtime_root/server-logs"
  if [[ -e $server_root/vnp4rs ]]; then
    printf '%s  %s\n' "$server_sha" "$server_root/vnp4rs" | sha256sum --check --status - || die "stored server SHA mismatch"
  else
    sudo install -m 0755 "$server" "$server_root/vnp4rs"
  fi
  printf '%s  %s\n' "$server_sha" "$server_root/vnp4rs" | sha256sum --check --status - || die "server SHA mismatch after install"
  if [[ ! -e $persistent_config ]]; then
    sudo install -m 0644 "$expected_config" "$persistent_config"
  fi
  cmp -s "$expected_config" "$persistent_config" || die "persistent YAML mismatch after install"
  grep -Fq "$package_dir" "$persistent_config" && die "persistent YAML references staging"
  sudo -n nohup "$server_root/vnp4rs" run-server "$persistent_config" > "$runtime_root/server-logs/$package_id.log" 2>&1 9<&- &
  server_pid=$!
  listening=0
  # 08-5o-7a: 20x0.25s=5s was too short once Server startup against a
  # large TCAM/STCAM table (tens of thousands of per-register MMIO
  # zero-init writes) is on the standard install path, not just a
  # worktree-local case: reproduced on production here (08-5o-7's Ternary
  # TCAM v2 deploy, Server still clearing the table when the old budget
  # expired and killed it). Same fix and reasoning as 08-5o-2a's
  # worktree-local change; this time it is the standard path, so it is
  # carried into production. Judgment logic itself is unchanged.
  for _ in {1..120}; do
    kill -0 "$server_pid" 2>/dev/null || die "Server exited during startup"
    if ss -ltnH 2>/dev/null | awk -v host="$grpc_host" -v port="$grpc_port" '
      {
        endpoint=$4
        sub(/^\[/, "", endpoint)
        sub(/\]:[0-9]+$/, "", endpoint)
        sub(/:[0-9]+$/, "", endpoint)
        if ($4 ~ (":" port "$") && (endpoint == host || endpoint == "0.0.0.0" || endpoint == "*" || endpoint == "::" || endpoint == "")) found=1
      }
      END {exit !found}
    '; then listening=1; break; fi
    sleep 0.25
  done
  (( listening )) || { kill "$server_pid" 2>/dev/null || true; die "Server listen timeout addr=$grpc_addr"; }
  kill -0 "$server_pid" 2>/dev/null || die "Server start failed"
  # What the success record names must be what is installed at the end.
  [[ $(sha "$current/SHA256SUMS") == "$package_sums_sha" && $(sha "$server_root/vnp4rs") == "$server_sha" && $(sha "$persistent_config") == "$server_config_sha" ]] \
    || { sudo pkill -x vnp4rs || true; die "installed files changed during the installation"; }
  echo "P4FAB_REMOTE_SERVER_LISTEN_PASS addr=$grpc_addr"
  finished
fi
echo "P4FAB_RUNTIME_REMOTE_PASS package=$package_id server=$server_mode mgmt_iface=$mgmt_iface"
