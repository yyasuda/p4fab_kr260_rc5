# Runtime標準手順（RC5.4、非DFX）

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

## 標準の操作：`make runtime-build`と`make runtime-install`

通常はこの2つだけを使う。この後の節は、1段ずつ実行するときの手順と、各段の詳細である。

```bash
cp config/local.mk.example config/local.mk     # 最初の1回。自分の環境に合わせて編集する
cp my_program.p4 p4/main.p4
make runtime-build                             # P4FAB_RUNTIME_BUILD_PASS
make runtime-install                           # P4FAB_RUNTIME_INSTALL_PASS
```

`make runtime-build`は、Stage A、Server build、TargetConfig生成、Stage Bを、この順に実行する。各段は下記の節と同じscriptで行う。最後に、P4、driver、P4Info、`main.json`、bitstream、TargetConfig、Server、packageが同じbuildのものであることをSHA-256で照合し、すべて合ったときだけ`P4FAB_RUNTIME_BUILD_PASS`を表示する。KR260へは接続しない。途中で失敗すれば`P4FAB_RUNTIME_BUILD_FAIL stage=<段> log=<log>`を表示し、後の段へは進まない。

P4に誤りがあれば、P4 compilerの診断がそのまま端末に出る。Vivadoの長い表示に埋もれないように、最後の行の直前にもう一度表示する。直して`make runtime-build`を再実行する。

```text
---- P4 compiler (repeated from above) ----
ERROR: [xilinx.com:ip:vitis_net_p4:2.5-0] vitis_net_p4_core: P4 COMPILER ERROR: 
<repository>/p4/main.p4(56):syntax error, unexpected }, expecting ;
        }
        ^
[--Werror=overlimit] error: 1 errors encountered, aborting compilation

P4FAB_RUNTIME_BUILD_FAIL stage=stage-a rc=2 log=<log>
```

`make runtime-install`は、完成品を`scripts/install_p4runtime.sh`（`RUNTIME.md`「標準install」）へ渡す。buildはしない。今のP4、source、設定に対応する完成品がない場合と、完成品が壊れている場合は、KR260へ何も送らずに止まる。次に、同じpackage IDのreleaseがKR260にあるかを、SSHで読むだけの確認で調べ、問題があれば転送前に止まる（下記「転送前の確認」）。失敗しても、自動ではやり直さない。**実行のたびにFPGAをloadし直す。** 同じ完成品は、再buildせずに何度でもinstallできる（評価licenseの48時間制限で止まった後や、再起動の後など）。

### 設定

`config/local.mk`に書く。項目と説明は`config/local.mk.example`にある。優先順位は、makeの引数、環境変数、`config/local.mk`、既定値の順である（`local.mk`では`?=`で書く。`=`で書くと、環境変数より優先される）。passwordやtokenは書かない。

Server buildは、固定したupstream sourceと、`Cargo.lock`にあるcrateをnetworkから取得する。networkを使わない場合は、`SERVER_UPSTREAM`にupstreamのlocal cloneを指定し、`SERVER_FETCH ?= 0`とする（crateが取得済みであること）。

### 出力と再利用

出力先は`RUNTIME_ROOT`（既定`<BUILD_DIR>/runtime-build`）である。

| Directory | 内容 |
|---|---|
| `work-<id>/` | 各段の作業場所とlog。Stage Aの入力ごとに1つ |
| `complete-<id>/` | 完成品。`package/`、`server/`、`targetconfig/`、`server.yaml`、`main.p4`、`inputs.txt`（全入力のSHA-256）、`set.env`、`SHA256SUMS` |

`<id>`は、入力fileの内容と設定のSHA-256から決まる。fileの時刻は使わない。

| 変更したもの | やり直す段 |
|---|---|
| なし、fileの時刻だけ、文書（`*.md`） | なし。完成品を照合して終わる |
| P4、RTL、Tcl、XDC、submodule、table/statistics tool、`VIVADO_SETTINGS`、`CROSS_COMPILE`、generation | Stage Aから |
| Server patch、`build_server.sh`、`RUST_ENV`、`RUSTUP_TOOLCHAIN` | Serverから |
| TargetConfigの生成・照合script、`QEMU_AARCH64`、`AARCH64_SYSROOT` | TargetConfigから |
| `runtime/`、package作成script、`P4FAB_PACKAGE_REVISION`、`BOOTGEN`、`FIVE_PORT_FIT_CONFIGURATION` | Stage Bだけ |
| `P4FAB_SOURCE_COMMIT`、`P4FAB_VERILOG_ETHERNET_COMMIT`、`P4FAB_SOURCE_DATE_EPOCH`を自分で指定（引数、環境変数、`config/local.mk`のどれでも） | Stage Bだけ |
| `SERVER_CONFIG`の内容 | なし。新しい完成品だけを作る |
| `SERVER_UPSTREAM`、`SERVER_FETCH`、`JOBS`、KR260の設定 | なし |

