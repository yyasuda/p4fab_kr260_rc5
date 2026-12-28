#!/usr/bin/env bash
# Stage Aのmatching入力と、同じStage A driverでbuildしたServer（build_server.sh）から
# TargetConfigを生成する。x86_64 HostでAArch64 QEMU user modeを使用する。
# RUNTIME_BUILD_PROCEDURE.md「TargetConfig生成」の手順を1本化したもの。
#
# 生成前の確認（08-6-5a-1）:
#   - --serverのSHA-256がbuild_server.shのBUILD-IDENTITY.txt（SERVER_BINARY_SHA256）と一致すること
#   - そのServerのbuildに使ったdriver（DRIVER_FILE_LIST_SHA256／DRIVER_LIB_A_SHA256／
#     DRIVER_DEFS_H_SHA256）が、--build-dirのStage A driver（software/driver）と一致すること
# 生成後の確認:
#   - check_target_config.pyで、TargetConfigと同じStage AのP4Info（p4/p4info/p4fab.p4info.json）の
#     構造・内容の整合を確認する（P4 programに依存する固定件数は持たない）
# いずれかが不一致なら非0で終了し、target-config.jsonを残さない（不一致時はtarget-config.REJECTED.json）。
#
# 正式名の確定（08-6-5a-2）:
#   vnp4rsはcwdへ固定名target-config.jsonを書く。生成は出力directory内の作業用directory
#   generation/をcwdとして行い、QEMUの正常終了、JSON parse、P4Info整合確認がすべて
#   PASSした後にだけ、同一filesystem内のrenameで<output>/target-config.jsonを作る。
#   途中で失敗・異常終了した場合、生成途中のfileはtarget-config.REJECTED.jsonへ移し、
#   <output>/target-config.jsonは存在しない。
#   終了コード: 2=usage、3=出力既存、4=入力・identity不備、5=生成失敗（QEMU異常終了・timeout・
#   出力なし）、6=生成前の不一致、7=生成物の検証失敗（JSON不正、P4Info不整合）。
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: generate_target_config.sh --build-dir DIR --server BIN --server-identity FILE
                                 --output DIR --qemu PATH [--sysroot DIR]

  --build-dir DIR  Stage AのBUILD_DIR（既定のmake設定では <repo>/build）
  --server BIN     同じStage A driverでbuildしたAArch64 vnp4rs
  --server-identity FILE
                   そのServerのbuild_server.sh出力BUILD-IDENTITY.txt
  --output DIR     新規出力directory（既存なら停止）
  --qemu PATH      qemu-aarch64（user mode）
  --sysroot DIR    AArch64 sysroot（既定 /usr/aarch64-linux-gnu）
