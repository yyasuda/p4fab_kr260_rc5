# RC5.3 qualification evidence（非DFX）

実機検証: 2027-01-01。**代表条件での結果で、全機能の検証ではない。** log、pcapなどの生の証跡は配布しない。検証していない項目は[KNOWN_LIMITATIONS.md](../../../KNOWN_LIMITATIONS.md)にある。

## 検証した組合せ

内部でbuildしたもので、配布物ではない。利用者のbuildとは値が一致しないことがある（[RELEASE.md](../../../RELEASE.md)「identityと機能の同一性」）。

| 項目 | 値 |
|---|---|
| Source（2段階目） | 開発commit `ee1cffdae55cd7c6c2528535555553ae170e9deb`、tree `b711e4002e5ac12df4e56cbcad666c9c288e75c7` |
| Runtime package | `b5bd5ec42db7d5a849636d77aab3ccd2363863f88576c067a9e26c1d7d1240f8-r10` |
| `p4fab_kr260.bit.bin` | `46b78d315ed00106269ddbdb05bd90d9fe6e3bc52aba94c1477400b5539ddb60` |
| `p4fab-stats` | `e713dcb9fbed2ae510a5520080c0b4c4b0559ed28a127a16175ef1dfce746c0a` |
| 統計ABI | `five-port-v2`、22 counter |
| P4Info | `b0866b81356bb63b5e9ae411c551c180ffbdbe46fe624b4ab91345a5d9e51926`（RC5.2と同じ） |
| TargetConfig | `6537ac20a8baca7a2989ade411ff413592c8464124a96b0ce7dd0f6b83973aeb`（RC5.2と同じ） |
| `libvitisnetp4drv.a` | `7b7dc0a5949b8956516880b4e4a726dd41fc224d8544d5ec6f6f4603e96877fb`（RC5.2と同じ） |
| P4Runtime Server | `2477e288782a1284ae3c5ec883709c36930e832c0fb6dd75e7e4acc379ffe41b`（RC5.2と同じ） |
| Linux platform、kernel、BootFW | RC5.2と同じ（[../rc5.2/](../rc5.2/README.md)） |
| License | Vivado Basic、VNP4とCAMはHardware Evaluation |

開発commitは、公開していない開発repositoryのもので、このrepositoryからは取得できない。tag `rc5.3`との関係は、[RELEASE.md](../../../RELEASE.md)「Source commitと検証済みbinary」にある。

## BuildとHost試験

| 項目 | 結果 |
|---|---|
| timing（setup、hold） | PASS（violation 0） |
| DRC error、配線error、debug core | 0 |
| P4生成後の検査（106 bit metadataの配置を含む） | PASS |
| 統計RTL、bitstream、`p4fab-stats`の対応 | PASS |
| Host試験 | PASS |

## Recirculationのsimulation

RC5.2の方式で停止した6条件を含む閉ループの50条件が、すべて最後まで進んだ。投入した全frameについて、終わり方（回数上限、空き不足、STOP後の離脱、abort）の合計が投入数と一致した。`recirc_drop_packets`は、どの条件でも、回数上限と空き不足で終わったframe数の和と一致した。

## 実機

| 項目 | 結果 |
|---|---|
| 5入力の転送、CPU port双方向、Multicast、22 counterの照合、timestamp | PASS |
| `recirc_drop_packets`の初期値、snapshot、clear、P4 dropとの分離 | PASS |
| 再循環するframeが2個以下: 全周回の出力、空き不足のdropなし、`recirc_drop_packets`は1 frameにつき1増える | PASS |
| 3個以上（RC5.2で停止した条件を含む）: 停止せず、回数上限と空き不足で終わったframe数の和が、`recirc_drop_packets`の増分と一致 | PASS |
| 上の主な条件の繰返し（5条件、各20回） | PASS |
| 物理port、CPU port、MulticastとRecirculationの同時指定 | PASS |
| 無制限Recirculation: 1個、複数、通常転送との混在、STOP後の離脱。`recirc_drop_packets`は空き不足の分だけ増える | PASS |
| 多数の再循環中の、別portの通常転送（欠落0） | PASS |
| J10CのPAUSE中と混雑中の再循環、解除後の回復 | PASS |
| Exact tableの登録、変更、削除、PAUSE受信、GEM0・GEM1からのPAUSE送信 | PASS |
| J10C、J10DのLink DOWN中の再循環と、復帰後の転送 | PASS |
| RC5.2へ戻し、もう一度RC5.3を入れる（標準install） | PASS（`recirc_drop_packets`の計数条件だけが違う、以前のbuildで確認） |
| 宛先がRecirculationだけのframeの正常終了 | **INCONCLUSIVE**（外部portから観測できない。停止しないことと、`recirc_drop_packets`が1 frameにつき1増えることは確認した） |
| 電源の入れ直し、自動load、48時間を超える稼働 | NOT RUN |
