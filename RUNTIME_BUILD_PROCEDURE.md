# Runtime標準手順（RC5.3、非DFX）

P4 sourceからKR260へのinstallまでの標準手順である。順序は次のとおり。

1. Stage A: P4/VNP4、bitstream/XSA、matching driverを生成する
2. Server: Stage Aのdriverで、P4Runtime Serverをbuildする
3. TargetConfig: 2のServerで生成する
4. Stage B: runtime packageを生成する
5. KR260へ標準installする（`RUNTIME.md`）。先に1段階目のLinux platformを導入しておく（`docs/linux-platform.md`）

1〜4はx86_64 Linux Host上で実行し、実機は使わない。
各段の出力先は既存成果物と重ならない新規pathとし、既存のvalidated packageを上書きしない。

GenerationはLinux DT/FITとPLの整合性契約である。P4を変更しただけ、またはbitstreamを識別したいだけの理由では変更しない。
値は`0x085E0001`（`linux-platform/manifests/hardware-abi.env`）である。
個々のbitstreamとpackageは、SHA-256とcanonical package IDで識別する。

## 必要なHost環境

| 用途 | 要件 |
|---|---|
| Stage A/B | Vivado 2026.1、VNP4 2.5とlicense、`bootgen`、AArch64 GNU cross toolchain（`config/local.mk`） |
| Server build | Rust 1.90.0（`rustup target add aarch64-unknown-linux-gnu`）、`aarch64-linux-gnu-gcc`、`git`、libclang（bindgen）、`protoc` |
| TargetConfig生成 | AArch64 QEMU user mode（`qemu-aarch64`）、AArch64 sysroot（既定 `/usr/aarch64-linux-gnu`） |
| install | `ssh`/`scp`、公式p4runtime-shell 0.0.6の隔離venv（`p4runtime/client/README.md`） |

開発環境での実績は次のとおり（固定要件ではない）:
- Ubuntu 22.04
- libclang 14.0.0
- protoc 3.12.4
- GCC 11.4.0（AArch64 cross）
- QEMU 8.1.0（Vitis 2024.2同梱）

## Stage A：matching入力の生成

```bash
VIVADO_SETTINGS=/path/to/Vivado/2026.1/settings64.sh \
make check-tools runtime-build-inputs          # RUNTIME_BUILD_INPUTS_PASS
```

Stage AではTargetConfigを要求しない。次のものを生成する。
- P4/VNP4
- bitstream/XSA
- matching driver（`.a`/`.so`）
- P4Info、`main.json`、generated headers
- table/statistics tools
- hardware ABI関連ファイル

後段で使うStage A生成物は次のとおり（`BUILD_DIR`の既定は`<repo>/build`）。

```text
<BUILD_DIR>/software/driver/{lib,include}/                       # Server build（静的link）
<BUILD_DIR>/software/driver/lib/libvitisnetp4drv.so              # TargetConfig生成
<BUILD_DIR>/p4/vivado_project/ip/vitis_net_p4_core/main.json
<BUILD_DIR>/p4/vivado_project/ip/vitis_net_p4_core/src/verilog/vitis_net_p4_core_pkg.sv
```

VNP4をHardware Evaluation licenseで生成した場合、Vivadoが48時間の制限を警告する（`KNOWN_LIMITATIONS.md`）。

## Server build：Stage Aのdriverを使う

```bash
p4runtime/scripts/build_server.sh \
  --driver-root "$BUILD_DIR/software/driver" \
  --output /path/to/new/server-build \
  [--rust-env /path/to/rust-env.sh] [--fetch]
# P4FAB_SERVER_BUILD_PASS server=<output>/vnp4rs sha256=<...>
```

- upstream `e26eb33…`をcloneし、patch 0001〜0028（`p4runtime/server/PATCHES.sha256`）を適用する。
- Cargo.toml、Cargo.lock、build.rsが変わっていないことを確認する。
- 上のStage A driverを静的linkし、`--locked --offline`でAArch64 debug buildする。
- 初回は`--fetch`を付けて、`Cargo.lock`の依存（crates.ioとgit依存の`p4runtime`）を`CARGO_HOME`へ取得する。network accessが必要。2回目以降はofflineでbuildできる。
- 出力の`BUILD-IDENTITY.txt`、`link-evidence.txt`、`driver-input.sha256`、`SHA256SUMS`で、source、driver、link、binaryを識別する。

Server binaryのSHA-256は、build directoryのpathによって変わる。debug infoと一部の文字列に、絶対pathが埋め込まれるためである。同じsourceとdriverからbuildしても、検証済みServerと同じSHAになるとは限らない。build pathだけを変えて比較した結果は次のとおり:
- work pathを正規化すると、文字列とsymbol表は一致した（確認済み）。
- section sizeの差は、path長に由来すると考えられる`.rodata`とdebug sectionだけだった。
- ここからSHAの差はbuild pathに由来すると推論しているが、binary全体の同等性を証明したものではない。

