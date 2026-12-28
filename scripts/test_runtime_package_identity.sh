#!/usr/bin/env bash
# Package identity policy test for `p4fab-load --self-test-package`.
# Works on temporary copies below /tmp; the input package is never modified.
#
# package_id is "<canonical>-r<revision>", where <canonical> is the SHA-256 of
# the p4fab-runtime-identity-v2 record written by package_five_port_runtime.sh.
# It is not the bitstream SHA-256 (generation_id).
set -euo pipefail

[[ $# -eq 1 ]] || { echo "usage: $0 <runtime-package-directory>" >&2; exit 2; }
package_dir=$(realpath "$1")
project_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
helper="$project_root/target/p4fab-load"
test_root=$(mktemp -d /tmp/p4fab-package-policy.XXXXXX)
trap 'rm -rf -- "$test_root"' EXIT INT TERM HUP
runtime="$test_root/runtime"

fail() { echo "P4FAB_PACKAGE_POLICY_TEST_FAIL: $*" >&2; exit 1; }
sha() { sha256sum -- "$1" | cut -d' ' -f1; }
manifest_value() { sed -n "s/^$2=//p" "$1/runtime-manifest"; }
# Same file set as the packager: every package file except the list itself.
write_sums() {
  (cd "$1" && find . -type f ! -name SHA256SUMS ! -name .complete -printf '%P\n' |
    sort | xargs sha256sum > SHA256SUMS)
}
accept() { "$helper" --self-test-package "$1" "$runtime" >/dev/null || fail "rejected valid package: $2"; }
# The package must be rejected for the expected reason, and "current" must stay.
reject() {
  local before log; before=$(readlink "$runtime/current")
  if log=$("$helper" --self-test-package "$1" "$runtime" 2>&1); then fail "accepted: $3"; fi
  grep -Fq -- "$2" <<<"$log" || { echo "$log" >&2; fail "unexpected rejection reason: $3"; }
  [[ $(readlink "$runtime/current") == "$before" ]] || fail "current changed by a rejected package: $3"
  echo "REJECT_PASS case=$3"
}

cp -a -- "$package_dir" "$test_root/input"
input="$test_root/input"
generation=$(manifest_value "$input" generation_id)
revision=$(manifest_value "$input" package_revision)
package_id=$(manifest_value "$input" package_id)
[[ "$generation" =~ ^[0-9a-f]{64}$ && "$revision" =~ ^[1-9][0-9]*$ ]] || fail "invalid manifest"

canonical=$(printf 'p4fab-runtime-identity-v2\nbitstream_sha256=%s\np4info_sha256=%s\nmain_json_sha256=%s\ntarget_config_sha256=%s\nabi_descriptor_sha256=%s\n' \
  "$(sha "$input/p4fab_kr260.bit.bin")" "$(sha "$input/p4fab.p4info.json")" "$(sha "$input/main.json")" \
  "$(sha "$input/target-config.json")" "$(sha "$input/hardware-abi.env")" | sha256sum | cut -d' ' -f1)
[[ "$package_id" == "$canonical-r$revision" ]] || fail "package_id does not match its identity inputs: $package_id"
[[ "$(manifest_value "$input" matching_package_id)" == "$package_id" ]] || fail "matching_package_id differs"
echo "IDENTITY_PASS package=$package_id"

# Legacy v3 location must remain separate and untouched.
mkdir -p "$runtime/releases/$generation"
printf 'legacy-v3-sentinel\n' > "$runtime/releases/$generation/KEEP"

# Installing the same package twice is idempotent.
accept "$input" first-install
accept "$input" reinstall
[[ $(<"$runtime/releases/$generation/KEEP") == legacy-v3-sentinel ]] || fail "legacy release was modified"

# A new revision of the same content is stored next to the first one.
next_id="$canonical-r$((revision + 1))"
cp -a -- "$input" "$test_root/input-next"
sed -i "s/^package_revision=.*/package_revision=$((revision + 1))/; s/^\(matching_\)\?package_id=.*/\1package_id=$next_id/" \
  "$test_root/input-next/runtime-manifest"
write_sums "$test_root/input-next"
accept "$test_root/input-next" next-revision
[[ -d "$runtime/releases/$package_id" && -d "$runtime/releases/$next_id" ]] || fail "release directories missing"
[[ $(readlink "$runtime/current") == "releases/$next_id" ]] || fail "current does not select the new revision"
echo "ACCEPT_PASS releases=$package_id,$next_id"

cp -a -- "$input" "$test_root/collision"
printf '\n' >> "$test_root/collision/main.json"
write_sums "$test_root/collision"
reject "$test_root/collision" "package identity collision" same-id-different-content

cp -a -- "$input" "$test_root/checksum-bad"
printf '\n' >> "$test_root/checksum-bad/main.json"
reject "$test_root/checksum-bad" "staged SHA256SUMS validation failed" checksum-mismatch

echo "P4FAB_PACKAGE_POLICY_TEST_PASS generation=$generation package=$package_id"
