# Linux platformとの対応

Linux platformは、別のrepository `p4fab_kr260_rc5_platform`（1段階目）にあります。source、build、導入、起動、rollbackの手順もそちらにあります。

## 依存の向き

- 本repository（2段階目）は、1段階目に依存します。1段階目は本repositoryに依存しません。
- hardware ABIとCSR配置の**正本は1段階目**の`abi/`にあります。本repositoryの次の2 fileは写しです。ここでは編集しません。
  - `linux-platform/manifests/hardware-abi.env`
  - `linux-platform/manifests/csr-register-layout.tsv`
- 必要なplatformのversion、kernel名、build番号、写しのSHA-256は`config/platform-compatibility.env`にあります。

RC5.3、RC5.4、RC5.5は、RC5.2と同じplatform（version `rc5.2`）を使います。`platform_version`はplatformのversionで、本repositoryのversionではありません。

本repositoryのbuildに、1段階目のcloneやbuild directoryは要りません。

`kernel_build_id`、`platform_id`、initramfsやFITのSHA-256は、build、KR260、initrdごとに変わります。このため、packageの条件には**使いません**。同じsourceから作ったplatformなら、作り直しても、別のKR260のinitrdで作っても、同じruntime packageを使えます。動作中のkernelが導入済みplatformのbuildと同じかどうかは、KR260の`check-platform.py`が確かめます。

## 検査

| いつ | 何を | 方法 |
|---|---|---|
| build開始前 | 写しのSHA-256、`config/platform.mk`のaddress、generation、helperのkernel名 | `make check-platform` |
| 任意 | 上に加え、1段階目の正本・version・kernel名との一致 | `scripts/check_platform_compatibility.sh <1段階目のrepository>` |
| package作成時 | XSAとRTLのCSR配置 | `scripts/verify_fpga_abi.py` |
| package作成時、KR260への転送前 | packageのABI、必要なplatformのversion・kernel・CSR配置、package revision | `scripts/verify_platform_contract.py build` |
| KR260で変更を始める前 | 導入済みplatformのABI・version・kernelと、動作中のsystem | `scripts/verify_platform_contract.py install`（標準loaderが実行） |

RC5・RC5.1のpackageには、必要なplatformの情報がないため拒否します。RC5.2以降のpackageをRC5.1のLinuxへ入れることもできません。どちらもServer停止、PREPARE、FPGAのloadより前に止まります。

## 導入手順

最初から最後までの手順は、1段階目のrepositoryにあります。

- 新品のKR260: `docs/INSTALL_NEW.md`
- RC5.1からの移行と、標準Ubuntuへ戻す手順: `docs/MIGRATE_FROM_RC51.md`
- 起動しなくなったとき: `docs/RECOVERY.md`

## kernel名を変えるとき

1段階目の手順（`docs/PLATFORM_CONTRACT.md`）に従い、本repositoryでは`config/platform-compatibility.env`と`runtime/five_port/common_07d5k.sh`のkernel名を更新します。`make check-platform`が両者の一致を確認します。

## ABIを変えるとき

1. 1段階目の`abi/`を変更し、1段階目の`VERSION`を上げる。
2. 本repositoryの写し2 fileと`config/platform-compatibility.env`を更新する。
3. `scripts/check_platform_compatibility.sh <1段階目のrepository>`と`make host-test`を実行する。
4. 両方をbuildし直し、Linux platform、FPGA runtimeの順に導入する。

DFX用の古いdescriptor（`hardware-abi-dfx-fixed-window-v1.env`、`-v2.env`）はRC4までの記録です。RC5.xのLinux platformとは合わないため、`make deploy`などのDFX targetは実機への操作（`DFX_DRY_RUN=0`）を拒否します。
