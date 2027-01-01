# P4Fab KR260 RC5.4（非DFX）

（このリポジトリは AI 支援によって作成されたもので、今後の AI coding のために AI が読むことを想定して作られています。[P4Fab/FPGA Overview](https://hackmd.io/@yyasuda/HytjXe4fmg) に人間にとって読みやすい形の概説があります。）

P4Fabの構築は2つのステップに分かれています。このrepositoryは2段階目にあたります。

| 段階 | Repository | 内容 |
|---|---|---|
| 1 | [`p4fab_kr260_rc5_platform`](https://github.com/yyasuda/p4fab_kr260_rc5_platform) | Linux platform（kernel、modules、initramfs、DTB、FIT、起動設定）。hardware ABIの正本。 |
| **2** | [`p4fab_kr260_rc5`](https://github.com/yyasuda/p4fab_kr260_rc5) (本repositry) | FPGA、P4、P4Runtime Server |

先に1段階目をKR260へ導入し、P4FabのLinuxで起動しておきます。必要なplatformのversion、kernel、hardware ABIのSHA-256は`config/platform-compatibility.env`にあります。**合わないplatformやpackageでは、buildもinstallも止まります**（[docs/linux-platform.md](docs/linux-platform.md)）。

新品のKR260への導入と、RC5.1からの移行は、1段階目のrepositoryの`docs/INSTALL_NEW.md`と`docs/MIGRATE_FROM_RC51.md`に、最初から最後まで書いてあります。

**1段階目のtagは`rc5.2`、2段階目（このrepository）のtagは`rc5.4`を使います。** RC5.3とRC5.4で変わったのは2段階目だけです。1段階目の手順書に、2段階目を`--branch rc5.2`で取得するcommandがあれば、`rc5.4`に読み替えてください。

RC5.4は、table、register、counterが1つもないP4でもP4Runtime Serverが起動するようにした版です。RC5.3から変わったのはP4Runtime Serverだけで、RC5.3で作ったruntime packageはそのまま使えます。変更点は[docs/RELEASE_NOTES_RC5.4.md](docs/RELEASE_NOTES_RC5.4.md)にあります。

RC5.3は、複数のframeを同時に再循環（Recirculation）させると全portの転送が停止することがある、RC5.2の問題を直した版です。再循環用のbufferに空きがなければ、待たずに再循環をやめます。空き不足または回数上限で再循環を拒否した回数は、`recirc_drop_packets`で分かります。RC5.2を使っている場合は、FPGAのruntime packageを作り直して入れ替えます。Linux platformとBootFWの更新は要りません。RC5.2からRC5.3への変更点は[docs/RELEASE_NOTES_RC5.3.md](docs/RELEASE_NOTES_RC5.3.md)、RC5.1からRC5.2への変更点は[docs/RELEASE_NOTES_RC5.2.md](docs/RELEASE_NOTES_RC5.2.md)にあります。RC5・RC5.1のpackageは使えません。

> **RC5.xは非DFX版である。** DFX static/RM workflow（`DFX_DEVELOPMENT.md`、`scripts/dfx_*`）は参考としてtreeに残しているが、RC5.xでは使えない。RC5.4の配布内容と検証範囲は[RELEASE.md](RELEASE.md)を正本とする。公開しているのはRC5.2からで、以前の版のsource、tag、Releaseは公開していない。

AMD Kria KR260向けのVitis Networking P4（VNP4 2.5）対応5ポートEthernet switchである。P4Runtime Serverによるtable/Register/Counter制御、9-bit one-hot ingress / bitmask egress、Atomic Multicast、有限・無制限Recirculation、22個の64-bit statistics counter、IEEE 802.3x classic PAUSE、FPGA Managerによるvolatile runtime loadを提供する。

## P4Fab アーキテクチャ

RC5系列（RC5.4を含む）に共通のハードウェアアーキテクチャを示す。

![P4Fab KR260 RC5 architecture block diagram](docs/images/RC5_blocks.png)

| Bit | 値 | Port | Interface |
|---:|---|---|---|
| 0 | `0x001` | J10A | PL RGMII（verilog-ethernet） |
| 1 | `0x002` | J10B | PL RGMII（verilog-ethernet） |
| 2 | `0x004` | J10C | PS GEM1 External FIFO |
| 3 | `0x008` | J10D | PS GEM0 External FIFO |
| 4–6 | `0x010`–`0x040` | 将来拡張用 | — |
| 7 | `0x080` | Recirculation | PL内部 |
| 8 | `0x100` | CPU | PS GEM2（`eth2`） |

`ingress_port`は9-bit one-hot、`egress_port`は9-bit bitmask（`0`はdrop）である。P4 metadata ABIは106 bit、VNP4 AXI4-Lite apertureは1 MiB、validated PL generationは`0x085E0001`、hardware ABIは`p4fab-kr260-five-port-mask9-nondfx-1mib-v1`である。仕様の正本は[P4FAB_SPEC.md](P4FAB_SPEC.md)。

## Before cloning: Linux system preparation

J10C/J10Dはruntime導入後にP4 datapathとなり、通常のLinux packet interfaceとしては使えない。cloneやruntime操作より前に、USB EthernetによるSSHとUARTによる独立復旧経路の両方を確立すること。USB管理接続がない状態でGEM0/GEM1をDATAPATH roleへ切り替えないこと。

interface名とaddressは環境ごとに異なる。interfaceの検出、再起動後の接続維持、UART recoveryは[docs/prerequisites.md](docs/prerequisites.md)を参照する。標準installでは、KR260側のUSB管理interface名を利用者が`MGMT_IFACE`で指定する（必須、既定値なし。[RUNTIME.md](RUNTIME.md)「USB管理interfaceの指定」）。

## Source-first policy

source-firstで提供する。Release binary assetは0件である。AMD/VNP4 generated artifacts、P4Info、TargetConfig、generated driver、DCP、BIT/bit.bin、XSA、runtime package、Linux kernel/modules/initramfs/DTB/FIT、P4Runtime Server binaryは配布しない。利用者が固定source/patch/configと、自身のAMD tool/license環境から生成する。

VNP4 IPをHardware Evaluation licenseで生成した場合、Vivadoは次の警告を出す。この条件で生成したbitstreamは約48時間で動作が止まる可能性がある（[KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md)）。

```text
WARNING: [xilinx.com:ip:vitis_net_p4:2.5-0] vitis_net_p4_core: License 'sdnet_p4@2026.06' detected as EVALUATION license. Any bitstream generated using this license will be disabled after a period of 48 hours.
```

## Quick start（標準経路）

1. [Prerequisites](docs/prerequisites.md)を完了する。
2. repositoryと固定submoduleを取得する。
3. 1段階目のrepository（`p4fab_kr260_rc5_platform`、tag `rc5.2`）でLinux platformを作り、KR260へ導入して起動する（[docs/linux-platform.md](docs/linux-platform.md)）。
4. Vivado 2026.1、VNP4 2.5、license、AArch64 cross toolchain、Rust 1.90.0、AArch64 QEMUを確認する。
5. [RUNTIME_BUILD_PROCEDURE.md](RUNTIME_BUILD_PROCEDURE.md)に従い、Stage A → P4Runtime Server build（Stage Aのdriverを使用）→ TargetConfig生成（AArch64 QEMU）→ Stage Bでruntime packageを生成する。
6. `make host-test`を実行する。入力を渡さない試験は`NOT RUN`と表示される。
7. `scripts/install_p4runtime.sh`でpackage、matching Server、Server YAMLを新規stageへ転送し、KR260上の`target/install_runtime_remote.sh`で標準installする。標準installでは次を行う:
   - PL load
   - GEM APPLY/rearm
   - audit
   - TableReset
   - Server起動

   Host側では`TARGET_HOST`、`TARGET_USER`、`MGMT_IFACE`（KR260側のUSB管理interface名）、`P4RUNTIME_PYTHON`を指定する。手順と環境変数は[RUNTIME.md](RUNTIME.md)。
8. 公式p4runtime-shell 0.0.6で`forwarding` tableを操作し（[p4runtime/client/README.md](p4runtime/client/README.md)）、`p4fab-stats`でstatisticsを確認する。

```bash
git clone --recurse-submodules --branch rc5.4 https://github.com/yyasuda/p4fab_kr260_rc5.git
cd p4fab_kr260_rc5
git submodule status          # third_party/verilog-ethernet 77320a9471d19c7dd383914bc049e02d9f4f1ffb
cp config/local.mk.example config/local.mk
$EDITOR config/local.mk
make check-tools runtime-build-inputs                                   # Stage A
p4runtime/scripts/build_server.sh --driver-root build/software/driver \
  --output /path/to/server-build --fetch                                # Server（初回は--fetch）
p4runtime/scripts/generate_target_config.sh --build-dir build \
  --server /path/to/server-build/vnp4rs \
  --server-identity /path/to/server-build/BUILD-IDENTITY.txt \
  --qemu /path/to/qemu-aarch64 \
  --output /path/to/targetconfig                                        # TargetConfig
P4FAB_TARGET_CONFIG=/path/to/targetconfig/target-config.json make runtime   # Stage B
TARGET_HOST=<kr260-management-host> TARGET_USER=ubuntu \
  MGMT_IFACE=<kr260-usb-management-interface> \
  TARGET_STAGE_DIR=/tmp/p4fab-p4runtime-<run-id> \
  P4RUNTIME_PYTHON=/path/to/p4runtime-shell-venv/bin/python \
  scripts/install_p4runtime.sh --package build/five-port/runtime/release \
  --server /path/to/server-build/vnp4rs --server-sha256 <64-hex> \
  --server-config /path/to/server.yaml --grpc-addr <kr260-address>:50051   # 標準install
```

標準installはLinux kernel/FIT、BootFW、QSPI、production boot設定を変更しない。FPGA runtimeはvolatileであり、reboot後は新しいstageから再度標準installする。

### Statistics quick check

`p4fab-stats`は、5ポートそれぞれのingress/egress packets/bytes（20個）、P4 drop、Recirculation drop（各1個）の、合計22個の64-bit counterを、`port_mask`付きの見出しで表示する。

```bash
sudo "$HOME/p4fab-runtime/current/p4fab-stats" show
sudo "$HOME/p4fab-runtime/current/p4fab-stats" clear
```

区間計測、`-c show`、`-n show`の意味は[Runtime validation: Statistics utility](docs/runtime-validation.md#statistics-utility)および[Statistics ABI](docs/statistics-abi.md#runtime-cli)を参照する。

## Documentation

- [RELEASE.md](RELEASE.md): RC5.4の配布内容、固定した依存、検証範囲、commitの関係
- [BUILD.md](BUILD.md) / [RUNTIME_BUILD_PROCEDURE.md](RUNTIME_BUILD_PROCEDURE.md): 非DFX標準build（Stage A、TargetConfig、Stage B）
- [RUNTIME.md](RUNTIME.md): 標準install、PL lifecycle、recovery
- [P4FAB_SPEC.md](P4FAB_SPEC.md): port ID、metadata、Recirculation、timestamp、Register/Counter、table match type別の実機検証範囲
- [HARDWARE_VALIDATION.md](HARDWARE_VALIDATION.md): 実機検証の要約
- [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md): 適用範囲と制約
- [docs/validation/rc5.4/](docs/validation/rc5.4/) / [docs/validation/rc5.3/](docs/validation/rc5.3/) / [docs/validation/rc5.2/](docs/validation/rc5.2/): RC5.4、RC5.3、RC5.2の検証記録
- [p4runtime/README.md](p4runtime/README.md): P4Runtime Server（patch 0001〜0028）
- [docs/statistics-abi.md](docs/statistics-abi.md): 22 counterの配置と`p4fab-stats` CLI
- [docs/gem-drivers.md](docs/gem-drivers.md): GEM0/GEM1専用driver
- [docs/linux-platform.md](docs/linux-platform.md): 1段階目のLinux platformとの対応、互換性検査
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md): third-party componentとlicense
- [LICENSE](LICENSE): P4Fab独自のsourceのlicense（MIT）。第三者のsourceは、それぞれのlicenseに従う
- [CONTRIBUTING.md](CONTRIBUTING.md): 変更の受け入れとGit履歴の規則
- [DFX_DEVELOPMENT.md](DFX_DEVELOPMENT.md): DFX workflowの参考資料（RC5.xの対象外）

Generation IDはLinux runtimeとPL control ABIの互換性識別子で、P4 source固有IDではない。RC5以降は同じ`0x085E0001`なので、packageの区別にはpackage IDを使う（[RUNTIME.md](RUNTIME.md)「稼働中のruntimeの識別」）。P4 source/XCI/P4Info/BIT/runtimeの対応はMake dependencyとP4 provenanceで検証する。