- P4を元に戻すと、前の完成品がそのまま使われる。
- 完成品は上書きされない。壊れた完成品と、途中で止まった段の出力は、`*.old-<時刻>`へ名前を変えて残し、作り直す。不要になったら手で消す。
- 完成品ができた後は、対応する`work-<id>/`を消してもよい（1つで数百MB）。
- makeの引数や環境変数で設定を変えてbuildしたときは、`make runtime-install`にも同じ値を渡す。`config/local.mk`に書けば、両方に効く。
- `SERVER_UPSTREAM`と`SERVER_FETCH`は、取得の方法だけを変える。Server sourceは固定のcommit ID、crateは`Cargo.lock`のchecksumで確認するので、どこから取得しても内容は同じである。
- packageの`source_commit`は、buildしたときのcommitである。その後に文書だけをcommitしても、入力が同じなら完成品をそのまま使い、記録も変えない（`NOTE: built at commit …`と表示する）。今のcommitを記録したいときは、`P4FAB_SOURCE_COMMIT`で指定する。Stage Bだけをやり直すが、package IDは同じなので、前のものを入れたKR260ではrevisionも上げる。
- `P4FAB_SOURCE_DATE_EPOCH`は、packageに記録する日付（`source_date_epoch`、1970年からの秒数）である。指定しなければ、`source_commit`の日付になる。数字以外は、buildの前に拒否する。値を変えてもpackage IDは同じなので、前のものを入れたKR260ではrevisionも上げる。
- Vivado、Rust、QEMUなどのtool本体の中身と、`RUSTFLAGS`などtoolが直接読む環境変数、licenseの種類は、入力に含めない。同じpathのtoolを入れ替えたときや、評価licenseから正規のlicenseに変えたときは、`RUNTIME_ROOT`を変えてbuildする。
- 既定の置き場所は`build/`の下なので、`make distclean`で完成品も消える。残しておく場合は、`RUNTIME_ROOT`をrepositoryの外に置くか、`complete-<id>/`をcopyする。

### 転送前の確認と、package IDの重複

`make runtime-install`は、KR260の`~/p4fab-runtime/releases/<package ID>`を最初に調べる。まだない場合と、同じpackageが壊れずに入っている場合だけ先へ進む。それ以外は、何も送らず、Serverも止めずに終わる。

`~/p4fab-runtime`がすでにある場合は、その所有者と権限も、loader（`target/install_runtime_remote.sh`）と同じ条件で先に調べる。接続した利用者が所有し、読み・書き・検索ができ、全員には書けないこと（標準は0755）。同じpackageが入っていても、この条件を満たさなければ止まる。権限は自動では変えない。

| 表示 | 意味 | 対処 |
|---|---|---|
| `already has other files under the package ID` | 同じIDで中身の違うpackageがある | 下記のとおり、revisionを上げる |
| `cannot be used: damaged …` | `SHA256SUMS`がない・空、またはfileが壊れている | KR260のstorageを確認する。直すまでinstallしない |
| `cannot be used: unusable …` | home、`~/p4fab-runtime`、その下の所有者・権限・種類が合わない（読めない、書けない、全員が書ける、symbolic linkなど） | 表示されたpathの所有者、権限、種類を直す |
| `could not be asked over SSH`、`gave no clear answer` | SSHの失敗など。状態は不明 | SSHで接続できることを確認し、やり直す |

**P4のコメントだけを直したときや、同じP4をbuildし直したときは、package IDが前と同じになることがある。** package IDは5つの入力（下記「Stage B」）だけで決まり、packageのほかのfileは含まないためである。このときは、`config/local.mk`に次の番号を書く（すでに行があれば書き換える）。

```make
P4FAB_PACKAGE_REVISION ?= 11
```

```bash
make runtime-build && make runtime-install     # buildはStage Bだけで終わる
```

手元に同じIDの別の完成品があれば、build時にも`NOTE`を表示する。Server YAMLだけを変えたときも、同じようにrevisionを上げる。YAMLと保存済みServerの照合は、転送後、Serverを止める前に、KR260側のloaderが行う。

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

完成済みのpackageと違うTargetConfigまたはrevisionを指定すると、Stage Bをやり直す。RC5.4までは、古いpackageを残したまま正常終了していた。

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
