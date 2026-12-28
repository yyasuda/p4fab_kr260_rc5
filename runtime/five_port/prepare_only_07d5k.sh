#!/usr/bin/env bash
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd); source "$here/common_07d5k.sh"
require_root; require_kernel; require_management
[[ $# == 1 ]] || die 'usage: prepare_only_07d5k.sh gem0|gem1'
gem=$1; require_datapath_role "$gem"
[[ $(line "$(gem_gate "$gem")") == run ]] || die "$gem is not RUN"
exec 9>"/run/lock/p4fab-07d5k-$gem-prepare.lock"; flock -n 9 || die 'lock busy'
sysfs_write prepare "$(gem_gate "$gem")" || die "$gem prepare failed"
require_bootstrap "$gem"
printf 'PREPARE_PASS %s gem=%s\n' "$(date --iso-8601=ns)" "$gem"
