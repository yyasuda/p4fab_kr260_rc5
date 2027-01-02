#!/usr/bin/env bash
# For the Makefile rule of the runtime package.  The TargetConfig and the package revision are settings,
# not files that make knows, so a finished package could stay although another one was requested.
# usage: stage_b_freshness.sh PACKAGE_DIR MARKER TARGET_CONFIG REVISION   (empty = not given)
# Touches MARKER, which makes the package out of date, only if a given value differs from the package.
set -euo pipefail
package=$1 marker=$2 target_config=$3 revision=$4
mkdir -p "$(dirname "$marker")"; [[ -e $marker ]] || touch -d @0 "$marker"
[[ -e $package/.complete ]] || exit 0
if [[ -n $target_config ]] && ! cmp -s "$target_config" "$package/target-config.json"; then
  echo "TargetConfig differs from the finished package; Stage B runs again"; touch "$marker"
elif [[ -n $revision && $(sed -n 's/^package_revision=//p' "$package/runtime-manifest") != "$revision" ]]; then
  echo "package revision differs from the finished package; Stage B runs again"; touch "$marker"
fi
