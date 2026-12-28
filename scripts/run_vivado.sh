#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <settings64.sh> <vivado arguments...>" >&2
  exit 2
fi
settings=$1
shift
if [[ ! -r "$settings" ]]; then
  echo "Vivado settings file is not readable: $settings" >&2
  exit 2
fi
source "$settings"
exec vivado "$@"
