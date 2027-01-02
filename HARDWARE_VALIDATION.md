# Hardware validation

判定はPASS、FAIL、INCONCLUSIVE、NOT RUNで記録する。**どれも代表条件での結果で、全機能の検証ではない。** 最大性能、長時間の負荷、最悪条件での無損失は評価していない。log、pcapなどの生の証跡は配布しない。

## RC5.5（2027-01-02）

環境、結果、成果物の識別値は[docs/validation/rc5.5/](docs/validation/rc5.5/README.md)にある。変わったのはbuildとinstallの操作だけで、`make runtime-build`の完成品を`make runtime-install`で導入し、代表的な機能を確認した。

## RC5.4（2027-01-01）

環境、結果、成果物の識別値は[docs/validation/rc5.4/](docs/validation/rc5.4/README.md)にある。変わったのはP4Runtime Serverだけで、tableのないP4での動作と、標準のP4での既存機能の代表回帰を確認した。

## RC5.3（2027-01-01）

環境、結果、成果物の識別値は[docs/validation/rc5.3/](docs/validation/rc5.3/README.md)にある。Recirculationのdropと統計、既存機能の代表回帰、RC5.2との入れ替えを確認した。

## RC5.2（2026-12-28）

Linux platformの導入、起動、自動load、rollbackは、この版で確認した。RC5.3、RC5.4、RC5.5は同じplatformを使う。

環境、結果、成果物の識別値は[docs/validation/rc5.2/](docs/validation/rc5.2/README.md)、検証していない項目は[KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md)にある。

## 以前の版から引き継ぐ結果

RC5.2以降で試験し直していない機能は、公開していない以前の版で確認した。元の記録は公開していない。

| 機能 | 確認した版 | 結果 | 現在の版との関係 |
|---|---|---|---|
| LPM（STCAM）176項目 | RC5（2026-12-20） | PASS 99、参考記録77、FAIL 0 | Serverはpatch 0028だけが違う。Hostで、応答とMMIOアクセスの列が一致した。試験専用のP4とbitstreamを使用 |
| Ternary（TCAM 37件、STCAM 17件） | RC5 | PASS | 同上 |
| Optional（TCAM）代表10件 | RC5 | PASS | 同上 |
| Range（TCAM）64件 | RC5より前の開発版 | PASS | RC5以降のServerでは試験し直していない |
| PL内部へのbackpressure伝播 | RC5、RC5.1 | INCONCLUSIVE | 直接観測できない |
