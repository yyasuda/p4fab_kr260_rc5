#!/usr/bin/env bash
set -euo pipefail

# P4Fab開発者向けServer回帰（内部qualification用、125件）。入力系列・fixture割当・
# 生成経路を固定する。KR260、Vivado、正式source tree、既存packageにはアクセス・変更しない。
#
# 固定fixture、固定upstream checkout、固定baseline driverを収めたartifact root（非配布）を
# 前提とする。利用者向けのServer buildは build_server.sh であり、本scriptは不要。
# Server buildは build_server.sh を共通に使用する。

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
UPSTREAM_COMMIT=e26eb33ad186cd580a5004e09b87d06f26ceb7c8

usage() {
  cat >&2 <<'EOF'
usage: run_server_qemu_regression.sh --output DIR --artifact-root DIR --qemu PATH
                                     [--rust-env FILE] [--linker PATH] [--sysroot DIR]
                                     [--driver-root DIR]

  --artifact-root DIR  固定fixture/upstream/driverの保全先（env P4FAB_SERVER_ARTIFACT_ROOT）
  --qemu PATH          qemu-aarch64 user mode（env P4FAB_QEMU_AARCH64）
  --rust-env FILE      Rust 1.90.0環境のsource file（env P4FAB_RUST_ENV、任意）
  --linker PATH        AArch64 linker（env P4FAB_AARCH64_LINKER、既定 /usr/bin/aarch64-linux-gnu-gcc）
  --sysroot DIR        AArch64 sysroot（既定 /usr/aarch64-linux-gnu）
  --driver-root DIR    Server buildに使うdriver（既定 <artifact-root>/driver＝固定baseline driver）。
                       Stage A driverでbuildしたServerを回帰する場合に指定する。
EOF
}
OUTPUT_DIR=
ARTIFACT_ROOT=${P4FAB_SERVER_ARTIFACT_ROOT:-}
QEMU=${P4FAB_QEMU_AARCH64:-}
RUST_ENV=${P4FAB_RUST_ENV:-}
LINKER=${P4FAB_AARCH64_LINKER:-/usr/bin/aarch64-linux-gnu-gcc}
SYSROOT=/usr/aarch64-linux-gnu
DRIVER_ROOT_OPT=
while (($#)); do
  case "$1" in
    --output) (($# >= 2)) || { usage; exit 2; }; OUTPUT_DIR=$2; shift 2 ;;
    --artifact-root) (($# >= 2)) || { usage; exit 2; }; ARTIFACT_ROOT=$2; shift 2 ;;
    --qemu) (($# >= 2)) || { usage; exit 2; }; QEMU=$2; shift 2 ;;
    --rust-env) (($# >= 2)) || { usage; exit 2; }; RUST_ENV=$2; shift 2 ;;
    --linker) (($# >= 2)) || { usage; exit 2; }; LINKER=$2; shift 2 ;;
    --sysroot) (($# >= 2)) || { usage; exit 2; }; SYSROOT=$2; shift 2 ;;
    --driver-root) (($# >= 2)) || { usage; exit 2; }; DRIVER_ROOT_OPT=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
done
[[ -n "$OUTPUT_DIR" && -n "$ARTIFACT_ROOT" && -n "$QEMU" ]] || { usage; exit 2; }
ARTIFACT_ROOT=$(realpath -m "$ARTIFACT_ROOT")
DRIVER_ROOT=${DRIVER_ROOT_OPT:-$ARTIFACT_ROOT/driver}
DRIVER_ROOT=$(realpath -m "$DRIVER_ROOT")
OUTPUT_DIR=$(realpath -m "$OUTPUT_DIR")
[[ ! -e "$OUTPUT_DIR" ]] || { echo "ERROR: output already exists: $OUTPUT_DIR" >&2; exit 3; }
mkdir -p "$OUTPUT_DIR"

require_file() { [[ -f "$1" ]] || { echo "ERROR: missing fixed input: $1" >&2; exit 4; }; }
expect_sha() {
  local expected=$1 file=$2 actual
  require_file "$file"
  actual=$(sha256sum "$file" | awk '{print $1}')
  [[ "$actual" == "$expected" ]] || { echo "ERROR: SHA mismatch: $file expected=$expected actual=$actual" >&2; exit 5; }
}

UPSTREAM="$ARTIFACT_ROOT/upstream"
FIX="$ARTIFACT_ROOT/fixtures"
GEN="$ARTIFACT_ROOT/generation/r5"
[[ -z "$RUST_ENV" ]] || require_file "$RUST_ENV"
require_file "$LINKER"
require_file "$QEMU"
[[ -d "$SYSROOT" ]] || { echo "ERROR: AArch64 sysroot missing: $SYSROOT" >&2; exit 4; }
require_file "$DRIVER_ROOT/lib/libvitisnetp4drv.a"
[[ -d "$UPSTREAM/.git" ]] || { echo "ERROR: fixed upstream checkout missing: $UPSTREAM" >&2; exit 4; }
[[ "$(git -C "$UPSTREAM" rev-parse HEAD)" == "$UPSTREAM_COMMIT" ]] || { echo "ERROR: upstream HEAD mismatch" >&2; exit 5; }

(cd "$REPO/p4runtime/server" && sha256sum --check --strict PATCHES.sha256)
grep -q '0019-optional-p4info-collections.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0019 absent" >&2; exit 5; }
# 08-5o-7: patches 0020-0027 are now part of the official patch set (see
# PATCHES.sha256/prepare_source.sh), integrating the non-exact-table (TCAM/
# STCAM/LPM/Range/Optional) priority and P4Info-normalization work validated
# across rounds 08-5o-2 through 08-5o-6.
grep -q '0020-priority-width-and-p4info-annotations.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0020 absent" >&2; exit 5; }
grep -q '0021-priority-width-mode-guard-and-global-action-fixture.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0021 absent" >&2; exit 5; }
grep -q '0022-stcam-lpm-priority-correction.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0022 absent" >&2; exit 5; }
grep -q '0023-lpm-priority-scope-and-noncanonical-bytestrings.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0023 absent" >&2; exit 5; }
grep -q '0024-stcam-priority-width-characterization-and-bytestring-overlength.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0024 absent" >&2; exit 5; }
grep -q '0025-optional-field-mask-metadata-integration.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0025 absent" >&2; exit 5; }
grep -q '0026-stcam-explicit-priority-width-correction.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0026 absent" >&2; exit 5; }
grep -q '0027-normalize-value-hardening.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0027 absent" >&2; exit 5; }
# 08-12-3b: patch 0028 accepts a P4Info without typeInfo (program without any
# table, register or counter).
grep -q '0028-accept-omitted-type-info.patch' "$REPO/p4runtime/server/PATCHES.sha256" || { echo "ERROR: patch 0028 absent" >&2; exit 5; }

expect_sha f6c55c65f35b5f71d6c471f6a9a3e8f77e981aca413b6016012e9bdc4fb9dc15 "$FIX/standard-table/main.json"
expect_sha a73fab9350b5f4cd9316953071ff9294011e82eb8a8b7ada5ad15f10853fce6d "$FIX/standard-table/p4fab.p4info.json"
expect_sha 9db15b06375f6efaf481937f6b86489262962e7bbd5313a9fd3f1670c461a622 "$FIX/standard-table/target-config.json"
expect_sha b0866b81356bb63b5e9ae411c551c180ffbdbe46fe624b4ab91345a5d9e51926 "$FIX/current/p4fab.p4info.json"
expect_sha 703d8f09cc3d76b0baaf0079d53d2c05185855cca06a69f18256bd104c66a53e "$FIX/current/target-config.json"
expect_sha e4b4127dda6b2d615b18a0b10fea4b5caed435dedf4251e8bd1fa33e70aabec0 "$FIX/register/p4fab.p4info.json"
expect_sha 11432a88082ed68a4d086c76bc8d48030319a1315143a7c1f5e89baaaa6d6cf9 "$FIX/register/target-config.json"
expect_sha 8efe08d50cf5ac9e2a9e2d6cfa6f884352b6e6df5a8305742c03cc1fd0e869e2 "$FIX/counter/p4fab.p4info.json"
expect_sha 72b0ec5c00558f7c846a79a9ced4b0b8c0e64660787dcd4992a8adb71af4b129 "$FIX/counter/target-config.json"
expect_sha d434d7101f6f5fab81b84634f996e619d255a3aec0b51d96de0274c9173e5889 "$FIX/register/vitis_net_p4_core_pkg.sv"
expect_sha 68c10d8fe7b37003b932104f77beec1725906165a2e6e1ad12078d62f8a315b9 "$FIX/counter/vitis_net_p4_core_pkg.sv"
# 08-5o-2b: real KR260 hardware-built P4Info/TargetConfig for a globally
# (control-block-outside) scoped action, exercising
# globally_scoped_action_aligns_by_bare_name().
expect_sha 47f5e99eb39b790735e6d5cca5932a5327a24ccc09de8c913ba3d3d223d95108 "$FIX/global-action/p4fab.p4info.json"
expect_sha 28d473dc2602c863219c0928da442ce2f56432d8d7589bc2149cf737eee5c1db "$FIX/global-action/target-config.json"
# 08-5o-5a: real KR260 hardware-built main.json/P4Info/TargetConfig for a
# table whose single key is declared with the VNP4 `field_mask` match_kind
# (driver FormatString "16b"); exercises the main.json field_mask->Optional
# alias (patch 0025) and the normalize-p4info P4Info conversion (patches
# 0025, 0027). Promoted into this permanent fixture store in 08-5o-7 so the
# standard regression script is self-contained (previously lived only under
# each round's own worktree-sibling directory).
expect_sha 8172d59ebab41094de585f015827d3794d751d113d54257257568d08a8fe2884 "$FIX/optional-field-mask/p4fab.p4info.json"
expect_sha 5b79ad4e561be91fb8604cf5b81856421132d29d9177c50a01fb4aaf440ebd5a "$FIX/optional-field-mask/target-config.json"
expect_sha 9b72701c17dc9333fe457ddec1750a98c8276b4415442bd6aa5c3a25ea0461cd "$FIX/optional-field-mask/main.json"
expect_sha e813b903c3aa3003110d9fc3e08fae1caa01659d374868d5cbda914082a33747 "$GEN/libvitisnetp4drv.so"
expect_sha cd9bf0031e19622c875ceec51668d480a579952ecd964be0ce5582266bcb54fd "$GEN/main.json"
expect_sha b0866b81356bb63b5e9ae411c551c180ffbdbe46fe624b4ab91345a5d9e51926 "$GEN/p4fab.p4info.json"
expect_sha 811a6824ad7c36c9bca0dde2c42026ae613ed4c04c2d077cbe1586b7d0556589 "$GEN/vitis_net_p4_core_pkg.sv"

WORK=$(mktemp -d /tmp/p4fab-server-regression-work.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
BUILD_OUT="$OUTPUT_DIR/server-build"
IDENTITY="$OUTPUT_DIR/source.identity"
COMMANDS="$OUTPUT_DIR/commands.log"
exec > >(tee "$OUTPUT_DIR/standard-regression.log") 2>&1
printf 'EXECUTION_DIRECTORY=%s\n' "$OUTPUT_DIR"
printf 'ARTIFACT_ROOT=%s\nUPSTREAM_COMMIT=%s\nDRIVER_ROOT=%s\nQEMU=%s\nSYSROOT=%s\n' \
  "$ARTIFACT_ROOT" "$UPSTREAM_COMMIT" "$DRIVER_ROOT" "$QEMU" "$SYSROOT"

echo '[1-2/5] prepare patched source and AArch64 cross-build (build_server.sh)'
build_cmd=("$REPO/p4runtime/scripts/build_server.sh" --driver-root "$DRIVER_ROOT" --output "$BUILD_OUT"
           --upstream "$UPSTREAM" --linker "$LINKER")
[[ -z "$RUST_ENV" ]] || build_cmd+=(--rust-env "$RUST_ENV")
printf '%q ' "${build_cmd[@]}" | tee "$COMMANDS"; echo | tee -a "$COMMANDS"
"${build_cmd[@]}"
cp "$BUILD_OUT/source.identity" "$IDENTITY"
cat "$BUILD_OUT/cargo-test-no-run.log" "$BUILD_OUT/cargo-build.log" >"$OUTPUT_DIR/server-build.log"
SERVER_BINARY="$BUILD_OUT/vnp4rs"
require_file "$SERVER_BINARY"
TARGET="$BUILD_OUT/cargo-target"

echo '[3/5] fixed R5 TargetConfig generation'
GEN_WORK="$WORK/r5-targetconfig"
mkdir -p "$GEN_WORK"
cp "$GEN/libvitisnetp4drv.so" "$GEN/main.json" "$GEN/vitis_net_p4_core_pkg.sv" "$GEN_WORK/"
cd "$GEN_WORK"
GEN_CMD="$QEMU -L $SYSROOT $SERVER_BINARY generate-target-config ./libvitisnetp4drv.so ./main.json vitis_net_p4_core --register-metadata ./vitis_net_p4_core_pkg.sv --counter-metadata ./vitis_net_p4_core_pkg.sv"
echo "$GEN_CMD" | tee -a "$COMMANDS"
timeout 60 "$QEMU" -L "$SYSROOT" "$SERVER_BINARY" generate-target-config ./libvitisnetp4drv.so ./main.json vitis_net_p4_core --register-metadata ./vitis_net_p4_core_pkg.sv --counter-metadata ./vitis_net_p4_core_pkg.sv >"$OUTPUT_DIR/targetconfig-generation.log" 2>&1
require_file "$GEN_WORK/target-config.json"
cp "$GEN_WORK/target-config.json" "$OUTPUT_DIR/r5-target-config.generated.json"
python3 -I - "$OUTPUT_DIR/r5-target-config.generated.json" <<'PY'
import json, sys
d=json.load(open(sys.argv[1]))
tables=d.get("TableList", d.get("Tables", []))
if isinstance(tables, dict): tables=list(tables.values())
if len(tables) != 1: raise SystemExit(f"unexpected table count: {len(tables)}")
actions=tables[0].get("Config", {}).get("ActionList", tables[0].get("ActionList", {}))
if not isinstance(actions, dict): raise SystemExit("ActionList is not an object")
seen={v.get("NameString"): v.get("DriverIndex") for v in actions.values()}
expected={"forward":0,"drop":1,"default_to_j10b":2}
if seen != expected: raise SystemExit(f"unexpected action mapping: {seen}")
print("TARGETCONFIG_ACTION_DRIVERINDEX_PASS", seen)
PY

echo '[4/5] fixed 125-test QEMU regression (79 base + 36 from 08-5o patches 0020-0026 + 5 from patch 0027 + 5 from patch 0028)'
export VNP4_P4INFO_JSON="$FIX/standard-table/p4fab.p4info.json"
export VNP4_TARGET_CONFIG_JSON="$FIX/standard-table/target-config.json"
export VNP4_PROGRAM_JSON="$FIX/standard-table/main.json"
export VNP4_ACTION_ID_P4INFO_JSON="$FIX/current/p4fab.p4info.json"
export VNP4_ACTION_ID_TARGET_CONFIG_JSON="$FIX/current/target-config.json"
export VNP4_REGISTER_P4INFO_JSON="$FIX/register/p4fab.p4info.json"
export VNP4_REGISTER_TARGET_CONFIG_JSON="$FIX/register/target-config.json"
export VNP4_COUNTER_P4INFO_JSON="$FIX/counter/p4fab.p4info.json"
export VNP4_COUNTER_TARGET_CONFIG_JSON="$FIX/counter/target-config.json"
export VNP4_REGISTER_SV="$FIX/register/vitis_net_p4_core_pkg.sv"
export VNP4_COUNTER_SV="$FIX/counter/vitis_net_p4_core_pkg.sv"
# 08-5o-2b: real KR260 hardware-built P4Info/TargetConfig for a globally
# (control-block-outside) scoped action, so globally_scoped_action_aligns_by_bare_name()
# is actually exercised by this standard regression, not silently skipped.
export VNP4_GLOBAL_ACTION_P4INFO_JSON="$FIX/global-action/p4fab.p4info.json"
export VNP4_GLOBAL_ACTION_TARGET_CONFIG_JSON="$FIX/global-action/target-config.json"
require_file "$VNP4_GLOBAL_ACTION_P4INFO_JSON"
require_file "$VNP4_GLOBAL_ACTION_TARGET_CONFIG_JSON"
# 08-5o-5a/08-5o-7: real KR260 hardware-built main.json/P4Info/TargetConfig
# for a table whose single key is declared with the VNP4 `field_mask`
# match_kind (driver FormatString "16b"); this fixture now lives under the
# shared ARTIFACT_ROOT (promoted in 08-5o-7), not a round-local sibling.
export VNP4_OPTIONAL_FIELDMASK_P4INFO_JSON="$FIX/optional-field-mask/p4fab.p4info.json"
export VNP4_OPTIONAL_FIELDMASK_TARGET_CONFIG_JSON="$FIX/optional-field-mask/target-config.json"
export VNP4_OPTIONAL_FIELDMASK_PROGRAM_JSON="$FIX/optional-field-mask/main.json"
require_file "$VNP4_OPTIONAL_FIELDMASK_P4INFO_JSON"
require_file "$VNP4_OPTIONAL_FIELDMASK_TARGET_CONFIG_JSON"
require_file "$VNP4_OPTIONAL_FIELDMASK_PROGRAM_JSON"
TEST_BINARY=
for candidate in "$TARGET"/aarch64-unknown-linux-gnu/debug/deps/vnp4rs-*; do
  [[ -x "$candidate" ]] || continue
  listing=$("$QEMU" -L "$SYSROOT" "$candidate" --list 2>&1 || true)
  if [[ "$listing" == *": test"* ]]; then TEST_BINARY=$candidate; break; fi
done
[[ -n "$TEST_BINARY" ]] || { echo 'ERROR: fixed build produced no Rust test binary' >&2; exit 6; }
cmp "$TEST_BINARY" "$BUILD_OUT/vnp4rs-test" || { echo 'ERROR: test binary differs from build_server.sh identity' >&2; exit 6; }
REG_CMD="$QEMU -L $SYSROOT $TEST_BINARY --test-threads=1"
echo "$REG_CMD" | tee -a "$COMMANDS"
"$QEMU" -L "$SYSROOT" "$TEST_BINARY" --test-threads=1 2>&1 | tee "$OUTPUT_DIR/qemu-regression.log"
grep -Eq 'test result: ok\. 125 passed; 0 failed' "$OUTPUT_DIR/qemu-regression.log" || { echo 'ERROR: expected 125/125 PASS signature not found' >&2; exit 7; }

echo '[5/5] save fixed input and output hashes'
cp "$SERVER_BINARY" "$OUTPUT_DIR/vnp4rs"
cp "$TEST_BINARY" "$OUTPUT_DIR/vnp4rs-test"
find "$ARTIFACT_ROOT/fixtures" "$GEN" -type f -print0 | sort -z | xargs -0 sha256sum >"$OUTPUT_DIR/input-SHA256SUMS"
sha256sum "$OUTPUT_DIR"/source.identity "$OUTPUT_DIR"/vnp4rs "$OUTPUT_DIR"/vnp4rs-test "$OUTPUT_DIR"/r5-target-config.generated.json >"$OUTPUT_DIR/output-SHA256SUMS"
printf 'SERVER_BINARY=%s\nSERVER_BINARY_SHA256=%s\nTEST_BINARY=%s\nTEST_BINARY_SHA256=%s\nGENERATED_TARGET_CONFIG_SHA256=%s\nDRIVER_ROOT=%s\nDRIVER_LIB_A_SHA256=%s\nRESULT=125/125 PASS\n' \
  "$OUTPUT_DIR/vnp4rs" "$(sha256sum "$OUTPUT_DIR/vnp4rs" | awk '{print $1}')" "$OUTPUT_DIR/vnp4rs-test" "$(sha256sum "$OUTPUT_DIR/vnp4rs-test" | awk '{print $1}')" "$(sha256sum "$OUTPUT_DIR/r5-target-config.generated.json" | awk '{print $1}')" \
  "$DRIVER_ROOT" "$(sha256sum "$DRIVER_ROOT/lib/libvitisnetp4drv.a" | awk '{print $1}')" > "$OUTPUT_DIR/RESULT.txt"
sha256sum "$OUTPUT_DIR"/RESULT.txt "$OUTPUT_DIR"/commands.log "$OUTPUT_DIR"/qemu-regression.log "$OUTPUT_DIR"/server-build.log "$OUTPUT_DIR"/standard-regression.log "$OUTPUT_DIR"/targetconfig-generation.log "$OUTPUT_DIR"/source.identity "$OUTPUT_DIR"/r5-target-config.generated.json "$OUTPUT_DIR"/vnp4rs "$OUTPUT_DIR"/vnp4rs-test > "$OUTPUT_DIR/SHA256SUMS"
echo 'STANDARD_SERVER_REGRESSION_PASS 125/125'
