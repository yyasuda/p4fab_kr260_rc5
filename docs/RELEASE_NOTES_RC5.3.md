# RC5.3 release notes

RC5.2で、複数のframeを同時に再循環させると全portの転送が停止することがある問題を直した版である。実機で確認した（2027-01-01、[validation/rc5.3/](validation/rc5.3/README.md)）。

**RC5.2を使っている場合は、RC5.3へ入れ替えること。**

## Recirculation

- 再循環用のbuffer（Recirc store）の空きを待つ処理をなくした。この空き待ちが、全portの転送を止める循環待ちの原因だった。
- bufferに空きがなければ、待たずにRecirculation宛てのcopyをdropする。
- 同時に指定したほかの有効な宛先への転送は続ける。
- 宛先がRecirculationだけのときは、frameを破棄する。
- **Recirculationの無損失は保証しない。** 再循環中のframeが装置全体で常に2個以下なら、空き不足によるdropは起きない。3個以上では、dropが起きる可能性がある。
- 物理portとCPU portのbackpressure、PAUSE、lifecycleの仕様は変えていない。

仕様は[../P4FAB_SPEC.md](../P4FAB_SPEC.md) §4.3、制約は[../KNOWN_LIMITATIONS.md](../KNOWN_LIMITATIONS.md)にある。この変更は、system全体にほかの原因による停止がないことを保証するものではない。

## 統計

- `recirc_drop_packets`を加えた。P4が要求した再循環を、空き不足または回数上限（`recirc_count=254`）で拒否した回数である。回数上限まで再循環して終わったframeでも1増える。`p4_drop_packets`には入らない。
- 統計ABIは`five-port-v2`、counterは21個から22個になった。既存の21個の意味とoffsetは変えていない。
- `p4fab-stats`はruntime packageに入っており、一緒に入れ替わる。以前の`p4fab-stats`は新しいcounterを表示しない。新しい`p4fab-stats`を以前のbitstreamに使うと、dropが常に0に見える（[statistics-abi.md](statistics-abi.md)）。

## Build

- P4生成後の検査で、106 bitのmetadataの配置を確かめるようにした。
- この検査が失敗してもbuildが止まらなかった、Makefileの問題を直した。
- 統計ABIの違うbitstreamと`p4fab-stats`が、同じpackageに入らないように検査を加えた。**RC5.2のbuild treeは使い回せない。** 新しいdirectoryで、Stage Aから作る。

## 互換性

| 項目 | RC5.2から |
|---|---|
| Linux platform（1段階目、tag `rc5.2`）、BootFW、FIT、QSPI | 更新しない。そのまま使う |
| P4 source、P4Info、P4Runtime Server、TargetConfigの内容 | 同じ |
| hardware ABI、generation（`0x085E0001`） | 同じ |
| bitstream、`p4fab-stats` | 変わる。runtime packageを作り直す |

RC5.3への入れ替えと、RC5.2へ戻す操作は、どちらも標準installで行う。両方を実機で確認した（[../RUNTIME.md](../RUNTIME.md)「RC5.2からの入れ替えと、戻すとき」）。

## 変わらないこと

- sourceだけを配布する。Vivado 2026.1とVNP4 2.5のlicenseは利用者が用意する。
- VNP4の評価licenseで作ったFPGAは、load後およそ48時間で転送が止まることがある。上の問題とは別の制限で、RC5.3でも変わらない。
- 非DFX版である。
