#!/usr/bin/env bash
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd); source "$here/common_07d5k.sh"
require_root; require_kernel; require_management
[[ $# == 5 ]] || die 'usage: apply_only_07d5k.sh gem0|gem1 QUANTUM REFRESH XOFF XON'
gem=$1; quantum=$2; refresh=$3; xoff=$4; xon=$5
require_both_roles; require_bootstrap "$gem"; require_loaded_identity "$gem"
for value in "$quantum" "$refresh" "$xoff" "$xon"; do [[ $value =~ ^[0-9]+$ ]] || die 'decimal values required'; done
(( quantum >= 1 && quantum <= 65535 && refresh >= 1 && refresh <= 4294967295 )) || die 'quantum/refresh range'
(( xon >= 0 && xon < xoff && xoff < 32 )) || die 'threshold range'
exec 9>"/run/lock/p4fab-07d5k-$gem-apply.lock"; flock -n 9 || die 'lock busy'
request="quantum=$quantum refresh_cycles=$refresh xoff_threshold=$xoff xon_threshold=$xon"
sysfs_write "$request" "$(gem_pause_cfg "$gem")" || die "$gem APPLY failed"
readback=$(line "$(gem_pause_cfg "$gem")")
for expected in "cached_quantum=$quantum" "cached_refresh_cycles=$refresh" "cached_xoff_threshold=$xoff" "cached_xon_threshold=$xon" "gem_quantum=$quantum" "active_refresh_cycles=$refresh" "active_xoff_threshold=$xoff" "active_xon_threshold=$xon"; do
  [[ " $readback " == *" $expected"* ]] || die "$gem readback mismatch: $expected"
done
require_generation_readback "$readback"
base=$(gem_config "$gem"); status=$(rd32 "$(printf '0x%X' $(( base + 0x0c )))")
(( (status & 0x1c) == 0 && (status & 0x2) != 0 )) || die "$gem config status mismatch"
(( ($(rd32 "$(gem_handshake "$gem")") & 7) == 6 )) || die "$gem APPLY changed BOOTSTRAP handshake"
printf 'APPLY_PASS %s gem=%s request="%s" status=%s\n' "$(date --iso-8601=ns)" "$gem" "$request" "$status"