EOF
}
BUILD_DIR= SERVER= SERVER_IDENTITY= OUTPUT_DIR= QEMU= SYSROOT=/usr/aarch64-linux-gnu
while (($#)); do
  case "$1" in
    --build-dir) (($# >= 2)) || { usage; exit 2; }; BUILD_DIR=$2; shift 2 ;;
    --server) (($# >= 2)) || { usage; exit 2; }; SERVER=$2; shift 2 ;;
    --server-identity) (($# >= 2)) || { usage; exit 2; }; SERVER_IDENTITY=$2; shift 2 ;;
    --output) (($# >= 2)) || { usage; exit 2; }; OUTPUT_DIR=$2; shift 2 ;;
    --qemu) (($# >= 2)) || { usage; exit 2; }; QEMU=$2; shift 2 ;;
    --sysroot) (($# >= 2)) || { usage; exit 2; }; SYSROOT=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done
[[ -n "$BUILD_DIR" && -n "$SERVER" && -n "$SERVER_IDENTITY" && -n "$OUTPUT_DIR" && -n "$QEMU" ]] || { usage; exit 2; }
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CHECKER="$SCRIPT_DIR/check_target_config.py"
fail() { echo "ERROR: $*" >&2; exit 4; }
BUILD_DIR=$(realpath -e "$BUILD_DIR") || fail "build dir not found"
SERVER=$(realpath -e "$SERVER") || fail "server not found"
SERVER_IDENTITY=$(realpath -e "$SERVER_IDENTITY") || fail "server identity not found"
[[ -f "$CHECKER" ]] || fail "checker not found: $CHECKER"
[[ -x "$QEMU" ]] || fail "qemu-aarch64 not executable: $QEMU"
[[ -d "$SYSROOT" ]] || fail "sysroot not found: $SYSROOT"
SO="$BUILD_DIR/software/driver/lib/libvitisnetp4drv.so"
MAIN_JSON="$BUILD_DIR/p4/vivado_project/ip/vitis_net_p4_core/main.json"
PKG_SV="$BUILD_DIR/p4/vivado_project/ip/vitis_net_p4_core/src/verilog/vitis_net_p4_core_pkg.sv"
P4INFO="$BUILD_DIR/p4/p4info/p4fab.p4info.json"
DRIVER_DIR="$BUILD_DIR/software/driver"
for f in "$SO" "$MAIN_JSON" "$PKG_SV" "$P4INFO" "$DRIVER_DIR/lib/libvitisnetp4drv.a" \
         "$DRIVER_DIR/include/vitis_net_p4_core_defs.h"; do
  [[ -f "$f" ]] || fail "missing Stage A input: $f"
done

# 生成前の確認: Server binaryとbuild identity、identityのdriverとStage A driverの一致
ident() {
  local v
  v=$(grep -E "^$1=" "$SERVER_IDENTITY" | cut -d= -f2-) || true
  [[ $(grep -cE "^$1=" "$SERVER_IDENTITY") == 1 && -n "$v" ]] || fail "server identity: $1 missing or duplicated"
  printf '%s' "$v"
}
sha() { sha256sum "$1" | awk '{print $1}'; }
mismatch() { echo "P4FAB_TARGETCONFIG_FAIL $*" >&2; exit 6; }
id_server=$(ident SERVER_BINARY_SHA256)
id_lib=$(ident DRIVER_LIB_A_SHA256)
id_defs=$(ident DRIVER_DEFS_H_SHA256)
id_list=$(ident DRIVER_FILE_LIST_SHA256)
id_link=$(ident LINK)
act_server=$(sha "$SERVER")
act_lib=$(sha "$DRIVER_DIR/lib/libvitisnetp4drv.a")
act_defs=$(sha "$DRIVER_DIR/include/vitis_net_p4_core_defs.h")
act_list=$( (cd "$DRIVER_DIR" && find lib include -type f -print0 | sort -z | xargs -0 sha256sum) | sha256sum | awk '{print $1}')
[[ "$act_server" == "$id_server" ]] || mismatch "server sha256 $act_server != identity SERVER_BINARY_SHA256 $id_server"
[[ "$act_lib" == "$id_lib" ]] || mismatch "Stage A driver .a $act_lib != identity DRIVER_LIB_A_SHA256 $id_lib"
[[ "$act_defs" == "$id_defs" ]] || mismatch "Stage A defs.h $act_defs != identity DRIVER_DEFS_H_SHA256 $id_defs"
[[ "$act_list" == "$id_list" ]] || mismatch "Stage A driver file list $act_list != identity DRIVER_FILE_LIST_SHA256 $id_list"
[[ "$id_link" == static* ]] || mismatch "server identity LINK is not static: $id_link"
OUTPUT_DIR=$(realpath -m "$OUTPUT_DIR")
[[ ! -e "$OUTPUT_DIR" ]] || { echo "ERROR: output already exists: $OUTPUT_DIR" >&2; exit 3; }
mkdir "$OUTPUT_DIR"
cp "$SO" "$MAIN_JSON" "$PKG_SV" "$P4INFO" "$OUTPUT_DIR/"
cp "$SERVER" "$OUTPUT_DIR/vnp4rs"
cp "$SERVER_IDENTITY" "$OUTPUT_DIR/server-BUILD-IDENTITY.txt"
cd "$OUTPUT_DIR"
mkdir generation
GEN_FILE="$OUTPUT_DIR/generation/target-config.json"
FINAL_FILE="$OUTPUT_DIR/target-config.json"
REJECTED_FILE="$OUTPUT_DIR/target-config.REJECTED.json"
accepted=0
# どの経路で終了しても、未確定の生成物を正式名で残さない
finish() {
  local rc=$?
  if (( ! accepted )); then
    [[ -e "$GEN_FILE" ]] && mv -f "$GEN_FILE" "$REJECTED_FILE"
    [[ ! -e "$FINAL_FILE" ]] || { echo "P4FAB_TARGETCONFIG_FAIL internal: unaccepted $FINAL_FILE exists" >&2; rc=7; }
    (( rc != 0 )) || rc=7
  fi
  exit "$rc"
}
trap finish EXIT
reject() { local rc=$1; shift; echo "P4FAB_TARGETCONFIG_FAIL $*" >&2; exit "$rc"; }
{
  echo "BUILD_DIR=$BUILD_DIR"
  echo "SERVER_INPUT=$SERVER"
  echo "SERVER_IDENTITY=$SERVER_IDENTITY"
  echo "SERVER_SHA256_CHECK=match $act_server"
  echo "DRIVER_FILE_LIST_SHA256_CHECK=match $act_list"
  echo "QEMU=$QEMU"
  echo "QEMU_VERSION=$("$QEMU" --version | head -1)"
  echo "SYSROOT=$SYSROOT"
} >inputs.txt
sha256sum vnp4rs libvitisnetp4drv.so main.json vitis_net_p4_core_pkg.sv p4fab.p4info.json server-BUILD-IDENTITY.txt | tee inputs.sha256
cmd=("$QEMU" -L "$SYSROOT" ../vnp4rs generate-target-config ../libvitisnetp4drv.so ../main.json vitis_net_p4_core
     --register-metadata ../vitis_net_p4_core_pkg.sv --counter-metadata ../vitis_net_p4_core_pkg.sv)
{ echo "# cwd: $OUTPUT_DIR/generation"; printf '%q ' "${cmd[@]}"; echo; } >command.txt
gen_rc=0
(cd generation && timeout 120 "${cmd[@]}") >generation.log 2>&1 || gen_rc=$?
echo "GENERATION_EXIT=$gen_rc" >>generation.log
if (( gen_rc != 0 )); then
  cat generation.log >&2
  reject 5 "generate-target-config exited with $gen_rc (QEMU/vnp4rs abnormal exit or timeout)"
fi
[[ -f "$GEN_FILE" ]] || reject 5 "generate-target-config produced no target-config.json"
# 生成物の検証: JSON parse（重複keyを含む）とStage A P4Infoとの整合
if ! python3 -I - "$GEN_FILE" <<'PY' >summary.txt 2>&1
import json, sys
def nodup(pairs):
    d = {}
    for k, v in pairs:
        if k in d:
            raise ValueError(f"duplicate JSON object key: {k!r}")
        d[k] = v
    return d
d = json.load(open(sys.argv[1], encoding="utf-8"), object_pairs_hook=nodup)
tables = d.get("TableList", [])
if isinstance(tables, dict): tables = list(tables.values())
regs = d.get("RegisterList", [])
ctrs = d.get("CounterList", [])
print("TABLES", len(tables), "REGISTERS", len(regs), "COUNTERS", len(ctrs))
for t in tables:
    c = t.get("Config", {})
    al = c.get("ActionList", {})
    al = al.values() if isinstance(al, dict) else al
    acts = {a.get("NameString"): a.get("DriverIndex") for a in al}
    print("TABLE", t.get("Name"), "ID", t.get("ID"), "Mode", c.get("Mode"), "KeySizeBits", c.get("KeySizeBits"),
          "DefaultActionID", t.get("DefaultActionID"), "Actions", acts)
PY
then
  cat summary.txt >&2
  reject 7 "generated TargetConfig is not valid JSON (see $OUTPUT_DIR/summary.txt)"
fi
cat summary.txt
check_rc=0
python3 -I "$CHECKER" --target-config "$GEN_FILE" --p4info p4fab.p4info.json >p4info-check.log 2>&1 || check_rc=$?
cat p4info-check.log
(( check_rc == 0 )) || reject 7 "TargetConfig/P4Info mismatch (checker rc=$check_rc, see $OUTPUT_DIR/p4info-check.log)"
# すべてPASSした後にだけ正式名を確定する（同一filesystem内のrename）
gen_sha=$(sha "$GEN_FILE")
mv -n "$GEN_FILE" "$FINAL_FILE"
[[ -f "$FINAL_FILE" && ! -e "$GEN_FILE" && $(sha "$FINAL_FILE") == "$gen_sha" ]] || reject 7 "failed to finalize target-config.json"
accepted=1
rmdir generation 2>/dev/null || true
sha256sum target-config.json | tee target-config.sha256
echo "P4FAB_TARGETCONFIG_PASS $OUTPUT_DIR/target-config.json"
