#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
usage: prepare_source.sh --destination DIR [--source URL_OR_LOCAL_REPOSITORY]
       [--identity-output FILE]
EOF
}

server_dir=$(cd "$(dirname "$0")" && pwd)
source_repo=https://github.com/iHalt10/vnp4_runtime_server
upstream_commit=e26eb33ad186cd580a5004e09b87d06f26ceb7c8
destination=
identity_output=

while (($#)); do
  case $1 in
    --destination) (($# >= 2)) || { usage >&2; exit 2; }; destination=$2; shift 2 ;;
    --source) (($# >= 2)) || { usage >&2; exit 2; }; source_repo=$2; shift 2 ;;
    --identity-output) (($# >= 2)) || { usage >&2; exit 2; }; identity_output=$2; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ -n $destination ]] || { echo 'ERROR: --destination is required' >&2; exit 2; }
[[ ! -e $destination ]] || { echo "ERROR: refusing to overwrite $destination" >&2; exit 3; }
destination_parent=$(dirname "$destination")
[[ -d $destination_parent ]] || { echo "ERROR: destination parent missing: $destination_parent" >&2; exit 3; }
destination=$(realpath -m "$destination")
if [[ -z $identity_output ]]; then identity_output=$destination.p4fab-identity; fi
[[ ! -e $identity_output ]] || { echo "ERROR: refusing to overwrite $identity_output" >&2; exit 3; }

readonly patch_names=(
  0001-vnp4-2.5-table-config-key-name-fields.patch
  0002-vnp4-2.5-main-control-pipeline.patch
  0003-vnp4-2.5-program-json-fields.patch
  0004-vnp4-2.5-design-ids.patch
  0005-vnp4-p4info-ids.patch
  0006-vnp4-action-encoding.patch
  0007-fixed-pipeline-rpc-correctness.patch
  0008-exact-modify-error-handling.patch
  0009-filtered-table-read.patch
  0010-multiple-exact-fields-action-parameters.patch
  0011-vnp4-match-types-priority-default-read.patch
  0012-vnp4-program-json-scalar-fields.patch
  0013-standard-register-entry.patch
  0014-standard-counter-entry.patch
  0015-counter-all-index-read-modify.patch
  0016-counter-non-destructive-read-mode.patch
  0017-p4-declaration-order-multi-field-key.patch
  0018-preserve-table-local-action-ordinals.patch
  0019-optional-p4info-collections.patch
  0020-priority-width-and-p4info-annotations.patch
  0021-priority-width-mode-guard-and-global-action-fixture.patch
  0022-stcam-lpm-priority-correction.patch
  0023-lpm-priority-scope-and-noncanonical-bytestrings.patch
  0024-stcam-priority-width-characterization-and-bytestring-overlength.patch
  0025-optional-field-mask-metadata-integration.patch
  0026-stcam-explicit-priority-width-correction.patch
  0027-normalize-value-hardening.patch
  0028-accept-omitted-type-info.patch
)
(cd "$server_dir" && sha256sum -c PATCHES.sha256)
mapfile -t manifest_names < <(awk '{sub(/^\*/, "", $2); sub(/^patches\//, "", $2); print $2}' "$server_dir/PATCHES.sha256")
[[ ${manifest_names[*]} == "${patch_names[*]}" ]] || {
  echo 'ERROR: patch manifest order/content mismatch' >&2; exit 3;
}
git clone --no-checkout -- "$source_repo" "$destination"
git -C "$destination" checkout --detach "$upstream_commit"
[[ $(git -C "$destination" rev-parse HEAD) == "$upstream_commit" ]] || {
  echo 'ERROR: upstream commit identity mismatch' >&2; exit 4;
}

declare -A protected_before
for file in Cargo.toml Cargo.lock build.rs; do
  [[ -f $destination/$file ]] || { echo "ERROR: upstream file missing: $file" >&2; exit 4; }
  protected_before[$file]=$(sha256sum "$destination/$file" | awk '{print $1}')
done

for patch_name in "${patch_names[@]}"; do
  patch=$server_dir/patches/$patch_name
  git -C "$destination" apply --check "$patch"
  git -C "$destination" apply --index "$patch"
done
git -C "$destination" diff --cached --check

for file in Cargo.toml Cargo.lock build.rs; do
  after=$(sha256sum "$destination/$file" | awk '{print $1}')
  [[ $after == "${protected_before[$file]}" ]] || {
    echo "ERROR: protected upstream file changed: $file" >&2; exit 5;
  }
done

patched_tree=$(git -C "$destination" write-tree)
patch_manifest_sha=$(sha256sum "$server_dir/PATCHES.sha256" | awk '{print $1}')
cat >"$identity_output" <<EOF
P4FAB_SERVER_SOURCE_FORMAT=1
UPSTREAM_URL=$source_repo
UPSTREAM_COMMIT=$upstream_commit
PATCH_MANIFEST_SHA256=$patch_manifest_sha
PATCHED_TREE=$patched_tree
CARGO_TOML_SHA256=${protected_before[Cargo.toml]}
CARGO_LOCK_SHA256=${protected_before[Cargo.lock]}
BUILD_RS_SHA256=${protected_before[build.rs]}
EOF

cat "$identity_output"
echo "P4RUNTIME_SERVER_SOURCE_PREPARE_PASS destination=$destination"
