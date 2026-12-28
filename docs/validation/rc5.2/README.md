# RC5.2 qualification evidence（非DFX）

実機検証: 2026-12-28。**代表条件での結果で、全機能の検証ではない。** log、pcapなどの生の証跡は配布しない。検証していない項目は[KNOWN_LIMITATIONS.md](../../../KNOWN_LIMITATIONS.md)にある。

## 検証した組合せ

内部でbuildしたもので、配布物ではない。利用者のbuildとは値が一致しないことがある（[RELEASE.md](../../../RELEASE.md)「identityと機能の同一性」）。

| 項目 | 値 |
|---|---|
| Source（1段階目） | 開発commit `cba9373921c8aa89d967c7a48af32ccb391b8427` |
| Source（2段階目） | 開発commit `e5eba7f06357801ae251600f863b1620cfbe2300` |
| Runtime package | `9a8eaf9bda001fd3e50a60184077c1c2ae2a16b6cd45591a18319d589368361c-r10` |
| `p4fab_kr260.bit.bin` | `0ed2110cfd54f81946bf576bc2efa9a05c605ee92302219c66ae0254f247e124`（RC5.1と同じ） |
| P4Info | `b0866b81356bb63b5e9ae411c551c180ffbdbe46fe624b4ab91345a5d9e51926`（以前の版と同じ） |
| TargetConfig | `6537ac20a8baca7a2989ade411ff413592c8464124a96b0ce7dd0f6b83973aeb` |
| `libvitisnetp4drv.a` | `7b7dc0a5949b8956516880b4e4a726dd41fc224d8544d5ec6f6f4603e96877fb`（以前の版と同じ） |
| P4Runtime Server | `2477e288782a1284ae3c5ec883709c36930e832c0fb6dd75e7e4acc379ffe41b` |
| Kernel | `6.8.0-1035-xilinx-p4fab-rc52` #40、build ID `2650f0d75c881b07110a7f56332081704440b2fb` |
| BootFW | AMD公式1.07、`152f026f9ec0288e7231053d9ea1bca1dd48bcbc7a2e392918e8514bc115c40f` |
| License | Vivado Basic、VNP4とCAMはHardware Evaluation |

開発commitは、公開していない開発repositoryのもので、このrepositoryからは取得できない。tag `rc5.2`とこの組合せの関係は、[RELEASE.md](../../../RELEASE.md)「Source commitと検証済みbinary」にある。

## BuildとHost試験

| 項目 | 結果 |
|---|---|
| timing（setup、hold） | PASS（violation 0） |
| DRC error、配線error、debug core | 0 |
| P4Runtime ServerのQEMU回帰 | 120/120 |
| Host試験 | PASS |

## 実機

| 項目 | 新規導入（標準Ubuntu 24.04） | RC5.1からの移行 |
|---|---|---|
| platformの導入、1回だけの起動、既定にする、手入力なしの起動 | PASS | PASS |
| runtimeの標準install、P4Info、audit | PASS | PASS |
| 5入力の転送、CPU port双方向、統計21個の照合、timestamp | PASS | PASS |
| Exact tableの登録、変更、削除 | PASS | PASS |
| J10CのPAUSE受信による停止と再開 | PASS | PASS |
| GEM0、GEM1からのPAUSE送信（各1回の混雑、1,000 frame） | PASS | PASS |
| 自動load: Manual、Automatic | PASS（電源の入れ直しを含む） | PASS（再起動） |
| 起動直後に`manual`で取り消す | NOT RUN | PASS |
| 古いpackage（RC5.1）の拒否 | PASS | NOT RUN |
| 標準Ubuntuへのrollback、uninstall | PASS | NOT RUN |

BootFWの独自版から1.07への更新は、これらの試験より前に確認した。
