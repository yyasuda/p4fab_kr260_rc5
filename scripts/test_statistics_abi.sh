#!/usr/bin/env bash
# A p4fab-stats and a bitstream of different statistics ABIs must never end up in one package.  Host only.
# usage: test_statistics_abi.sh PROJECT_ROOT [RUNTIME_PACKAGE]   RUNTIME_PACKAGE: optional package of the previous ABI (five-port-v1)
set -euo pipefail
root=$(realpath "$1"); old=${2:-}; w=$(mktemp -d /tmp/p4fab-statistics-abi.XXXXXX); trap 'rm -rf -- "$w"' EXIT; n=0
abi=$root/scripts/verify_statistics_abi.sh; pkg=$root/scripts/verify_runtime_statistics.sh; rtl=$root/scripts/statistics_rtl_identity.sh
fail() { echo "STATISTICS_ABI_TEST_FAIL $*" >&2; exit 1; }
ok() { local name=$1; shift; "$@" > "$w/log" 2>&1 || { cat "$w/log" >&2; fail "rejected: $name"; }; n=$((n+1)); echo "ACCEPT $name"; }
no() { local name=$1 why=$2; shift 2; ! "$@" > "$w/log" 2>&1 || fail "accepted: $name"; grep -Fq -- "$why" "$w/log" || { cat "$w/log" >&2; fail "other reason: $name"; }; n=$((n+1)); echo "REJECT $name"; }
make -s -C "$root/tools/statistics_runtime" CROSS_COMPILE= OUTPUT_DIR="$w/tool" HOST_OUTPUT_DIR="$w/host" STATS_PHYS_BASE=0xA0100000 STATS_APERTURE=0x1000 > "$w/make.log" 2>&1 || { cat "$w/make.log"; fail "build"; }
s=$w/tool/p4fab-stats e=$w/tool/statistics-abi.env

ok "tool and descriptor of this source" "$abi" "$s" "$e" "$w/report"
sed 's/five-port-v2/five-port-v1/' "$e" > "$w/e"; no "descriptor five-port-v1" "mismatch: statistics_abi_version" "$abi" "$s" "$w/e" "$w/report"
sed 's/^statistics_counter_count=22/statistics_counter_count=21/' "$e" > "$w/e"; no "21 counters" "mismatch: statistics_counter_count" "$abi" "$s" "$w/e" "$w/report"
sed '/^statistics_recirc_drop/d' "$e" > "$w/e"; no "no recirc_drop_packets offset" "mismatch: statistics_recirc_drop_packets_offset" "$abi" "$s" "$w/e" "$w/report"
cp "$s" "$w/other"; echo >> "$w/other"; no "another executable" "SHA-256 mismatch" "$abi" "$w/other" "$e" "$w/report"

p=$w/package; mkdir "$p"; cp "$s" "$e" "$p/"
{ grep -E '^statistics_(abi_version|port_count|counter_count|recirc_drop_packets_offset|source_identity|executable_sha256)=' "$e"; echo "statistics_abi_descriptor_sha256=$(sha256sum < "$e" | cut -d' ' -f1)"
  printf '%s\n' endpoint_count=5 statistics_slot_j10b=0 statistics_slot_j10a=1 statistics_slot_cpu_gem2=2 statistics_slot_j10c=3 statistics_slot_j10d=4; } > "$w/manifest"
seal() { (cd "$p" && sha256sum p4fab-stats statistics-abi.env runtime-manifest > SHA256SUMS); }
cp "$w/manifest" "$p/runtime-manifest"; seal; ok "package" "$pkg" "$p" "$w/report"
sed 's/five-port-v2/five-port-v1/' "$w/manifest" > "$p/runtime-manifest"; seal; no "manifest five-port-v1" "metadata mismatch: statistics_abi_version" "$pkg" "$p" "$w/report"
sed '/^statistics_recirc_drop/d' "$w/manifest" > "$p/runtime-manifest"; seal; no "manifest without the new offset" "missing or duplicate runtime key: statistics_recirc_drop" "$pkg" "$p" "$w/report"
[[ -z $old ]] || no "package of the previous ABI" "mismatch: statistics_abi_version" "$pkg" "$old" "$w/report"

mkdir "$w/src"; cp -a "$root/rtl" "$w/src/"; echo bit > "$w/bit"; r=$w/record
"$rtl" sources "$w/src" "$r"; "$rtl" bitstream "$w/src" "$w/bit" "$r"; ok "bitstream of this RTL" "$rtl" verify "$w/src" "$w/bit" "$r"
echo other > "$w/bit2"; no "another bitstream" "was not built from" "$rtl" verify "$w/src" "$w/bit2" "$r"
echo "// changed" >> "$w/src/rtl/p4fab_statistics_axil.sv"; no "statistics RTL changed after the build" "was not built from" "$rtl" verify "$w/src" "$w/bit" "$r"
"$rtl" sources "$w/src" "$r"; echo "// changed" >> "$w/src/rtl/p4fab_live_counters.sv"; no "statistics RTL changed during the build" "changed during the build" "$rtl" bitstream "$w/src" "$w/bit" "$r"
no "build without a record (an older build tree)" "no record" "$rtl" verify "$w/src" "$w/bit" "$w/none"
grep -Fq 'statistics_rtl_identity.sh" verify "$project_root" "$bit"' "$root/scripts/package_five_port_runtime.sh" || fail "the packager does not check the bitstream"
echo "STATISTICS_ABI_TEST_PASS cases=$n"
