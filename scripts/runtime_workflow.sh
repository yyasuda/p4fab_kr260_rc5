#!/usr/bin/env bash
# make runtime-build / make runtime-install.
#
#   runtime_workflow.sh build     Stage A, P4Runtime Server, TargetConfig, Stage B, final check.  Never contacts a KR260.
#   runtime_workflow.sh install   gives the finished set to install_p4runtime.sh.  Never builds anything.
#
# Settings come from the Makefile as environment variables (config/local.mk).
#
# Everything is below $RUNTIME_ROOT (default <BUILD_DIR>/runtime-build):
#   work-<A>/       one directory per Stage A input; the stages run here
#   complete-<F>/   a finished set; created by one rename after every check has passed
# <A> and <F> are SHA-256 values of the contents of the input files and of the settings, never of time
# stamps.  Another input therefore means another directory, and nothing finished is overwritten.
# A stage counts as done only if its .pass file names the same input, including what the stages before it
# produced, and every recorded file still has the recorded SHA-256.  Anything else is moved aside (*.old-<time>) and the stage runs again.
set -euo pipefail

mode=${1:-}; [[ $# == 1 && $mode =~ ^(build|install)$ ]] || { echo "usage: $0 build|install" >&2; exit 2; }
TAG=P4FAB_RUNTIME_${mode^^}
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
stage=settings
die() { echo "$*" >&2; exit 2; }
report() {
  local rc=$? p4; ((rc)) || return 0
  # Vivado prints a long Tcl trace after the messages of the P4 compiler, so show them again, unchanged, at the end.
  if [[ -n ${log:-} && -f $log ]]; then p4=$(tr -d '\r' < "$log" | awk '/P4 COMPILER ERROR/{p=1} /^$/{p=0} p') || p4=
    [[ -z $p4 ]] || printf '\n---- P4 compiler (repeated from above) ----\n%s\n\n' "$p4" >&2; fi
  echo "${TAG}_FAIL stage=$stage rc=$rc${log:+ log=$log}" >&2
}
trap report EXIT; trap 'exit 130' INT; trap 'exit 143' TERM
# A parent make would pass its own options and jobserver to the builds; hidden Tcl overrides are not part of the input.
unset MAKEFLAGS MFLAGS MAKELEVEL GNUMAKEFLAGS ${!P4FAB_J10B_@} ${!STAGE1G4_@}

: "${RUNTIME_ROOT:?run this through make runtime-$mode}" "${VIVADO_SETTINGS:?}" "${GENERATION:?}" "${FIT_CONFIGURATION:?}" "${PACKAGE_REVISION:?}" "${SERVER_CONFIG:?}"
CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-} BUILD_MAKE=${BUILD_MAKE:-make} BOOTGEN=${BOOTGEN:-bootgen}
[[ ${P4FAB_SOURCE_DATE_EPOCH:-} =~ ^[0-9]*$ ]] || die "P4FAB_SOURCE_DATE_EPOCH must be seconds since 1970, digits only: '$P4FAB_SOURCE_DATE_EPOCH'"
[[ -f $SERVER_CONFIG ]] || die "SERVER_CONFIG not found: $SERVER_CONFIG"

sha() { sha256sum "$1" | cut -d' ' -f1; }
field() { sed -n "s/^$2=//p" "$1" | head -1; }

# ---- input identities ------------------------------------------------------
# Every setting of the Makefile that can change a result is part of the stage that uses it.  Left out on purpose: JOBS;
# SERVER_UPSTREAM and SERVER_FETCH (only the way to a source fixed by commit ID and Cargo.lock); everything about the KR260.
# The two commit IDs and the date are only recorded in the package.  By default they say which commit was built, and a
# later commit with the same inputs (documents) keeps the finished set.  A value that somebody gives must be used.
given() { [[ -n ${!1:-} ]] || grep -qsE "^[^#]*\b$1\b" "$root/config/local.mk"; }   # command line, environment or local.mk
files() { (cd "$root" && find "$@" \( -name .git -o -name __pycache__ \) -prune -o \( -type f -o -type l \) ! -name '*.md' ! -name '*.pyc' -print0 | LC_ALL=C sort -z | xargs -0 sha256sum); }
identities() {  # writes all inputs to file $1 and sets id_a id_s id_t id_b id_f
  local out=$1
  {
    echo "[A] Stage A"; echo "VIVADO_SETTINGS=$VIVADO_SETTINGS"; echo "CROSS_COMPILE=$CROSS_COMPILE"; echo "GENERATION=$GENERATION"
    files Makefile config/default.mk config/platform.mk config/platform-compatibility.env constraints linux-platform p4 rtl tcl tools third_party/verilog-ethernet/rtl
    (cd "$root" && find scripts -maxdepth 1 -type f ! -name 'install_*' ! -name 'test_*' ! -name 'package_*' ! -name 'runtime_workflow.sh' ! -name 'check_p4runtime_connection.py' ! -name 'stage_b_freshness.sh' -print0 | LC_ALL=C sort -z | xargs -0 sha256sum)
  } > "$out"; id_a=$(sha "$out")
  { echo "[S] P4Runtime Server"; echo "RUST_ENV=${RUST_ENV:-}"; echo "RUSTUP_TOOLCHAIN=${RUSTUP_TOOLCHAIN:-}"
    files p4runtime/server/patches p4runtime/server/PATCHES.sha256 p4runtime/server/prepare_source.sh p4runtime/scripts/build_server.sh; } >> "$out"; id_s=$(sha "$out")
  { echo "[T] TargetConfig"; echo "QEMU_AARCH64=${QEMU_AARCH64:-}"; echo "AARCH64_SYSROOT=${AARCH64_SYSROOT:-}"
    files p4runtime/scripts/generate_target_config.sh p4runtime/scripts/check_target_config.py; } >> "$out"; id_t=$(sha "$out")
  { echo "[B] Stage B"; echo "PACKAGE_REVISION=$PACKAGE_REVISION"; echo "FIT_CONFIGURATION=$FIT_CONFIGURATION"; echo "BOOTGEN=$BOOTGEN"
    if given P4FAB_SOURCE_COMMIT; then echo "P4FAB_SOURCE_COMMIT=${SOURCE_COMMIT:-}"; fi
    if given P4FAB_VERILOG_ETHERNET_COMMIT; then echo "P4FAB_VERILOG_ETHERNET_COMMIT=${VERILOG_ETHERNET_COMMIT:-}"; fi
    [[ -z ${P4FAB_SOURCE_DATE_EPOCH:-} ]] || echo "P4FAB_SOURCE_DATE_EPOCH=$P4FAB_SOURCE_DATE_EPOCH"
    files runtime target/p4fab-load scripts/package_five_port_runtime.sh scripts/package_runtime.sh; } >> "$out"; id_b=$(sha "$out")
  { echo "[F] finished set"; echo "$(sha "$SERVER_CONFIG")  SERVER_CONFIG"; } >> "$out"; id_f=$(sha "$out")
}

# ---- one consistent set ----------------------------------------------------
same() { [[ -n $2 && $2 == "$3" ]] || { echo "MISMATCH $1: '$2' != '$3'" >&2; return 1; }; }
listed() { awk -v n="$2" '{sub(/^\.\//,"",$2)} $2==n{print $1}' "$1"; }
verify_set() {  # $1 = directory of a finished set.  Every file, and every link between the stages.
  local d=$1 p=$1/package m=$1/package/runtime-manifest id=$1/server/BUILD-IDENTITY.txt t=$1/targetconfig raw
  [[ -s $d/SHA256SUMS && -s $d/set.env ]] || { echo "incomplete set: $d" >&2; return 1; }
  (cd "$d" && sha256sum --check --strict --quiet SHA256SUMS) || return 1
  diff <(cd "$d" && find . ! -type d ! -path ./SHA256SUMS | LC_ALL=C sort) <(cut -c67- "$d/SHA256SUMS" | LC_ALL=C sort) >&2 || { echo "files were added or removed: $d" >&2; return 1; }
  (cd "$p" && sha256sum --check --strict --quiet SHA256SUMS) || return 1
  same "input of this set and current input" "$(sha "$d/inputs.txt")" "$id_f" &&
  same "set identity" "$(field "$d/set.env" set_input_identity)" "$id_f" &&
  same "P4 source" "$(sha "$d/main.p4")" "$(field "$m" p4_source_sha256)" &&
  same "P4 source of the input" "$(sha "$d/main.p4")" "$(listed "$d/inputs.txt" p4/main.p4)" &&
  same "P4 source in the package" "$(sha "$d/main.p4")" "$(sha "$p/main.p4")" &&
  same "driver .a: package and Server" "$(sha "$p/libvitisnetp4drv.a")" "$(field "$id" DRIVER_LIB_A_SHA256)" &&
  same "driver .a: package and manifest" "$(sha "$p/libvitisnetp4drv.a")" "$(field "$m" driver_library_sha256)" &&
  same "driver header" "$(sha "$p/vitis_net_p4_core_defs.h")" "$(field "$id" DRIVER_DEFS_H_SHA256)" &&
  same "driver file list" "$(sha "$d/server/driver-input.sha256")" "$(field "$id" DRIVER_FILE_LIST_SHA256)" &&
  same "driver .so: TargetConfig and Server" "$(listed "$t/inputs.sha256" libvitisnetp4drv.so)" "$(listed "$d/server/driver-input.sha256" lib/libvitisnetp4drv.so)" &&
  same "Server" "$(sha "$d/server/vnp4rs")" "$(field "$id" SERVER_BINARY_SHA256)" &&
  same "Server of the TargetConfig" "$(sha "$d/server/vnp4rs")" "$(listed "$t/inputs.sha256" vnp4rs)" &&
  same "TargetConfig" "$(sha "$t/target-config.json")" "$(sha "$p/target-config.json")" &&
  same "TargetConfig and manifest" "$(sha "$p/target-config.json")" "$(field "$m" target_config_sha256)" &&
  same "main.json" "$(listed "$t/inputs.sha256" main.json)" "$(field "$m" main_json_sha256)" &&
  same "bitstream" "$(sha "$p/p4fab_kr260.bit.bin")" "$(field "$m" bitstream_sha256)" &&
  same "package ID" "$(field "$d/set.env" package_id)" "$(field "$m" package_id)" || return 1
  raw=$p/p4fab.p4info.json; [[ ! -e $raw.as-compiled ]] || raw=$raw.as-compiled
  same "P4Info" "$(sha "$raw")" "$(listed "$t/inputs.sha256" p4fab.p4info.json)" &&
  same "P4Info and manifest" "$(sha "$p/p4fab.p4info.json")" "$(field "$m" p4info_sha256)"
}

mkdir -p "$RUNTIME_ROOT"; RUNTIME_ROOT=$(realpath "$RUNTIME_ROOT")
exec 9> "$RUNTIME_ROOT/lock"; flock -n 9 || die "another make runtime-build or runtime-install is running"
tmp=$(mktemp -d "$RUNTIME_ROOT/tmp.XXXXXX"); trap 'report; rm -rf -- "$tmp"' EXIT
stage=inputs; identities "$tmp/inputs.txt"
set_dir=$RUNTIME_ROOT/complete-${id_f:0:16}

# ---- install ---------------------------------------------------------------
if [[ $mode == install ]]; then
  stage=finished-set
  if [[ ! -d $set_dir ]]; then
    echo "No finished build for the current P4, sources and settings.  Nothing was sent." >&2
    last=$(ls -1dt "$RUNTIME_ROOT"/complete-*/inputs.txt 2>/dev/null | grep -v '\.old-' | head -1) || true
    [[ -z $last ]] || { echo "Changed since the last finished build:" >&2; { diff "$last" "$tmp/inputs.txt" || true; } | sed -nE 's/^[<>] ([0-9a-f]{64}  )?/  /p' | sort -u | head -20 >&2; }
    die "Run: make runtime-build"
  fi
  verify_set "$set_dir" || die "The finished build is damaged.  Nothing was sent.  Run: make runtime-build"
  stage=settings; missing=()
  for v in TARGET_HOST TARGET_USER MGMT_IFACE P4RUNTIME_PYTHON; do [[ -n ${!v:-} ]] || missing+=("$v"); done
  ((${#missing[@]} == 0)) || die "Set in config/local.mk (see config/local.mk.example): ${missing[*]}.  Nothing was sent."
  # Ask the KR260 first whether it already holds this package ID, and in which state.  The loader finds out only after
  # the Server stop and PREPARE.  The ID does not cover P4 comments, helpers or tools, so other files can have the same one.
  # The Server and its YAML are not asked for here: the loader compares them before it stops the Server.
  source "$root/scripts/install_runtime_host_common.sh"; runtime_mgmt_iface_validate "$MGMT_IFACE" || exit 2
  [[ $TARGET_HOST =~ ^[A-Za-z0-9._:-]+$ && $TARGET_USER =~ ^[a-z_][a-z0-9_-]*$ ]] || die "unsafe TARGET_HOST or TARGET_USER"
  id=$(field "$set_dir/set.env" package_id); [[ $id =~ ^[0-9a-f]{64}-r[0-9]+$ ]] || die "invalid package ID: $id"
  stage=same-id-check
  answer=$(ssh -- "$TARGET_USER@$TARGET_HOST" "bash -s -- $id $(sha "$set_dir/package/SHA256SUMS")" < "$root/scripts/install_release_preflight.sh" 9>&-) ||
    die "The KR260 could not be asked over SSH.  Nothing was sent or changed."
  answer=$(grep '^P4FAB_RELEASE_CHECK ' <<<"$answer") || answer=
  case $answer in
    "P4FAB_RELEASE_CHECK absent"|"P4FAB_RELEASE_CHECK same") echo "$answer";;
    "P4FAB_RELEASE_CHECK different") die "The KR260 already has other files under the package ID $id.  Nothing was sent or changed.
Set this in config/local.mk (replace the line if there is one):
    P4FAB_PACKAGE_REVISION ?= $((${id##*-r}+1))
Then run:  make runtime-build && make runtime-install     (only the packaging runs again)";;
    "P4FAB_RELEASE_CHECK "*) die "~/p4fab-runtime/releases/$id on the KR260 cannot be used: ${answer#* }.  Nothing was sent or changed.
See RUNTIME_BUILD_PROCEDURE.md (check before the transfer).";;
    *) die "The KR260 gave no clear answer about the package ID $id.  Nothing was sent or changed.";;
  esac
  echo "P4FAB_RUNTIME_INSTALL set=$set_dir package=$(field "$set_dir/set.env" package_id) target=$TARGET_USER@$TARGET_HOST"
  stage=install
  export TARGET_HOST TARGET_USER MGMT_IFACE P4RUNTIME_PYTHON; export TARGET_STAGE_DIR=${TARGET_STAGE_DIR:-/tmp/p4fab-runtime}
  "$root/scripts/install_p4runtime.sh" --package "$set_dir/package" --server "$set_dir/server/vnp4rs" \
    --server-sha256 "$(field "$set_dir/server/BUILD-IDENTITY.txt" SERVER_BINARY_SHA256)" \
    --server-config "$set_dir/server.yaml" --grpc-addr "${GRPC_ADDR:-$TARGET_HOST:50051}" 9>&- || {
      rc=$?; echo "The install failed and is not repeated.  Do not read the FPGA or send test traffic; see RUNTIME.md." >&2; exit $rc; }
  echo "P4FAB_RUNTIME_INSTALL_PASS package=$(field "$set_dir/set.env" package_id)"
  exit 0
fi

# ---- build -----------------------------------------------------------------
finish() {
  local o id c; id=$(field "$set_dir/set.env" package_id); c=$(field "$set_dir/set.env" source_commit)
  [[ $c == "${SOURCE_COMMIT:-}" ]] || echo "NOTE: built at commit $c, which the package records.  All build inputs are the same at ${SOURCE_COMMIT:-the current commit}."
  for o in "$RUNTIME_ROOT"/complete-*/; do   # the KR260 keeps one package and one Server YAML per package ID
    [[ $o != *.old-* && $(field "$o/set.env" package_id) == "$id" ]] || continue
    cmp -s "$o/package/SHA256SUMS" "$set_dir/package/SHA256SUMS" && cmp -s "$o/server.yaml" "$set_dir/server.yaml" || {
      echo "NOTE: $o has the same package ID with other files or another Server YAML.  A KR260 that already has that one refuses this one; build with a higher P4FAB_PACKAGE_REVISION."; break; }
  done
  echo "P4FAB_RUNTIME_BUILD_PASS reused=$1 package=$(field "$set_dir/set.env" package_id) p4_sha256=$(sha "$set_dir/main.p4") set=$set_dir"; exit 0
}
aside() { local to; to=$1.old-$(date +%Y%m%dT%H%M%S)-$$; mv -- "$1" "$to"; echo "moved aside: $to"; }
if [[ -d $set_dir ]]; then
  stage=finished-set; if verify_set "$set_dir"; then finish yes; fi
  echo "The finished set does not pass its check."; aside "$set_dir"
fi

work=$RUNTIME_ROOT/work-${id_a:0:16}; mkdir -p "$work/logs"
a=$work/stage-a five=$work/stage-a/five-port server=$work/server tc=$work/targetconfig package=$work/package

stage=settings   # the later stages need these; find out before Vivado runs
qemu=$(command -v -- "${QEMU_AARCH64:-qemu-aarch64}") || die "qemu-aarch64 not found (QEMU_AARCH64)"
sysroot=${AARCH64_SYSROOT:-/usr/aarch64-linux-gnu}; [[ -d $sysroot ]] || die "AArch64 sysroot not found (AARCH64_SYSROOT): $sysroot"
linker=$(command -v -- "${CROSS_COMPILE}gcc") || die "${CROSS_COMPILE}gcc not found"
server_args=(--driver-root "$a/software/driver" --output "$server" --linker "$linker")
[[ -z ${RUST_ENV:-} ]] || { [[ -r $RUST_ENV ]] || die "RUST_ENV not found: $RUST_ENV"; server_args+=(--rust-env "$RUST_ENV"); }
[[ -z ${SERVER_UPSTREAM:-} ]] || server_args+=(--upstream "$SERVER_UPSTREAM")
[[ ${SERVER_FETCH:-1} == 0 ]] || server_args+=(--fetch)
export RUSTUP_TOOLCHAIN=${RUSTUP_TOOLCHAIN:-1.90.0}
rust=$( [[ -z ${RUST_ENV:-} ]] || source "$RUST_ENV" >/dev/null; rustc --version && cargo --version) || die "Rust 1.90.0 not found (PATH or RUST_ENV)"
[[ $rust == "rustc 1.90.0 "* ]] || die "Rust 1.90.0 is required: $rust"
for t in protoc git jq python3; do command -v $t >/dev/null || die "$t not found"; done

unchanged() { identities "$tmp/now.txt"; cmp -s "$tmp/inputs.txt" "$tmp/now.txt" || { echo "The inputs changed during the build:" >&2; diff "$tmp/inputs.txt" "$tmp/now.txt" >&2 || true; return 1; }; }
previous=none
run() {  # run NAME INPUT-ID DIRECTORY PASS-LINE COMMAND...   uses: outputs (files below DIRECTORY that later stages need)
  local name=$1 id=$2 dir=$3 pass=$4 rec=$3.pass start=$SECONDS; shift 4; stage=$name
  id=$(echo "$id after $previous" | sha256sum | cut -d' ' -f1)   # also the contents that the stages before it produced
  if [[ -d $dir && -s $rec && $(sed -n 1p "$rec") == "input $id" ]] && (cd "$dir" && sed 1d "$rec" | sha256sum --check --strict --quiet); then
    echo "== $name: reused (input and outputs verified)"; previous=$(sha "$rec"); return 0
  fi
  rm -f -- "$rec"; [[ ! -e $dir ]] || aside "$dir"
  log=$work/logs/$name-$(date +%Y%m%dT%H%M%S).log
  echo "== $name: start, log=$log"
  "$@" 9>&- 2>&1 | tee "$log"                                # pipefail: the exit code of the command counts
  grep -q "^$pass" "$log" || { echo "$name ended without $pass" >&2; return 1; }
  unchanged
  { echo "input $id"; cd "$dir" && printf '%s\0' "${outputs[@]}" | xargs -0 -I{} find {} -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum; } > "$tmp/$name.pass"
  [[ $(wc -l < "$tmp/$name.pass") -gt ${#outputs[@]} ]] || { echo "$name: outputs are missing" >&2; return 1; }
  mv -- "$tmp/$name.pass" "$rec"; cd "$root"; previous=$(sha "$rec")
  echo "== $name: done in $((SECONDS-start)) s"; log=
}

ip=p4/vivado_project/ip/vitis_net_p4_core
outputs=(software p4/p4info p4/runtime-config.env p4/provenance.env p4/input-identity.env p4/generation-guard.txt "$ip/main.json" "$ip/vitis_net_p4_core.xci" "$ip/src/verilog/vitis_net_p4_core_pkg.sv" five-port/artifacts five-port/reports/statistics_rtl_identity.txt)
run stage-a "$id_a" "$a" RUNTIME_BUILD_INPUTS_PASS "$BUILD_MAKE" -C "$root" --no-print-directory \
  BUILD_DIR="$a" FIVE_PORT_BUILD_DIR="$five" FIVE_PORT_GENERATION="$GENERATION" VIVADO_SETTINGS="$VIVADO_SETTINGS" CROSS_COMPILE="$CROSS_COMPILE" BOOTGEN="$BOOTGEN" JOBS="${JOBS:-8}" \
  check-tools runtime-build-inputs

# The next stages sort file lists and record their SHA-256.  In the locale of the user the same files could give another
# list: a reused Server would not fit any more, or the same package would look different to the KR260.
export LC_ALL=C
outputs=(vnp4rs BUILD-IDENTITY.txt driver-input.sha256)
run server "$id_s" "$server" P4FAB_SERVER_BUILD_PASS "$root/p4runtime/scripts/build_server.sh" "${server_args[@]}"
rm -rf -- "$server/cargo-target"                             # about 1.3 GB of compiler files; not used again

outputs=(target-config.json inputs.sha256 vnp4rs libvitisnetp4drv.so)
run targetconfig "$id_t" "$tc" P4FAB_TARGETCONFIG_PASS "$root/p4runtime/scripts/generate_target_config.sh" \
  --build-dir "$a" --server "$server/vnp4rs" --server-identity "$server/BUILD-IDENTITY.txt" --qemu "$qemu" --sysroot "$sysroot" --output "$tc"

# The same script and values as the Stage B rule of the Makefile.  It is called directly, so that a newer time stamp can never start Vivado here.
stage_b() {
  P4FAB_GENERATION=$GENERATION P4FAB_FIT_CONFIGURATION=$FIT_CONFIGURATION P4FAB_TARGET_CONFIG=$tc/target-config.json P4FAB_PACKAGE_REVISION=$PACKAGE_REVISION \
  P4FAB_SOURCE_COMMIT=${SOURCE_COMMIT:?} P4FAB_VERILOG_ETHERNET_COMMIT=${VERILOG_ETHERNET_COMMIT:?} VIVADO_SETTINGS=$VIVADO_SETTINGS BOOTGEN=$BOOTGEN \
    "$root/scripts/package_five_port_runtime.sh" "$root" "$five" "$package" && "$root/scripts/verify_p4_provenance.sh" "$root" "$a"
}
outputs=(.)
run stage-b "$id_b" "$package" FIVE_PORT_RUNTIME_PACKAGE_PASS stage_b

stage=finished-set; new=$tmp/set; mkdir "$new" "$new/server" "$new/targetconfig"
cp -r -- "$package" "$new/package"; rm -f -- "$new/package/.complete"
cp -- "$server"/{vnp4rs,BUILD-IDENTITY.txt,driver-input.sha256,toolchain.txt,link-evidence.txt,SHA256SUMS} "$new/server/"; mv "$new/server/SHA256SUMS" "$new/server/SHA256SUMS.build"
cp -- "$tc"/{target-config.json,inputs.sha256,inputs.txt,summary.txt,p4info-check.log} "$new/targetconfig/"
cp -- "$root/p4/main.p4" "$new/main.p4"; cp -- "$SERVER_CONFIG" "$new/server.yaml"; cp -- "$tmp/inputs.txt" "$new/inputs.txt"
{ echo "format_version=1"; echo "set_input_identity=$id_f"; echo "stage_a_input_identity=$id_a"; echo "package_id=$(field "$package/runtime-manifest" package_id)"
  echo "p4_source_sha256=$(sha "$new/main.p4")"; echo "server_sha256=$(sha "$server/vnp4rs")"; echo "server_yaml_sha256=$(sha "$new/server.yaml")"; echo "source_commit=$(field "$package/runtime-manifest" source_commit)"
  echo "source_tree_modified=$([[ -z $(git -C "$root" status --porcelain 2>/dev/null) ]] && echo no || echo yes)"; echo "finished=$(date -u +%FT%TZ)"; } > "$new/set.env"
(cd "$new" && find . -type f ! -path ./SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > "$tmp/sums" && mv "$tmp/sums" SHA256SUMS)
verify_set "$new"; unchanged
mv -T -- "$new" "$set_dir"
finish no
