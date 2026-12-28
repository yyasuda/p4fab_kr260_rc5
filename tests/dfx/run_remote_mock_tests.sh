#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
producer=$repo/scripts/dfx_workflow/source_first_transaction.sh
package=${1:-/tmp/08_3b4p_package_9a4ce37}
work=${2:-/tmp/08_3b4b1g_remote_mock}
mkdir -p "$work/results"
remote=$work/production-remote.sh
"$producer" --package "$package" --emit-remote-shell "$remote" >/dev/null
bash -n "$remote"

setup_case() {
  local root=$1
  mkdir -p "$root"/{manager,runtime/runtime-helper,runtime/restore-helper,stage/full,stage/rm-a,stage/rm-b,firmware,bin}
  printf 'operating\n' >"$root/manager/state"
  printf '0\n' >"$root/manager/flags"
  : >"$root/manager/firmware"
  printf 'run\n' >"$root/gem0"
  printf 'run\n' >"$root/gem1"
  cp "$package/full/p4fab_dfx_initial_full.bit.bin" "$root/stage/full/"
  cp "$package/rm-a/artifacts/rm_partial.bit.bin" "$root/stage/rm-a/"
  cp "$package/rm-b/artifacts/rm_partial.bit.bin" "$root/stage/rm-b/"
  for rm in rm-a rm-b; do
    cp "$package/$rm/main.json" "$root/stage/$rm/"
    cp "$package/$rm/p4info/p4fab.p4info.json" "$root/stage/$rm/"
    cp "$package/$rm/software/driver/lib/libvitisnetp4drv.so" "$root/stage/$rm/"
  done
  cp "$package/full/p4fab_dfx_initial_full.bit.bin" "$root/recovery.bit.bin"

  cat >"$root/mock-helper" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
name=$(basename "$0")
printf '%s %s\n' "$name" "$*" >>"$MOCK_LOG"
[[ ${MOCK_SLEEP_STAGE:-} == "$name" ]] && sleep 30
case $name in
  prepare_only_07d5k.sh) fail=prepare;;
  apply_only_07d5k.sh) fail=apply;;
  rearm_only_07d5k.sh) fail=rearm;;
  audit_snapshot_07d5k.sh) fail=audit;;
  load_only_07d5k.sh) fail=recovery;;
  p4fab-reset) fail=reset;;
  table_reset) fail=table-reset;;
  *) fail=unknown;;
esac
[[ ${MOCK_HELPER_FAIL:-} == "$fail" ]] && exit 91
exit 0
EOF
  chmod +x "$root/mock-helper"
  for helper_name in prepare_only_07d5k.sh apply_only_07d5k.sh rearm_only_07d5k.sh audit_snapshot_07d5k.sh; do
    ln -s "$root/mock-helper" "$root/runtime/runtime-helper/$helper_name"
  done
  ln -s "$root/mock-helper" "$root/runtime/restore-helper/load_only_07d5k.sh"
  ln -s "$root/mock-helper" "$root/runtime/p4fab-reset"
  ln -s "$root/mock-helper" "$root/stage/rm-a/table_reset"
  ln -s "$root/mock-helper" "$root/stage/rm-b/table_reset"

cat >"$root/bin/devmem" <<'EOF'
#!/usr/bin/env bash
[[ $1 == devmem ]] || exit 92
case $2 in
  0xA0009010) printf '%s\n' "${MOCK_RST1_VALUE:-0x52535431}";;
  0xA000900C) printf '%s\n' "${MOCK_GENERATION_VALUE:-0x07D60001}";;
  *) exit 92;;
esac
EOF
  cat >"$root/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
  cat >"$root/bin/ss" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
  chmod +x "$root/bin/"*
}

