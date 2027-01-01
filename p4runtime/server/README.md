# Server

P4FabはVNP4 2.5対応P4Runtime Serverをsource-firstで取得し、固定patch seriesを適用する。
Server binaryや上流source snapshotは本repositoryへ収録しない。

## Upstream source patches

初期移植は`iHalt10/vnp4_runtime_server` commit
`e26eb33ad186cd580a5004e09b87d06f26ceb7c8`を基準とする。`patches/`には、このcommitへ
順番に適用するP4Fab/VNP4 2.5互換差分だけを保存する。上流source一式やCargo dependencyを
このdirectoryへ複製せず、適用したcommit、patch、build inputのidentityをbuild manifestへ
記録する。

## Upstream source preparation

Network fresh cloneの場合:

```bash
mkdir -p /path/to/work
./p4runtime/server/prepare_source.sh \
  --destination /path/to/work/vnp4_runtime_server \
  --identity-output /path/to/work/server-source.identity
```

Offline mirrorや既存local Git repositoryを使う場合は`--source /path/to/mirror`を指定する。
Scriptはdestinationの上書きを拒否し、次をfail-fastで検査する。

- upstream URLとcommit `e26eb33ad186cd580a5004e09b87d06f26ceb7c8`
- `PATCHES.sha256`と0001〜0028の順次適用（例: 0017 P4宣言順key packing、0018 table-local action ordinal、0019以降 Register/Counter・Optional P4Info、0020〜0027 非Exact table（Ternary/LPM/Range/Optional、STCAM priority幅、normalize強化）、0028 `typeInfo`の省略）
- patched indexの`git diff --check`
- `Cargo.toml`、`Cargo.lock`、`build.rs`がupstreamから不変
- patched Git tree identity

生成されたidentity fileはbuild manifestへ保存する。

## Build（標準）

source準備、Stage A driverの配置、AArch64 cross-build、link証跡とidentityの記録は、次の1本で行う。

```bash
p4runtime/scripts/build_server.sh --driver-root "$BUILD_DIR/software/driver" \
  --output /path/to/new/server-build [--rust-env FILE] [--fetch]
```

- `--driver-root`には、自身のStage Aで生成したmatching driverを指定する。
- 利用者向けbuildに、非配布の固定baseline driverや回帰fixtureは必要ない。
- 初回の依存取得（`--fetch`）とoffline buildの条件は、`../docs/baseline/BUILD_REPRODUCTION.md` §1に記載している。
- 開発者向けの125件回帰（`../scripts/run_server_qemu_regression.sh`）は同書§2。

## Server configuration

非DFXの雛形は`config/server-rc5-nondfx.yaml.example`である。内容は次のとおり:
- MMIO `0xA0000000`/`1048576`
- `cpuPort: eth2`
- `targetConfig`/`p4Info`は標準loaderが書き換える

`config/server-p4fab-rm-a.yaml.example`（MMIO 8192）はRC4 DFX用であり、RC5には使わない。

## Fixed pipeline RPC contract

Serverが扱うPipelineは起動時にロードした一つに固定する。
`SetForwardingPipelineConfig`はActionにかかわらず`UNIMPLEMENTED`を返し、Pipeline、DFX、
resetにはアクセスしない。`GetForwardingPipelineConfig`は要求されたresponse typeに従って
ロード済みP4Infoを返す。設定されていないCookieは返さず、TargetConfig JSONを
`p4_device_config`として流用しない。RMを変更する場合はServerを停止し、既存DFX workflowで
切り替えた後、matching configurationで再起動する。

## Exact table write contract

（本節と次節はRC4 DFX RM-Aで確立した契約の記録である。RC5の非DFX production `main.p4`では`forwarding` table（Exact、BCAM）に同じ契約が適用され、CRUDを実機確認した。非Exact tableの範囲は`../../P4FAB_SPEC.md` §8。）

RC4 RM-Aの`ThreeWayRouteProcessing.l2_fwd`（TinyBCAM）では、Exact keyに対する
`INSERT`、`MODIFY`、`DELETE`をサポートする。Server内HashMapをP4Runtime `Read`の正本とし、
VNP4 Driverの操作が成功した後だけHashMapを変更する。duplicate key、missing key、schema/width
不一致、table capacityは、それぞれ対応するgRPC statusとして返す。Hardware CAM readback、
複数updateのrollback、別processによる変更との同期は行わない。

## Exact table read contract

`ReadRequest`の`TableEntry` filterはServer内HashMapに対して評価する。非ゼロの有効なtable IDと
空matchはそのtableの全通常entryを、完全なExact keyは一致するentryだけを返す。存在しないkeyは
正常な空結果となる。table ID `0`は全管理tableのwildcardであり、他のfilterとは併用できない。
未知table、field ID、重複field、match type、width、および未対応filterを黙って無視せず、
対応するgRPC errorを返す。default entryとHardware CAM readbackはこの実装範囲に含めない。

## Portable runtime configuration

（本節の`render_server_config.sh --rm`はRC4 DFX RM向けである。RC5の非DFX標準installでは、Hostで作成したServer YAMLを`scripts/install_p4runtime.sh`へ渡し、loaderが`targetConfig`/`p4Info`をinstall先のpackageへ書き換える。手順は`../../RUNTIME.md`「標準install」。MMIO sizeはRC5の1 MiB aperture（`1048576`）である。）

配布templateは`config/server-p4fab-rm-a.yaml.example`である。Templateを直接Serverへ渡さず、
matching source-first runtime packageから設定を生成する。

```bash
mkdir -p /path/to/runtime-config
./scripts/p4runtime/render_server_config.sh \
  --rm rm-a \
  --runtime-root /path/to/source-first-package \
  --address 127.0.0.1 \
  --output /path/to/runtime-config/server-rm-a.yaml
```

RM-Bでは`--rm rm-b`を指定する。Runtime rootには選択RMの`target-config.json`と
`p4info/p4fab.p4info.json`が必要で、欠落、未知RM、未解決placeholder、既存output上書きは拒否する。
既定bind addressはloopbackである。Remote clientを許可する場合だけ、利用者が管理networkに限定した
addressを明示する。

Validated hardware contractはdevice ID 1、TCP 50051、`/dev/mem`、MMIO
`0xA0000000/8192`（RC4 DFX。RC5非DFXは`0xA0000000/1048576`）、CPU port `eth2`である。PipelineはVNP4 2.5の`main_control`であり、
YAMLへProgram JSON pathを追加するschemaではない。
