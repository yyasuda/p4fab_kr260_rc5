#!/usr/bin/env bash
# P4Runtime Server（vnp4rs）の利用者向け標準build。
#
#   固定upstream（prepare_source.sh）へpatch 0001〜（PATCHES.sha256）を適用し、
#   Stage Aで生成したmatching VNP4 driverを静的linkして、AArch64向けに
#   cross-buildする（Rust 1.90.0、Cargo.lock固定、--locked --offline）。
#
# 実機、Vivado、既存成果物にはアクセス・変更しない。出力directoryは新規でなければならない。
# 詳細は p4runtime/server/README.md と p4runtime/docs/baseline/BUILD_REPRODUCTION.md。
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
SERVER_DIR="$REPO/p4runtime/server"
REQUIRED_RUST_VERSION=1.90.0
RUST_TARGET=aarch64-unknown-linux-gnu

usage() {
  cat >&2 <<'EOF'
usage: build_server.sh --driver-root DIR --output DIR
                       [--upstream URL_OR_LOCAL_REPOSITORY] [--rust-env FILE]
                       [--linker PATH] [--fetch]

  --driver-root DIR  Stage Aのmatching driver（通常 <BUILD_DIR>/software/driver）。
                     lib/libvitisnetp4drv.a と include/vitis_net_p4_core_defs.h を含むこと。
  --output DIR       新規出力directory（既存なら停止）。
  --upstream SRC     upstream repository（既定はprepare_source.shの公式URL）。
                     commitはprepare_source.shで固定され、変更できない。
  --rust-env FILE    cargo/rustcを使う前にsourceするfile（任意。site-localのRust環境用）。
  --linker PATH      AArch64 linker（既定 PATH上の aarch64-linux-gnu-gcc）。
  --fetch            build前に `cargo fetch --locked` を実行し、Cargo.lockの依存を
                     取得する（network accessが必要。初回のみ）。省略時は取得済みの
                     CARGO_HOMEだけを使うoffline buildとする。
EOF
}

