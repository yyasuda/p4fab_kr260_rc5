# 5ポートP4Fab build手順（RC5.5、非DFX）

## Baseline

正式なsource baselineはこのtree、generationは`0x085E0001`、hardware ABIは`p4fab-kr260-five-port-mask9-nondfx-1mib-v1`である。検証済みの識別値は、FPGAが[docs/validation/rc5.3/](docs/validation/rc5.3/README.md)、P4Runtime Serverが[docs/validation/rc5.4/](docs/validation/rc5.4/README.md)、RC5.5のbuildとinstallの検証が[docs/validation/rc5.5/](docs/validation/rc5.5/README.md)にある。
Generation IDはLinux runtimeとPL control ABIの互換性確認用に手動指定する。P4 source固有IDではなく、異なるP4 sourceへ同じ値を再利用しないことはrelease運用上の責任である。

## 必要環境

- AMD Vivado 2026.1
- Vitis Networking P4 2.5と有効なlicense
- AArch64 GNU/Linux cross toolchain
- Rust 1.90.0（target `aarch64-unknown-linux-gnu`）、libclang、`protoc`、`git`（P4Runtime Server build）
- AArch64 QEMU user modeとAArch64 sysroot（TargetConfig生成）
- GNU Make、Bash、`rg`、`jq`、Python 3
- `third_party/verilog-ethernet` commit `77320a9471d19c7dd383914bc049e02d9f4f1ffb`

site-local pathは`config/local.mk`へ置き、sourceへ埋め込まない。

## Entry point（標準経路）

通常は`make runtime-build`だけでよい（[RUNTIME_BUILD_PROCEDURE.md](RUNTIME_BUILD_PROCEDURE.md)「標準の操作」）。中では次の4段を実行している。1段ずつ実行することもできる。

```bash
cp config/local.mk.example config/local.mk
$EDITOR config/local.mk
# Stage A: P4/VNP4、generated driver、bitstream/XSA（sandbox外でVivado）
make check-tools runtime-build-inputs            # RUNTIME_BUILD_INPUTS_PASS
# P4Runtime Server: 固定upstream + patch 0001〜0028、Stage A driverを静的link
p4runtime/scripts/build_server.sh --driver-root build/software/driver \
  --output /path/to/server-build [--fetch]                     # P4FAB_SERVER_BUILD_PASS
# TargetConfig: 上記ServerをAArch64 QEMUで実行
p4runtime/scripts/generate_target_config.sh --build-dir build \
  --server /path/to/server-build/vnp4rs \
  --server-identity /path/to/server-build/BUILD-IDENTITY.txt \
  --qemu /path/to/qemu-aarch64 \
  --output /path/to/targetconfig                               # P4FAB_TARGETCONFIG_PASS
# Stage B: runtime package
P4FAB_TARGET_CONFIG=/path/to/targetconfig/target-config.json make runtime   # FIVE_PORT_RUNTIME_PACKAGE_PASS
```

generation `0x085E0001`とFIT configuration `conf-1`はsource側の既定値である（`runtime-manifest`で確認する）。
`p4runtime/scripts/run_server_qemu_regression.sh`は開発者向けの125件回帰（非配布の固定fixtureを使用）であり、利用者のbuildには不要である。詳細は`RUNTIME_BUILD_PROCEDURE.md`。

通常は`make`だけで同じ5ポートruntime graphを実行する。`make install`は生成済みruntimeを対象KR260へ導入するが、Linux kernel/FITはbuild・installしない。Linux platformは[docs/linux-platform.md](docs/linux-platform.md)の独立工程で扱う。

source-firstで提供する。VNP4 XCI/HDL/netlist、generated driver/header/library、P4Info、BIT/bit.bin、XSA、runtime packageを配布repositoryまたはGitHub Releaseから取得する標準経路は設けない。これらはこのentry pointから利用者自身が生成する。

Linux platformとの互換性は、次の3か所で検査する。どれかが合わなければ、buildは止まる。

