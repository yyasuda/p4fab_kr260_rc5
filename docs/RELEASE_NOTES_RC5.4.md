# RC5.4 release notes

table、register、counterが1つもないP4でも、P4Runtime Serverが起動するようにした版である。**RC5.3から変わったのはP4Runtime Serverだけ**で、実機で確認した（2027-01-01、[validation/rc5.4/](validation/rc5.4/README.md)）。

## P4Runtime Server

- VNP4は、P4にtable、register、counterが1つもないとき、P4Infoに`typeInfo`を出力しない。RC5.3までのServerは、この正しいP4Infoを読めず、起動時に終了した。
- patch 0028で、`typeInfo`の省略を、空の`typeInfo`と同じに扱うようにした。`null`、配列、空でないobjectなど、ほかの値はこれまでどおり拒否する。
- tableなどを持つP4での動作は変わらない。8種類のpackageで、P4Runtimeの応答とMMIOアクセスの列がRC5.3のServerと一致した。

標準の`p4/main.p4`だけを使う場合、この問題は起きない。

## 互換性

| 項目 | RC5.3から |
|---|---|
| Linux platform（1段階目、tag `rc5.2`）、BootFW、FIT、QSPI | 更新しない。そのまま使う |
| RTL、標準のP4 source、P4Info、hardware ABI、generation（`0x085E0001`）、統計ABI（`five-port-v2`） | 同じ |
| runtime package | RC5.3で作ったものをそのまま使える。作り直さなくてよい |
| TargetConfig | 内容は同じ |
| P4Runtime Server | 変わる。作り直して、標準installで入れ替える |

入れ替えの手順は[../RUNTIME.md](../RUNTIME.md)「RC5.3からの入れ替えと、戻すとき」にある。RC5.2を使っている場合は、runtime packageも作り直す（[RELEASE_NOTES_RC5.3.md](RELEASE_NOTES_RC5.3.md)）。

## 変わらないこと

- sourceだけを配布する。Vivado 2026.1とVNP4 2.5のlicenseは利用者が用意する。
- VNP4の評価licenseで作ったFPGAは、load後およそ48時間で転送が止まることがある。
- 非DFX版である。