Serverは、そのbuildで使ったStage A生成系列とmatchingなServerとして扱う。

`p4runtime/scripts/run_server_qemu_regression.sh`は開発者向けの125件回帰で、非配布の固定fixtureを必要とする。利用者のbuildには不要である（`p4runtime/docs/baseline/BUILD_REPRODUCTION.md`）。

## TargetConfig生成：AArch64 QEMU

```bash
p4runtime/scripts/generate_target_config.sh \
  --build-dir "$BUILD_DIR" \
  --server /path/to/new/server-build/vnp4rs \
  --server-identity /path/to/new/server-build/BUILD-IDENTITY.txt \
  --qemu /path/to/qemu-aarch64 \
  --output /path/to/new/targetconfig
# P4FAB_TARGETCONFIG_PASS <output>/target-config.json
```

生成の前に、scriptは次を確認する。不一致なら生成しない（終了コード6）。
- `--server`のSHA-256が、`build_server.sh`の`BUILD-IDENTITY.txt`の`SERVER_BINARY_SHA256`と一致すること。
- `BUILD-IDENTITY.txt`のdriver（`DRIVER_LIB_A_SHA256`、`DRIVER_DEFS_H_SHA256`、`DRIVER_FILE_LIST_SHA256`）が、`--build-dir`の`software/driver`と一致すること。別のdriverでbuildしたServerは、このStage Aには使えない。
- `LINK`がstaticであること。

scriptは、`.so`、`main.json`、SV package、P4Info、Serverを新規directoryへcopyし、その中の作業用directory `generation/`をcwdとして次を実行する（`vnp4rs`はcwdへ固定名`target-config.json`を書くため）。

```bash
cd <output>/generation
qemu-aarch64 -L <sysroot> ../vnp4rs generate-target-config ../libvitisnetp4drv.so ../main.json vitis_net_p4_core \
  --register-metadata ../vitis_net_p4_core_pkg.sv --counter-metadata ../vitis_net_p4_core_pkg.sv
```

正式名`<output>/target-config.json`は、QEMUの正常終了、JSON parse、P4Info照合がすべてPASSした後に、`generation/target-config.json`のrenameでだけ作られる。途中で失敗した場合は、生成途中のfileを`target-config.REJECTED.json`へ移し、`target-config.json`は存在しない。

生成の後に、scriptは`p4runtime/scripts/check_target_config.py`で、TargetConfigと同じStage AのP4Info（`$BUILD_DIR/p4/p4info/p4fab.p4info.json`）を照合する（結果は`p4info-check.log`）。P4 programごとの固定件数ではなく、P4Infoとの対応を確認する。
- `TableListSize`、`RegisterListSize`、`CounterListSize`と各Listの実件数。
- Table名の集合。P4InfoにTableがあるのに`TableList`が空なら不一致。
- 各Tableのmatch field（名前、bit幅、match種別）、action名の集合、`DefaultActionID`がActionListにあること。
- `DriverIndex`：全actionに必須で、0から連番、重複なし。DriverIndexの無い旧形式（patch 0018以前）は、`check_target_config.py --allow-legacy-driverindex`を指定したときだけWARNとして扱う。このoptionは過去資料の調査専用で、本scriptは指定しない。
- 重複要素がないこと：Table名・ID、match field名・ID、action名・ID、Register名、Counter名、GlobalActionsのID・名前、P4Info側のtable名、match field、actionRefs、register名、counter名。JSONの重複key（`json.load`は黙って後勝ちにする）も拒否する。
- Register名・Counter名の集合と要素数。

table、register、counterがどれもないP4では、件数はすべて0になり、P4Infoには`typeInfo`も入らない。これは正しい出力なので、P4Infoを書き換えない。Serverはpatch 0028からこのP4Infoを受け付ける。

終了コード（`target-config.json`はいずれの失敗でも残らない）:

| 終了コード | 意味 |
|---|---|
| 0 | PASS。`target-config.json`を確定した |
| 2 | 引数不足 |
| 3 | 出力directoryが既存 |
| 4 | 入力の欠落、identityの項目欠落・重複 |
| 5 | 生成失敗：QEMU/vnp4rsの異常終了、timeout（120秒）、出力なし |
| 6 | 生成前の不一致（Server SHA、driver、LINK） |
| 7 | 生成物の検証失敗：JSONとして不正（重複keyを含む）、またはP4Infoとの不整合 |

終了コード5と7では、生成物がある場合は`target-config.REJECTED.json`として残る。このときはStage Bへ進まない。PASS時に`summary.txt`で件数とDriverIndexを確認できる。RC5 production `main.p4`の値は次のとおり:
- Table 1、Register 4、Counter 3
- `forward` 0、`drop` 1、`default_to_j10b` 2、DefaultActionID 7

