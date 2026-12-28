# P4Fab DFX（参考。RC5.xの対象外）

**このworkflowは、RC5.xでは使えない。** RC5.xは非DFX版で、DFXのbuildと実機動作は検証していない。sourceは参考のために残している。

| 制約 | 内容 |
|---|---|
| Linux platform | hardware ABIが違うので、RC5.xのplatformにはloadできない。`make deploy`、`dfx-full-load`、`dfx-restore`は、`DFX_DRY_RUN=0`を拒否する |
| 必要な入力 | Incremental RM buildは、検証済みのlocked static DCPをSHA-256で確認してから使う。deployの失敗時は、以前の版のfull runtimeへ戻す。**どちらも配布していない** |
| tool | Vivado Enterprise、VNP4 2.5、AArch64 cross compiler、`bootgen` |

## 構成

static領域を固定し、P4を含むreconfigurable module（RM）だけを入れ替える。RP boundaryは390 pins、reset CSR ABIは`RST1`、PL generationは`0x07d60001`である。

- `rtl/dfx/`、`tcl/dfx/`: staticとRMのsource
- `scripts/dfx_static/`: staticとRMを最初からbuildするscript
- `scripts/dfx_workflow/`: RMだけのbuildと、deployの手順

## 最初からのbuild

開発機固有の入力を使わないbuildは、次の2つである。RC5.xでは検証していない。

```bash
DFX_STATIC_RUN=/path/to/new-output \
DFX_STATIC_VIVADO_SETTINGS=/path/to/AMD/2026.1/Vivado/settings64.sh \
scripts/dfx_static/build.sh

scripts/dfx_static/build_rm.sh /path/to/new-output p4/rm_b.p4 rm-b
```

出力先は、まだないpathを指定する。

## deployの考え方

順序は、PREPARE、partial load、software reset、TableReset、tableの設定、APPLY/rearm、auditである。以前のP4のtable entryは引き継がない。tableの設定scriptは必須で、`DFX_TABLE_CONFIG`で指定する。`DFX_DRY_RUN=1`（既定）では、KR260へ接続せず、手順だけを表示する。
