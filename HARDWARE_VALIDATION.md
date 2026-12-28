# Hardware validation

判定はPASS、FAIL、INCONCLUSIVE、NOT RUNで記録する。**どれも代表条件での結果で、全機能の検証ではない。** 最大性能、長時間の負荷、最悪条件での無損失は評価していない。log、pcapなどの生の証跡は配布しない。

## RC5.2（2026-12-28）

環境、結果、成果物の識別値は[docs/validation/rc5.2/](docs/validation/rc5.2/README.md)、検証していない項目は[KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md)にある。

## 以前の版から引き継ぐ結果

RC5.2で試験し直していない機能は、公開していない以前の版で確認した。元の記録は公開していない。

| 機能 | 確認した版 | 結果 | RC5.2との関係 |
|---|---|---|---|
| Register 16セル、Counter 12セルの書込みと読出し | RC5.1（2026-12-26） | PASS | `bit.bin`とServerのsourceが同じ |
| Multicast `0x00e`（J10B、J10C、J10Dへ各20/20） | RC5.1 | PASS | 同上 |
| 有限Recirculation `0x086`（J10B、J10Cへ各255 frame、自動停止） | RC5.1 | PASS | 同上 |
| 無制限Recirculation（START、STOP、停止後の転送） | RC5.1 | PASS | 同上 |
| LPM（STCAM）176項目 | RC5（2026-12-20） | PASS 99、参考記録77、FAIL 0 | Serverのsourceが同じ。試験専用のP4とbitstreamを使用 |
| Ternary（TCAM 37件、STCAM 17件） | RC5 | PASS | 同上 |
| Optional（TCAM）代表10件 | RC5 | PASS | 同上 |
| Range（TCAM）64件 | RC5より前の開発版 | PASS | RC5以降のServerでは試験し直していない |
| PL内部へのbackpressure伝播 | RC5、RC5.1 | INCONCLUSIVE | 直接観測できない |
