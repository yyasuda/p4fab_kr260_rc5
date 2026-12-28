#!/usr/bin/env bash
# Install p4fab-autoload (automatic load after a boot) on the KR260.  A new installation is in Manual
# mode: nothing is loaded.  Uses TARGET_HOST, TARGET_USER and TARGET_STAGE_DIR like the runtime installers.
set -euo pipefail
r=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
host=${TARGET_HOST:-} user=${TARGET_USER:-} stage=${TARGET_STAGE_DIR:-/tmp/p4fab-autoload-setup}-$$
[[ $# == 0 ]] || { echo "usage: TARGET_HOST=... TARGET_USER=... $0" >&2; exit 2; }
[[ -n $host && $host =~ ^[A-Za-z0-9._:-]+$ ]] || { echo 'unsafe TARGET_HOST' >&2; exit 2; }
[[ -n $user && $user =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo 'unsafe TARGET_USER' >&2; exit 2; }
[[ $stage =~ ^/tmp/[A-Za-z0-9._/-]+$ && $stage != *..* ]] || { echo 'TARGET_STAGE_DIR must be a safe absolute path below /tmp' >&2; exit 2; }
ssh -- "$user@$host" "umask 077 && test ! -e '$stage' && mkdir -p '$stage'"
scp -- "$r"/target/autoload/{p4fab-autoload,README,setup.sh,p4fab-autoload.service,p4fab-autoload.timer} "$r/target/install_runtime_remote.sh" \
  "$r/scripts/verify_platform_contract.py" "$r/config/platform-compatibility.env" "$user@$host:$stage/"
ssh -- "$user@$host" "sudo -n bash '$stage/setup.sh'; rc=\$?; rm -rf -- '$stage'; exit \$rc"
echo P4FAB_AUTOLOAD_INSTALL_PASS
