#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <intermediate|all> <build-directory>" >&2
  exit 2
fi
mode=$1
build_dir=$(realpath -m "$2")
project_root=$(realpath "$(dirname "$0")/..")
case "$build_dir" in
  "$project_root"/build|"$project_root"/build/*) ;;
  *) echo "refusing to clean outside project build/: $build_dir" >&2; exit 2 ;;
esac
if [[ "$mode" == all ]]; then
  rm -rf -- "$build_dir"
elif [[ "$mode" == intermediate ]]; then
  rm -rf -- "$build_dir/p4" "$build_dir/vivado" "$build_dir/stamps" \
    "$build_dir/logs" "$build_dir/reports"
else
  echo "unknown clean mode: $mode" >&2
  exit 2
fi
