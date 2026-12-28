#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
script=$repo/scripts/dfx_workflow/source_first_transaction.sh
package=${1:-/tmp/08_3b4p_package_9a4ce37}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

mkdir "$tmp/bin"
for command in ssh scp; do
  printf '#!/usr/bin/env bash\necho "%s CALLED" >>"%s"\nexit 99\n' \
    "$command" "$tmp/network.trace" >"$tmp/bin/$command"
  chmod +x "$tmp/bin/$command"
done

PATH="$tmp/bin:$PATH" "$script" --package "$package" --operation family-cycle --dry-run >"$tmp/dry-run.log"
grep -qx 'SSH_COMMANDS_EXECUTED=0' "$tmp/dry-run.log"
grep -qx 'HARDWARE_CHANGES=0' "$tmp/dry-run.log"
grep -qx 'SOURCE_FIRST_TRANSACTION_DRY_RUN_PASS' "$tmp/dry-run.log"
[[ ! -e $tmp/network.trace ]]

PATH="$tmp/bin:$PATH" "$script" --package "$package" --operation restore --dry-run >"$tmp/restore.log"
grep -qx 'SOURCE_FIRST_TRANSACTION_DRY_RUN_PASS' "$tmp/restore.log"
[[ ! -e $tmp/network.trace ]]

for stage in lock-contention prepare full-load partial-load reset table-reset apply-rearm recovery ssh; do
  set +e
  "$script" --package "$package" --simulate-failure "$stage" >"$tmp/$stage.log" 2>&1
  rc=$?
  set -e
  [[ $rc == 20 ]]
  grep -qx 'CLEANUP=PASS' "$tmp/$stage.log"
  if [[ $stage == lock-contention ]]; then
    grep -qx 'RECOVERY_ATTEMPTS=0' "$tmp/$stage.log"
  else
    grep -qx 'RECOVERY_ATTEMPTS=1' "$tmp/$stage.log"
  fi
done

echo SOURCE_FIRST_TRANSACTION_LOCAL_TEST_PASS
