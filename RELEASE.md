# P4Fab KR260 RC5.5 source-first release guide

RC5.5は**非DFX版**である。sourceだけを配布し、FPGA、P4Runtime Server、Linux platformは利用者が自分の環境で作る。変更点は[docs/RELEASE_NOTES_RC5.5.md](docs/RELEASE_NOTES_RC5.5.md)にある。

## 2つのrepositoryとtag

| 段階 | Repository | Tag |
|---|---|---|
| 1 | `p4fab_kr260_rc5_platform`（Linux platform） | `rc5.2` |
| 2 | `p4fab_kr260_rc5`（FPGA、P4、P4Runtime Server。このrepository） | `rc5.5` |

**2つのtagは違う。** RC5.3、RC5.4、RC5.5で変わったのは2段階目だけで、1段階目はRC5.2のものをそのまま使う。1段階目の手順書に、2段階目を`--branch rc5.2`で取得するcommandがあれば、`rc5.5`に読み替える。

組合せは`config/platform-compatibility.env`に固定してあり、`scripts/check_platform_compatibility.sh <1段階目のrepository>`で確かめられる。最初から最後までの手順は、1段階目の`docs/INSTALL_NEW.md`（新規導入）と`docs/MIGRATE_FROM_RC51.md`（RC5.1からの移行）にある。

## Distribution policy

Release assetは添付しない。GitHubが自動生成するsource archiveにはsubmodule（`third_party/verilog-ethernet`）の中身が入らないので、`git clone --recurse-submodules`で取得する。

次のものは配布しない。

- VNP4とCAM IPの生成物: IP、HDL、netlist、driver、header、P4Info、TargetConfig、`main.json`
- DCP、bitstream、XSA、runtime package
- P4Runtime Serverのbinary
- Linuxのkernel、module、initramfs、DTB、FIT
- BootFW（`BOOT.BIN`）。AMDから入手する
- AMDのtoolとlicense file