run_case() {
  local name=$1 fail_stage=${2:-} helper_fail=${3:-} expected_rc=${4:-1} hold_lock=${5:-0} expect_recovery=${6:-auto}
  local root=$work/$name log=$work/results/$name.log rc reset_a reset_b
  local helper_count=0 firmware_count=0
  local rst_value=0x52535431 generation_value=0x07D60001
  setup_case "$root"
  [[ $name == manager-state-mismatch ]] && printf 'error\n' >"$root/manager/state"
  [[ $name == generation-mismatch ]] && generation_value=0x00000000
  [[ $name == rst1-mismatch ]] && rst_value=0x00000000
  reset_a=$(sha256sum "$root/stage/rm-a/table_reset" | awk '{print $1}')
  reset_b=$(sha256sum "$root/stage/rm-b/table_reset" | awk '{print $1}')
  if [[ $hold_lock == 1 ]]; then exec 8>"$root/global.lock"; flock -n 8; fi
  set +e
  env PATH="$root/bin:$PATH" MOCK_LOG="$root/helper.log" MOCK_HELPER_FAIL="$helper_fail" \
    MOCK_RST1_VALUE="$rst_value" MOCK_GENERATION_VALUE="$generation_value" \
    DFX_TEST_MODE=1 DFX_TEST_FAIL_STAGE="$fail_stage" \
    DFX_MANAGER_ROOT="$root/manager" DFX_RUNTIME_ROOT="$root/runtime" DFX_STAGE_ROOT="$root/stage" \
    DFX_FAMILY_ID=mock-family DFX_RECOVERY_SHA="$(sha256sum "$root/recovery.bit.bin" | awk '{print $1}')" \
    DFX_RECOVERY_FILE="$root/recovery.bit.bin" DFX_GLOBAL_LOCK="$root/global.lock" \
    DFX_FIRMWARE_ROOT="$root/firmware" DFX_FIRMWARE_PREFIX=xilinx/source-first \
    DFX_GEM0_GATE="$root/gem0" DFX_GEM1_GATE="$root/gem1" DFX_DEVMEM_BIN="$root/bin/devmem" \
    DFX_FULL_SHA="$(sha256sum "$root/stage/full/p4fab_dfx_initial_full.bit.bin" | awk '{print $1}')" \
    DFX_RM_A_SHA="$(sha256sum "$root/stage/rm-a/rm_partial.bit.bin" | awk '{print $1}')" \
    DFX_RM_B_SHA="$(sha256sum "$root/stage/rm-b/rm_partial.bit.bin" | awk '{print $1}')" \
    DFX_RM_A_RESET_SHA="$reset_a" DFX_RM_B_RESET_SHA="$reset_b" \
    DFX_RM_A_MAIN_SHA="$(sha256sum "$root/stage/rm-a/main.json" | awk '{print $1}')" \
    DFX_RM_B_MAIN_SHA="$(sha256sum "$root/stage/rm-b/main.json" | awk '{print $1}')" \
    DFX_RM_A_P4INFO_SHA="$(sha256sum "$root/stage/rm-a/p4fab.p4info.json" | awk '{print $1}')" \
    DFX_RM_B_P4INFO_SHA="$(sha256sum "$root/stage/rm-b/p4fab.p4info.json" | awk '{print $1}')" \
    DFX_RM_A_SO_SHA="$(sha256sum "$root/stage/rm-a/libvitisnetp4drv.so" | awk '{print $1}')" \
    DFX_RM_B_SO_SHA="$(sha256sum "$root/stage/rm-b/libvitisnetp4drv.so" | awk '{print $1}')" \
    bash "$remote" >"$log" 2>&1
  rc=$?
  set -e
  if [[ $hold_lock == 1 ]]; then exec 8>&-; fi
  [[ $rc == "$expected_rc" ]] || { echo "FAIL $name rc=$rc expected=$expected_rc"; return 1; }
  [[ $(cat "$root/manager/flags") == 0 ]]
  if [[ $expected_rc == 0 ]]; then grep -qx DFX_SOURCE_FIRST_TRANSACTION_COMPLETE "$log"; fi
  if [[ $expect_recovery == auto && -n $fail_stage && $fail_stage != manager-state ]]; then
    [[ $(grep -c '^DFX_RECOVERY_ATTEMPT=1$' "$log" || true) == 1 ]]
  elif [[ $expect_recovery != auto ]]; then
    [[ $(grep -c '^DFX_RECOVERY_ATTEMPT=1$' "$log" || true) == "$expect_recovery" ]]
  fi
  flock -n "$root/global.lock" true
  [[ -f $root/helper.log ]] && helper_count=$(wc -l <"$root/helper.log")
  firmware_count=$(find "$root/firmware" -type f | wc -l)
  printf 'PASS %-18s rc=%s helpers=%s firmware_writes=%s flags=%s\n' "$name" "$rc" \
    "$helper_count" "$firmware_count" "$(cat "$root/manager/flags")"
}

run_case normal '' '' 0
run_case lock-contention '' '' 75 1 0
run_case manager-state-mismatch '' '' 1 0 0
run_case generation-mismatch '' '' 1 0 1
run_case rst1-mismatch '' '' 1 0 1
for stage in prepare full-load partial-load fpga-state generation rst1 reset table-reset apply rearm audit; do
  run_case "$stage" "$stage" '' 96
done
run_case signal-interruption signal-interruption '' 143
run_case remote-command '' reset 91 0 1
run_case recovery-failure full-load recovery 97

echo SOURCE_FIRST_REMOTE_MOCK_TEST_PASS
