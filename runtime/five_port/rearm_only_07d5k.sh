#!/usr/bin/env bash
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd); source "$here/common_07d5k.sh"
require_root; require_kernel; require_management
[[ $# == 1 ]] || die 'usage: rearm_only_07d5k.sh gem0|gem1'
gem=$1; require_both_roles; require_bootstrap "$gem"; require_loaded_identity "$gem"
exec 9>"/run/lock/p4fab-07d5k-$gem-rearm.lock"; flock -n 9 || die 'lock busy'
readback=$(line "$(gem_pause_cfg "$gem")"); generation_field=${readback##* generation=}; generation_field=${generation_field%% *}; require_generation_value "$generation_field"
status_base=$(gem_status "$gem"); config_base=$(gem_config "$gem")
config_status=$(rd32 "$(printf '0x%X' $(( config_base + 0x0c )))")
(( (config_status & 0x1c) == 0 && (config_status & 0x2) != 0 )) || die "$gem config not rearmable"
xon_before=$(rd32 "$(printf '0x%X' $(( status_base + 8 )))"); confirm_before=$(rd32 "$(printf '0x%X' $(( status_base + 0x10 )))")
axierr_before=$(rd32 "$(printf '0x%X' $(( status_base + 0x14 )))"); axitimeout_before=$(rd32 "$(printf '0x%X' $(( status_base + 0x18 )))"); completion_before=$(rd32 "$(printf '0x%X' $(( status_base + 0x1c )))")
sysfs_write rearm "$(gem_gate "$gem")" || die "$gem rearm failed"
[[ $(line "$(gem_gate "$gem")") == run ]] || die "$gem did not enter RUN"
(( ($(rd32 "$(gem_handshake "$gem")") & 7) == 7 )) || die "$gem RUN handshake mismatch"
(( ($(rd32 "$(gem_mac_base "$gem")") & 0x1c) == 0x1c )) || die "$gem RE/TE/MPE mismatch"
for attempt in {1..100}; do
  status_after=$(rd32 "$status_base"); generation_after=$(rd32 "$(printf '0x%X' $(( config_base + 0x20 )))")
  xon_after=$(rd32 "$(printf '0x%X' $(( status_base + 8 )))"); confirm_after=$(rd32 "$(printf '0x%X' $(( status_base + 0x10 )))")
  axierr_after=$(rd32 "$(printf '0x%X' $(( status_base + 0x14 )))"); axitimeout_after=$(rd32 "$(printf '0x%X' $(( status_base + 0x18 )))"); completion_after=$(rd32 "$(printf '0x%X' $(( status_base + 0x1c )))")
  if (( (status_after & 0x10) != 0 || $(counter_delta32 "$axierr_before" "$axierr_after") >= 1 || $(counter_delta32 "$axitimeout_before" "$axitimeout_after") >= 1 || $(counter_delta32 "$completion_before" "$completion_after") >= 1 || ( $(counter_delta32 "$xon_before" "$xon_after") >= 1 && $(counter_delta32 "$confirm_before" "$confirm_after") >= 1 ) )); then break; fi
  sleep 0.02
done
require_rearm_observation "$status_after" "$generation_after" "$xon_before" "$xon_after" "$confirm_before" "$confirm_after" "$axierr_before" "$axierr_after" "$axitimeout_before" "$axitimeout_after" "$completion_before" "$completion_after"
printf 'REARM_PASS %s gem=%s xon_delta=%s confirm_delta=%s fault=0\n' "$(date --iso-8601=ns)" "$gem" "$(counter_delta32 "$xon_before" "$xon_after")" "$(counter_delta32 "$confirm_before" "$confirm_after")"
