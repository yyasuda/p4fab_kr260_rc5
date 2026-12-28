#!/usr/bin/env bash
# Install p4fab-autoload on the KR260 from the directory of this file.  The mode stays as it is; a new
# installation is in Manual mode.  Nothing is loaded or started, and the running system is not changed.
set -euo pipefail
readonly R=
readonly lib=$R/usr/lib/p4fab-autoload units=$R/etc/systemd/system sbin=$R/usr/local/sbin
die() { echo "p4fab-autoload setup: $*; nothing was changed" >&2; exit 1; }
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
files=(p4fab-autoload README install_runtime_remote.sh verify_platform_contract.py platform-compatibility.env)
[[ $EUID == 0 ]] || die "run with sudo"
for f in "${files[@]}" p4fab-autoload.{service,timer}; do [[ -f $here/$f && ! -L $here/$f ]] || die "$f is missing"; done
for d in "$lib" "$units/timers.target.wants" "$sbin"; do [[ ! -L $d ]] || die "$d is a symbolic link"; done
[[ ! -e $sbin/p4fab-autoload || $(readlink "$sbin/p4fab-autoload") == /usr/lib/p4fab-autoload/p4fab-autoload ]] || die "$sbin/p4fab-autoload is another program"
release=$(sed -n 's/^kernel_release=//p' "$here/platform-compatibility.env"); [[ $release =~ ^[0-9A-Za-z.+-]+$ ]] || die "invalid kernel_release"
if [[ -e $R/run/lock/p4fab-runtime.lock ]]; then exec 9< "$R/run/lock/p4fab-runtime.lock"; flock -n 9 || die "a P4Fab load is running"; fi
mkdir -p "$lib" "$units/timers.target.wants" "$sbin"; chmod 0755 "$lib"
put() { install -m "$1" -- "$2" "$3.new"; mv -f -- "$3.new" "$3"; }       # never a half-written file
for f in "${files[@]}"; do case $f in *.sh|p4fab-autoload) m=0755;; *) m=0644;; esac; put $m "$here/$f" "$lib/$f"; done
for f in p4fab-autoload.{service,timer}; do t=$(mktemp); sed "s/@KERNEL_RELEASE@/$release/" "$here/$f" > "$t"; put 0644 "$t" "$units/$f"; rm -f -- "$t"; done
ln -sfn ../p4fab-autoload.timer "$units/timers.target.wants/p4fab-autoload.timer"
ln -sfn /usr/lib/p4fab-autoload/p4fab-autoload "$sbin/p4fab-autoload"
systemctl daemon-reload; sync -f "$lib"; sync -f "$units"
if [[ -e $R/etc/p4fab-autoload/automatic ]]; then
  echo "mode=Automatic (unchanged)"
  if [[ $(cat "$lib"/{install_runtime_remote.sh,verify_platform_contract.py,platform-compatibility.env} | sha256sum | cut -d' ' -f1) != "$(sed -n 's/^installer_sha256=//p' "$R/etc/p4fab-autoload/settings.env")" ]]; then
    echo "NOTE: the installer was updated. The next boot loads nothing until you install the runtime once and run 'sudo p4fab-autoload automatic'."; fi
else echo "mode=Manual"; fi
echo P4FAB_AUTOLOAD_SETUP_PASS
