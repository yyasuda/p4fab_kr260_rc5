#!/usr/bin/env bash
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd); source "$here/common_07d5k.sh"
require_root; require_kernel; require_management; require_both_roles; require_bootstrap gem0; require_bootstrap gem1
[[ $(sha256sum "$firmware" | awk '{print $1}') == "$expected_firmware_sha256" ]] || die 'firmware SHA-256 mismatch'
exec 9>/run/lock/p4fab-07d5k-load.lock; flock -n 9 || die 'lock busy'
timeout 20 sh -c 'printf "%s\n" "$1" > "$2"' sh "$firmware_rel" "$manager/firmware"
require_manager_operating; require_loaded_identity gem0; require_loaded_identity gem1
printf 'LOAD_PASS %s generation=%s firmware=%s\n' "$(date --iso-8601=ns)" "$expected_generation" "$firmware_rel"