利用者が作った生成物を他人に配布するときは、AMDとGPLなどの条件を配布者が確かめる必要がある（[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）。

## Fixed source and external dependencies

| Component | Identity / requirement | 入手先 |
|---|---|---|
| Vivado / VNP4 | 2026.1 / 2.5 | AMD。licenseは次節 |
| verilog-ethernet | submodule `77320a9471d19c7dd383914bc049e02d9f4f1ffb` | GitHub（MIT） |
| Server upstream | `iHalt10/vnp4_runtime_server` `e26eb33ad186cd580a5004e09b87d06f26ceb7c8` | GitHub（MIT） |
| Server patches | 0001〜0028、`p4runtime/server/PATCHES.sha256` | このrepository |
| Rust | 1.90.0、target `aarch64-unknown-linux-gnu` | rustup |
| Client | p4runtime-shell 0.0.6、`bd97fb1c4b42d216fb7e601b14ff3ddee2596f14` | GitHub / PyPI（Apache-2.0） |
| Linux kernel、toolchain、Ubuntu、BootFW 1.07 | 1段階目のrepositoryを参照 | 同左 |
| PL generation / hardware ABI | `0x085E0001` / `p4fab-kr260-five-port-mask9-nondfx-1mib-v1` | — |

### License

| 対象 | 検証したbuildで使ったもの | 補足 |
|---|---|---|
| Vivado本体 | Vivado Basic | 非DFX buildはbitstream生成まで完了した。Enterpriseは要らない |
| VNP4（`sdnet_p4`）とCAM（`hcam_base`、`hcam_advanced`） | Hardware Evaluation | **load後およそ48時間で転送が止まることがある**（[KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md)）。長時間の運用には正規のlicenseが要る |

入手方法と利用条件は、利用者がAMDに確認する。使うcore、評価期間、商用利用、再配布の条件は、licenseごとに異なる。

## Source commitと検証済みbinary

RC5.5の変更は、Host側のbuildとinstallの操作（Makefile、設定、`scripts/`、試験、文書）だけである。

| 対応 | commit |
|---|---|
| 実機で検証したsource | `f07eaad183df4236ba56d0cfa6b2b6c0ada73392`（このrepositoryの履歴にある） |
| tag `rc5.5` | 上のcommitに、文書の変更だけを加えたもの |
| tag `rc5.4`との差 | 追加: `make runtime-build`、`make runtime-install`とそのscript、Host試験1項目。変更: Makefile、`config/`の既定値と記入例、`make runtime`の古いpackageの扱い、文書。RTL、P4、Tcl、constraint、P4Runtime Server、`target/`、`runtime/`、既存の`scripts/install_*.sh`は同じ |

検証に使ったFPGA、Server、packageは、[docs/validation/rc5.5/](docs/validation/rc5.5/README.md)にある。**tag `rc5.5`のcommitから、binaryを作り直した実機試験は行っていない。**

### RC5.4から引き継ぐP4Runtime Server

ServerのsourceはRC5.4と同じである。RC5.4の変更はP4Runtime Serverだけだった。

| 対応 | commit |
|---|---|
| 実機で検証したServerのsource | `5731432683095a066437d3acc6dfe219a69d376e`（このrepositoryの履歴にある） |
| tag `rc5.4` | 上のcommitに、文書の変更だけを加えたもの |
| tag `rc5.3`との差 | Serverのpatch 0028、`prepare_source.sh`と`PATCHES.sha256`への追加、開発者向け回帰の件数、文書。RTL、P4、Tcl、constraint、installer、utilityは同じ |

検証では、RC5.3のFPGA packageと、tag `rc5.3`から作ったtableのないP4のpackageに、このServerを組み合わせた（[docs/validation/rc5.4/](docs/validation/rc5.4/README.md)）。**tag `rc5.4`のcommitから、binaryを作り直した実機試験は行っていない。**

### RC5.3から引き継ぐFPGA

RC5.3の検証に使ったFPGA packageは、公開していない開発repositoryのcommit `ee1cffdae55cd7c6c2528535555553ae170e9deb`（tree `b711e4002e5ac12df4e56cbcad666c9c288e75c7`）から作った。tag `rc5.3`と、このcommitとの差は次のとおり。

| 変更 | 生成物への影響 |
|---|---|
| 文書、図。以前の版の検証記録と、詳細な測定値を除いた | なし |
| `rtl/p4fab_verilog_ethernet_rgmii_wrapper.sv`のcomment | なし。commentを除いた全行が一致する |
| `scripts/check_standalone.sh`が禁止する、開発環境のpathの書き方 | なし（検査だけに使い、packageに入らない） |

ほかのsource（RTL、P4、Tcl、constraint、build script、Server patch、installer、utility、試験）は、内容もmodeも一致する。公開用のcommitからFPGAを作り直した実機試験は、行っていない。

RC5.3の検証で使ったP4Runtime Serverのbinary（patch 0001〜0027）とTargetConfigは、RC5.2の検証で使ったものと同じである。P4 source、P4Info、`main.json`も、RC5.2の検証で使ったものとbyte一致した。

利用者がtag `rc5.5`から作ると、packageの`source_commit`は利用者がcloneしたcommitになり、上の値とは一致しない。

## identityと機能の同一性

次の値は、設計が同じでもbuildごとに変わり得る。値の違いだけでは、機能が違うとは言えない。

| 値 | 変わる理由 |
|---|---|
| `source_commit`、`source_date_epoch` | buildしたcommitと日時 |
| package ID | `main.json`が`main.p4`の絶対pathを含む。TargetConfigのkey順（下記）でも変わる |
| Server binary | build pathの埋込み（推定） |
| `.bit`、XSA | 生成日時など |
| TargetConfig | `ActionList`のkey順が実行ごとに変わり得る |

設計の比較には、source tree、submodule、P4Info、hardware ABI、key順をそろえたTargetConfigの内容を使う。

## Qualified scope

結果は[docs/validation/rc5.5/](docs/validation/rc5.5/README.md)（buildとinstallの操作）、[docs/validation/rc5.4/](docs/validation/rc5.4/README.md)（Server）、[docs/validation/rc5.3/](docs/validation/rc5.3/README.md)（FPGA）、検証していない範囲は[KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md)にある。以前の版から引き継ぐ結果は[HARDWARE_VALIDATION.md](HARDWARE_VALIDATION.md)にある。
