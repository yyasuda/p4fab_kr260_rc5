# P4Fab KR260 RC5.2 source-first release guide

RC5.2は**非DFX版**である。sourceだけを配布し、FPGA、P4Runtime Server、Linux platformは利用者が自分の環境で作る。変更点は[docs/RELEASE_NOTES_RC5.2.md](docs/RELEASE_NOTES_RC5.2.md)にある。

## 2つのrepositoryとtag

| 段階 | Repository | Tag |
|---|---|---|
| 1 | `p4fab_kr260_rc5_platform`（Linux platform） | `rc5.2` |
| 2 | `p4fab_kr260_rc5`（FPGA、P4、P4Runtime Server。このrepository） | `rc5.2` |

**両方とも同じtag `rc5.2`を使う。** 組合せは`config/platform-compatibility.env`に固定してあり、`scripts/check_platform_compatibility.sh <1段階目のrepository>`で確かめられる。最初から最後までの手順は、1段階目の`docs/INSTALL_NEW.md`（新規導入）と`docs/MIGRATE_FROM_RC51.md`（RC5.1からの移行）にある。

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
| Server patches | 0001〜0027、`p4runtime/server/PATCHES.sha256` | このrepository |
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

実機で検証したpackageとServerは、公開していない開発repositoryのcommit `e5eba7f06357801ae251600f863b1620cfbe2300`（tree `0a0e0b0a284229c66daa6d05f8a850f816312cb5`）から作った。tag `rc5.2`は、その後の次の変更を含む。

| 変更 | 生成物への影響 |
|---|---|
| 文書、licenseの表示。以前の版の検証記録と、詳細な測定値を除いた | なし |
| driverのbuild設定。独自の設定fileをやめ、AMDのtoolが生成した`x86.mak`にcompiler名だけを指定する | なし。commandと、できたdriverの23 fileがbyte一致した |
| 試験用の模擬値、使わない既定値にあった開発環境の名前とaddress | なし（packageに入らない） |

FPGA、P4、Server、package、installer、自動loadのsourceは変えていない。kernel、FPGA、Serverの作り直しと、変更後の実機試験は行っていない。

利用者がtag `rc5.2`から作ると、packageの`source_commit`は利用者がcloneしたcommitになり、上の値とは一致しない。

## identityと機能の同一性

次の値は、設計が同じでもbuildごとに変わり得る。値の違いだけでは、機能が違うとは言えない。

| 値 | 変わる理由 |
|---|---|
| `source_commit`、`source_date_epoch` | buildしたcommitと日時 |
| package ID | `main.json`が`main.p4`の絶対pathを含む |
| Server binary | build pathの埋込み（推定） |
| `.bit`、XSA | 生成日時など |
| TargetConfig | `ActionList`のkey順が実行ごとに変わり得る |

`bit.bin`は、同じ開発環境のbuildではRC5.1とbyte一致した。別のHostや設定での一致は確認していない。設計の比較には、source tree、submodule、P4Info、hardware ABI、key順をそろえたTargetConfigの内容を使う。

## Qualified scope

結果は[docs/validation/rc5.2/](docs/validation/rc5.2/README.md)、検証していない範囲は[KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md)にある。以前の版から引き継ぐ結果は[HARDWARE_VALIDATION.md](HARDWARE_VALIDATION.md)にある。
