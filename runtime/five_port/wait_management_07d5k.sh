#!/usr/bin/env bash
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
source "$here/common_07d5k.sh"

timeout_s=${1:-$management_wait_seconds}
wait_for_management "$timeout_s"
echo "PASS: USB management carrier and ssh.service active (${mgmt_iface})"