DRIVER_ROOT_IN= OUTPUT_DIR= UPSTREAM= RUST_ENV= LINKER= FETCH=0
while (($#)); do
  case "$1" in
    --driver-root) (($# >= 2)) || { usage; exit 2; }; DRIVER_ROOT_IN=$2; shift 2 ;;
    --output) (($# >= 2)) || { usage; exit 2; }; OUTPUT_DIR=$2; shift 2 ;;
    --upstream) (($# >= 2)) || { usage; exit 2; }; UPSTREAM=$2; shift 2 ;;
    --rust-env) (($# >= 2)) || { usage; exit 2; }; RUST_ENV=$2; shift 2 ;;
    --linker) (($# >= 2)) || { usage; exit 2; }; LINKER=$2; shift 2 ;;
    --fetch) FETCH=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done
[[ -n "$DRIVER_ROOT_IN" && -n "$OUTPUT_DIR" ]] || { usage; exit 2; }

fail() { echo "ERROR: $*" >&2; exit "${FAIL_CODE:-4}"; }
DRIVER_ROOT_IN=$(realpath -e "$DRIVER_ROOT_IN") || fail "driver root not found"
for f in lib/libvitisnetp4drv.a include/vitis_net_p4_core_defs.h; do
  [[ -f "$DRIVER_ROOT_IN/$f" ]] || fail "driver root lacks $f: $DRIVER_ROOT_IN"
done
OUTPUT_DIR=$(realpath -m "$OUTPUT_DIR")
[[ ! -e "$OUTPUT_DIR" ]] || { echo "ERROR: output already exists: $OUTPUT_DIR" >&2; exit 3; }
[[ -d "$(dirname "$OUTPUT_DIR")" ]] || fail "output parent missing: $(dirname "$OUTPUT_DIR")"
if [[ -n "$RUST_ENV" ]]; then
  RUST_ENV=$(realpath -e "$RUST_ENV") || fail "rust env file not found"
fi
mkdir "$OUTPUT_DIR"
exec > >(tee "$OUTPUT_DIR/build-server.log") 2>&1

SOURCE="$OUTPUT_DIR/server-source"
CARGO_TARGET="$OUTPUT_DIR/cargo-target"
COMMANDS="$OUTPUT_DIR/commands.log"
: >"$COMMANDS"
run() { printf '%q ' "$@" >>"$COMMANDS"; echo >>"$COMMANDS"; "$@"; }

echo "[1/6] tools"
if [[ -n "$RUST_ENV" ]]; then
  echo "source $RUST_ENV" >>"$COMMANDS"
  # shellcheck disable=SC1090
  source "$RUST_ENV"
fi
command -v cargo >/dev/null || fail "cargo not found (use --rust-env or PATH)"
command -v rustc >/dev/null || fail "rustc not found"
[[ -n "$LINKER" ]] || LINKER=$(command -v aarch64-linux-gnu-gcc || true)
[[ -n "$LINKER" && -x "$LINKER" ]] || fail "AArch64 linker not found (aarch64-linux-gnu-gcc or --linker)"
rust_version=$(rustc --version | awk '{print $2}')
[[ "$rust_version" == "$REQUIRED_RUST_VERSION" ]] || fail "rustc $rust_version found; $REQUIRED_RUST_VERSION is required"
if command -v rustup >/dev/null; then
  rustup target list --installed | grep -qx "$RUST_TARGET" || fail "Rust target $RUST_TARGET is not installed"
fi
{
  echo "REPOSITORY=$REPO"
  echo "REPOSITORY_COMMIT=$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo unknown)"
  if [[ -n "$(git -C "$REPO" status --porcelain 2>/dev/null)" ]]; then echo "REPOSITORY_DIRTY=yes"; else echo "REPOSITORY_DIRTY=no"; fi
  echo "CARGO=$(cargo --version)"
  echo "RUSTC=$(rustc --version)"
  rustc -vV | sed 's/^/RUSTC_VV: /'
  echo "LINKER=$LINKER"
  echo "LINKER_VERSION=$("$LINKER" --version | head -1)"
  echo "CARGO_HOME=${CARGO_HOME:-$HOME/.cargo}"
} | tee "$OUTPUT_DIR/toolchain.txt"

echo "[2/6] prepare patched source"
prep=("$SERVER_DIR/prepare_source.sh" --destination "$SOURCE" --identity-output "$OUTPUT_DIR/source.identity")
[[ -z "$UPSTREAM" ]] || prep+=(--source "$UPSTREAM")
run "${prep[@]}"

echo "[3/6] stage matching driver (static link)"
(cd "$DRIVER_ROOT_IN" && find lib include -type f -print0 | sort -z | xargs -0 sha256sum) >"$OUTPUT_DIR/driver-input.sha256"
mkdir -p "$SOURCE/driver/include" "$SOURCE/driver/lib"
cp -a "$DRIVER_ROOT_IN/include/." "$SOURCE/driver/include/"
cp -a "$DRIVER_ROOT_IN/lib/." "$SOURCE/driver/lib/"
(cd "$SOURCE/driver" && find lib include -type f -print0 | sort -z | xargs -0 sha256sum) >"$OUTPUT_DIR/driver-in-source.sha256"
cmp "$OUTPUT_DIR/driver-input.sha256" "$OUTPUT_DIR/driver-in-source.sha256"
echo "DRIVER_ROOT_INPUT=$DRIVER_ROOT_IN"

echo "[4/6] AArch64 cross-build"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="$LINKER"
export CARGO_TARGET_DIR="$CARGO_TARGET"
# build.rs defaults: DRIVER_ROOT=driver（上で配置したcopy）、LINK_TYPE=static
unset DRIVER_ROOT LINK_TYPE || true
cd "$SOURCE"
if ((FETCH)); then
  run cargo fetch --locked --target "$RUST_TARGET"
fi
run cargo test --target "$RUST_TARGET" --locked --offline --no-run >"$OUTPUT_DIR/cargo-test-no-run.log" 2>&1 \
  || { tail -30 "$OUTPUT_DIR/cargo-test-no-run.log" >&2; FAIL_CODE=5 fail "cargo test --no-run failed (offline: run once with --fetch)"; }
run cargo build --target "$RUST_TARGET" --locked --offline >"$OUTPUT_DIR/cargo-build.log" 2>&1 \
  || { tail -30 "$OUTPUT_DIR/cargo-build.log" >&2; FAIL_CODE=5 fail "cargo build failed"; }
SERVER_BINARY="$CARGO_TARGET/$RUST_TARGET/debug/vnp4rs"
[[ -f "$SERVER_BINARY" ]] || FAIL_CODE=5 fail "server binary missing"
TEST_BINARY=$(sed -n 's/^ *Executable unittests src\/lib\.rs (\(.*\))$/\1/p' "$OUTPUT_DIR/cargo-test-no-run.log")
[[ -n "$TEST_BINARY" && -f "$TEST_BINARY" ]] || FAIL_CODE=5 fail "lib.rs unit-test binary not identified"

echo "[5/6] link evidence and driver recheck"
# build scriptの出力fileから直接取得する（cargoの表示はbuild scriptがFreshだと出ないため）。
shopt -s nullglob
outs=("$CARGO_TARGET/$RUST_TARGET"/debug/build/vnp4rs-*/output)
shopt -u nullglob
((${#outs[@]} >= 1)) || FAIL_CODE=6 fail "no vnp4rs build-script output"
: >"$OUTPUT_DIR/link-evidence.txt"
for o in "${outs[@]}"; do
  echo "# ${o#"$CARGO_TARGET/"}" >>"$OUTPUT_DIR/link-evidence.txt"
  { grep -E '^cargo:rustc-link-(lib|search)=' "$o" || true; } >>"$OUTPUT_DIR/link-evidence.txt"
  grep -qx 'cargo:rustc-link-lib=static=vitisnetp4drv' "$o" || FAIL_CODE=6 fail "not statically linked: $o"
done
cat "$OUTPUT_DIR/link-evidence.txt"
(cd "$SOURCE/driver" && find lib include -type f -print0 | sort -z | xargs -0 sha256sum) >"$OUTPUT_DIR/driver-in-source.after-build.sha256"
cmp "$OUTPUT_DIR/driver-input.sha256" "$OUTPUT_DIR/driver-in-source.after-build.sha256"

echo "[6/6] identity"
cp "$SERVER_BINARY" "$OUTPUT_DIR/vnp4rs"
cp "$TEST_BINARY" "$OUTPUT_DIR/vnp4rs-test"
file "$OUTPUT_DIR/vnp4rs" "$OUTPUT_DIR/vnp4rs-test" | tee "$OUTPUT_DIR/file.txt"
sha() { sha256sum "$1" | awk '{print $1}'; }
{
  cat "$OUTPUT_DIR/source.identity"
  echo "DRIVER_LIB_A_SHA256=$(sha "$DRIVER_ROOT_IN/lib/libvitisnetp4drv.a")"
  echo "DRIVER_DEFS_H_SHA256=$(sha "$DRIVER_ROOT_IN/include/vitis_net_p4_core_defs.h")"
  echo "DRIVER_FILE_LIST_SHA256=$(sha "$OUTPUT_DIR/driver-input.sha256")"
  echo "LINK=static (cargo:rustc-link-lib=static=vitisnetp4drv)"
  echo "RUST_TARGET=$RUST_TARGET"
  echo "PROFILE=debug"
  echo "SERVER_BINARY_SHA256=$(sha "$OUTPUT_DIR/vnp4rs")"
  echo "TEST_BINARY_SOURCE=$TEST_BINARY"
  echo "TEST_BINARY_SHA256=$(sha "$OUTPUT_DIR/vnp4rs-test")"
} | tee "$OUTPUT_DIR/BUILD-IDENTITY.txt"
(cd "$OUTPUT_DIR" && sha256sum BUILD-IDENTITY.txt source.identity toolchain.txt driver-input.sha256 link-evidence.txt \
  commands.log cargo-test-no-run.log cargo-build.log vnp4rs vnp4rs-test >SHA256SUMS)
echo "P4FAB_SERVER_BUILD_PASS server=$OUTPUT_DIR/vnp4rs sha256=$(sha "$OUTPUT_DIR/vnp4rs")"