1. build開始前（`make check-platform`）: `config/platform-compatibility.env`のSHA-256と、descriptor、CSR配置表、CSR address、generation、kernel名。1段階目のrepositoryがあれば、`scripts/check_platform_compatibility.sh <repository>`で正本とも比較できる。1段階目がなくてもbuildできる。
2. package作成時: 生成したXSAとRTLのCSR配置（`scripts/verify_fpga_abi.py`）。
3. package作成時: 完成したmanifestのABI（`scripts/verify_platform_contract.py build`）。

Vivadoは`scripts/run_vivado.sh`が`VIVADO_SETTINGS`をsourceしたsandbox外環境で実行する。最終targetはP4 compile、generated driver/table tools、5-port synthesis/implementation、timing/CDC/DRC guard、debug core（ILA/VIO/dbg_hub）不在guard、BIT/XSA、runtime packageを一つのdependency graphで生成する。

標準`make`と`make runtime`はこの5ポートgraphを使用する。旧3ポートruntimeは含まない。

P4変更後のStage A、QEMUによるTargetConfig生成、Stage B、およびKR260へのmatching
runtime転送・P4Runtime Shell接続は、[RUNTIME_BUILD_PROCEDURE.md](RUNTIME_BUILD_PROCEDURE.md)
の標準手順に従う。実機へはStage Bで生成したpackageを新規隔離stageへ一式転送し、
既存stageやcurrent symlinkを再利用しない。

## P4とmemory policy

入力は`p4/main.p4`、`tcl/generate_p4_ip.tcl`、`tcl/vnp4_table_ram_style_policy.tcl`、platform/compiler設定である。

- TinyBCAM/TinyTCAM: 既存register実装を維持
- BCAM/STCAM/TCAM/DCAM: URAM
- Extern Table: 対象外
- unknown mode: build停止

P4の生成後、`scripts/check_p4_generation.sh`が生成結果を検査する。P4 metadataの外部幅が106 bitで、P4Fabが使う5 fieldがRTLの期待する位置にあることも確かめる（`scripts/check_p4_metadata_layout.py`）。どれか1つでも合わなければbuildは止まり、`generation-guard.txt`は作られない。RC5.2までは、この検査が失敗してもbuildが止まらなかった。

生成XCI、`main.json`、P4Info、runtime configはGNU Make grouped targetとして同じP4生成recipeから作る。`provenance.env`のinput/compile/output hashをhardware buildとpackage時に再検証し、過去XCIへのfallbackを認めない。

## Incremental contract

- `main.p4`の内容変更: P4生成からhardware/runtimeまで再生成
- RAM Style policy変更: 同じ全経路を再生成
- mtimeを保存した内容変更: `p4_input_identity.sh`が検出
- no-op: content identity/provenance確認以外の不要なVivado生成を行わない
- `make runtime`に、完成済みのpackageと違う`P4FAB_TARGET_CONFIG`または`P4FAB_PACKAGE_REVISION`を指定: Stage Bをやり直す（`scripts/stage_b_freshness.sh`）
- output混在: `verify_p4_provenance.sh`または単一XCI guardで停止
- statistics source変更: 5ポートtoolと`statistics-abi.env`を同じsource identityから再生成
- statistics ABI不一致: package生成前のsemantic guardで停止
- bitstreamが、このsourceの統計RTLから作られていない: package生成前に停止（`scripts/statistics_rtl_identity.sh`）。RC5.2までのbuild treeは使えないので、新しいdirectoryでStage Aから作る

Generation IDは手動指定を維持する。P4 identityから自動生成するstamp/guardは実装していない。

高コストbuildを開始せず依存関係を確認する場合は`make -n runtime`と`make five-port-dependency-test`を使用する。`make statistics-tools`はAArch64 toolとABI metadataを生成し、`make host-stats-test`は5ポート・22-counter ABIをhost nativeで検証する。

## Signoff

release候補はWNS/WHS 0以上、TNS/THS 0、blocking DRC 0、routing error 0、lifecycle CDC guard PASS、dual GEM XPM/BRAM mapping、J10A/B RX IDELAY 900 psを満たすこと。`runtime-manifest`、P4 provenance、`SHA256SUMS`をpackageとともに保全する。Reset-capable DFX static/RM-A/RM-Bのsource-first buildは[DFX_DEVELOPMENT.md](DFX_DEVELOPMENT.md)を正本とする。
