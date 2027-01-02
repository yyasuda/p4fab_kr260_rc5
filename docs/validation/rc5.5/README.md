# RC5.5 qualification evidence（非DFX）

実機検証: 2027-01-02。**代表条件での結果で、全機能の検証ではない。** log、pcapなどの生の証跡は配布しない。検証していない項目は[KNOWN_LIMITATIONS.md](../../../KNOWN_LIMITATIONS.md)にある。

RC5.5で変わったのは、Host側のbuildとinstallの操作だけである。そこで、`make runtime-build`の完成品を`make runtime-install`で導入できることと、導入後の代表的な機能を確認した。FPGA、Server、Linux platformの検証は、RC5.4（[../rc5.4/](../rc5.4/README.md)）、RC5.3（[../rc5.3/](../rc5.3/README.md)）、RC5.2（[../rc5.2/](../rc5.2/README.md)）の結果を引き継ぐ。

## 検証した組合せ

内部でbuildしたもので、配布物ではない。

| 項目 | 値 |
|---|---|
| Source | commit `f07eaad183df4236ba56d0cfa6b2b6c0ada73392`。tag `rc5.5`との差は、文書だけである |
| Server source | upstream `e26eb33ad186cd580a5004e09b87d06f26ceb7c8`にpatch 0001〜0028、PATCHED_TREE `7d43b97a82a40c82805d0f1ee4e519124396d5e8`（RC5.4と同じ） |
| License | Vivado Basic、VNP4とCAMはHardware Evaluation |

| 組 | A: 標準のP4 | B: tableのないP4 |
|---|---|---|
| P4 | `p4/main.p4`。SHA-256 `89d04e3eea55dfad2e922572bdd76f35ed78a2cb9c04c391ba6aace175685bea` | RC5.4の検証と同じ試験用P4（このrepositoryには入れていない）。SHA-256 `b52ebaa84ec6f170b40d06fe77276cc9df4e7b4ff8f08cb8da3961a62500cd7b` |
| Runtime package | `69635829896c573c102f0cc208bc10c6e716bd68af85aa75151e6ced6a503845-r10` | `ab9c585b21ce072e94ad5046819e8bfcaead265edcfe6b4ee8b64c888dd2c1e9-r10` |
| `p4fab_kr260.bit.bin`（どちらもRC5.4の検証で使ったものと同じ） | `46b78d315ed00106269ddbdb05bd90d9fe6e3bc52aba94c1477400b5539ddb60` | `97be89b07d3750e72f2b583119d17947cbe14365d9ce394712e7aa38cbb511b6` |
| P4Runtime Server | `37aab01e77fc37a657108a4c64349f6f38cd88fff73afefb663927a0be7ef008` | `b9266ab237c402a98239e907e85cb82b819fbc0ea33335cf4b6a8372fcde0e84` |

Stage Aの出力は、このsourceより前の候補commitで、`make runtime-build`を使って作ったものである。その後のStage Aの入力の変更はMakefileだけで、実行されるcommandが同じことと、出力のSHA-256を確かめて再利用した。この再利用は検証用の手順で、製品の機能ではない。

## Host試験

| 項目 | 結果 |
|---|---|
| `make runtime-build`の全段（Bの組合せ、Stage Aから。先行する候補commit） | PASS。11分58秒（Xeon Silver 4410Y、`JOBS=10`） |
| 変更なしの再実行 | PASS。約1.5秒。Vivadoなどは動かない |
| P4を変えたとき、戻したとき、設定だけを変えたときに、必要な段だけをやり直すこと | PASS（実際の成果物と模擬環境） |
| P4の構文の誤りで止まり、P4 compilerの診断が最後にもう一度表示されること | PASS（実際のVNP4） |
| 依存sourceをnetworkから新しく取得したServer以降のbuild。crate 140個のchecksumが一致 | PASS |
| 転送前の確認とKR260側のloaderの判定の比較（releaseの状態32件、`~/p4fab-runtime`の状態18件） | PASS。拒否した場合の転送は0回 |
| `make host-test`（全15項目。うち`runtime_workflow`は17件） | PASS |
| QEMUでのServer回帰125件（先行する候補commit。Serverのsourceは同じ） | PASS |

## 実機

| 組 | 項目 | 結果 |
|---|---|---|
| B | `make runtime-install`（23秒） | PASS |
| B | J10AとJ10Bの間のARPとping（両方向、1514 byteのframeを含む60回、欠落0）、port統計 | PASS |
| B | P4Runtimeの41項目 | PASS |
| B | 同じpackage IDで内容の違う完成品の`make runtime-install`。転送前に止まり、Serverのprocess、load時刻、releaseの一覧は変わらない | PASS |
| B | 上の拒否の後の、5入力からのraw Ethernet（60、98、1514 byte）。全byteと22 counterの照合 | PASS |
| A | `make runtime-install`（21秒） | PASS |
| A | 5入力の転送と22 counter、Exact tableの登録、読出し、削除、tableによるCPU portへの転送 | PASS |
| — | RC5.3のpackageとServerへ戻した後の、識別値と転送 | PASS |
| — | PAUSE、Register、P4 Counter、Multicast、Recirculation | NOT RUN（RC5.4の結果を引き継ぐ） |
| — | LPM、Ternary、Range、Optional | NOT RUN |
| — | 壊れたrelease、合わない権限などでの拒否 | NOT RUN（Hostの模擬環境だけ） |
| — | tag `rc5.5`のcommitから作り直したbinary | NOT RUN |
| — | 再起動、電源の入れ直し、自動load、48時間を超える稼働 | NOT RUN |
