# RC5.6 release notes（候補。実機検証の前）

`p4fab-stats -c show`を繰り返しても、区間の切替えで統計を取りこぼさないようにした版である。変えたのはFPGAの統計回路だけで、
転送、P4、P4Runtime Serverの動作はRC5.5と同じである。

## 直した問題

RC5.5までの`-c show`（CONTROL `11`）は、あるclockでSNAPSHOTし、次のclockでcounterを0に戻していた。この2 clock（125 MHzで16 ns）の
間に起きたframeやdropは、表示した区間にも、次の区間にも入らなかった。

RC5.6では、SNAPSHOTと同じclock edgeで新しい区間を始め、そのedgeのeventを新しい区間に数える。22個すべてのcounterで、どのeventも
1つの区間に1回だけ入る。各区間の値と、最後に`show`で読んだ値を足せば、全体の数になる。境界の定義と、保証しない条件は
[statistics-abi.md](statistics-abi.md)「CONTROL `11`の区間の境界」にある。

## 互換性

| 項目 | RC5.5から |
|---|---|
| Linux platform（1段階目、tag `rc5.2`）、BootFW、FIT、QSPI | 更新しない。そのまま使う |
| 統計のregister配置、counterの数と意味、ABI version（`five-port-v2`）、`p4fab-stats`の使い方と表示 | 同じ |
| 通常の`show`、`clear`、`-n show` | 同じ |
| 転送のRTL、標準のP4 source、hardware ABI、generation（`0x085E0001`） | 同じ |
| P4Runtime Server（patch 0001〜0028）、KR260で動くloader、installer | 同じ |
| runtime package | **FPGAを作り直す。** RC5.5以前のpackageも動くが、`-c show`の取りこぼしは残る |

## 変わらないこと

- sourceだけを配布する。Vivado 2026.1とVNP4 2.5のlicenseは利用者が用意する。
- VNP4の評価licenseで作ったFPGAは、load後およそ48時間で転送が止まることがある。
- 非DFX版である。