Register/Counterを含まないP4でも、同じ2つのオプションを指定する。
- 現行parserは、定義が0件で、SV本文に`RegisterListSize  : 0`または`CounterListSize   : 0`があるとき、空リストを返す（空白も含めた文字列一致）。
- 定義が検出されず、この条件も満たさない場合はエラーになる。
- 生成に失敗したら、Stage Bへ進まない。

TargetConfigのbyte列は、同じServerと同じ入力でも実行ごとに変わり得る。
- `ActionList`内のkeyの順序が実行ごとに異なった。
- 比較するときは、key順をそろえる。

TargetConfigのSHAはpackage IDの入力になる。同じく入力になる`main.json`は、`main.p4`の絶対pathを含むため、build directoryによってSHAが変わる。そのため、同じsourceから生成しても、package IDがrelease文書の値と一致するとは限らない。

## Stage B：runtime package生成

REVISIONには今回のpackage revisionを指定する（最初は10）。Stage Aで明示した`BUILD_DIR`、`FIVE_PORT_BUILD_DIR`、`FIVE_PORT_GENERATION`等のmake引数は、Stage Bにも同じ値を渡す。

```bash
P4FAB_TARGET_CONFIG=/path/to/new/targetconfig/target-config.json \
P4FAB_PACKAGE_REVISION="$REVISION" \
VIVADO_SETTINGS=/path/to/Vivado/2026.1/settings64.sh \
make runtime                                   # FIVE_PORT_RUNTIME_PACKAGE_PASS
```

次を確認する。
- `FIVE_PORT_RUNTIME_PACKAGE_PASS`
- TargetConfigが同梱されていること
- manifestのSHAと`SHA256SUMS`
- P4InfoとTargetConfig
- 1 MiB ABIとgeneration
- canonical package identity

package IDは5つの入力（bitstream、P4Info、`main.json`、TargetConfig、hardware ABI）だけで決まる。同じ入力から作り直すと、helperなどが変わっていてもIDは同じになり、旧packageが入っているKR260では`p4fab-load`が拒否する。この場合は、`P4FAB_PACKAGE_REVISION=11`のようにrevisionを上げて作り直す。

RC5.2以降のrevisionは10から始める（既定値10。10未満ではpackageを作れない）。RC5・RC5.1は1を使っており、FPGAの入力が同じでもIDが重ならないようにするためである。

packageは`<BUILD_DIR>/five-port/runtime/release`に出力される。次のbuildで上書きされないよう、別の場所へcopyして保全する。
Stage BのPASSは、packageの生成と整合性の判定である。driver初期化や実機機能のPASSではない。

## Linux platform

runtime packageはLinux platformの生成に使わない（RC5.1までは入力にしていた）。1段階目のrepositoryだけで作る。KR260が合うplatformで動いているかは、標準installが確認する（`docs/linux-platform.md`）。

## KR260 install

Stage Bのpackage、TargetConfig生成に使ったServer、Server YAMLを、`scripts/install_p4runtime.sh`で新規stageへ転送する。KR260上で標準loader（`target/install_runtime_remote.sh`）が実行される。
- Server YAMLの雛形: `p4runtime/server/config/server-rc5-nondfx.yaml.example`
- 手順、環境変数、確認項目: `RUNTIME.md`「標準install」
- KR260側のUSB管理interface名を`MGMT_IFACE`で指定する（必須、既定値なし。`RUNTIME.md`「USB管理interfaceの指定」）

旧版の本書にあった手作業の転送手順（`scp`でYAMLを一時stageへ置き、`targetConfig`/`p4Info`にその一時stageを指定する方法）は、現行のinstallerとloaderでは拒否される。YAMLに`/tmp`を含めると拒否されるためである。使用しないこと。

## KR260 fallback（TargetConfig）

QEMU方式を使えない場合に限り、matching入力一式（`.so`、`main.json`、`vitis_net_p4_core_pkg.sv`、matching AArch64 `vnp4rs`）をKR260上の新規directoryへ一時転送し、次を実行する。

```bash
./vnp4rs generate-target-config ./libvitisnetp4drv.so ./main.json vitis_net_p4_core \
  --register-metadata ./vitis_net_p4_core_pkg.sv \
  --counter-metadata ./vitis_net_p4_core_pkg.sv
```

生成したJSONをHostへ回収し、`RegisterListSize`/`CounterListSize`とP4Infoの件数を確認してから、Stage Bを実行する。

実績記録のcommand、SHA、logは、省略・書き換えをせずに保存する。生成だけの工程では、次のものを変更しない:
- 正式repository
- validated package
- current symlink
- KR260のFPGA/GEM状態

実機へのinstallは、明示的に許可された別工程として実施する。
