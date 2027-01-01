# RC5.4 qualification evidence（非DFX）

実機検証: 2027-01-01。**代表条件での結果で、全機能の検証ではない。** log、pcapなどの生の証跡は配布しない。検証していない項目は[KNOWN_LIMITATIONS.md](../../../KNOWN_LIMITATIONS.md)にある。

RC5.4で変わったのはP4Runtime Serverだけなので、Serverを通る機能を中心に確認した。FPGAとLinux platformの検証は、RC5.3（[../rc5.3/](../rc5.3/README.md)）とRC5.2（[../rc5.2/](../rc5.2/README.md)）の結果を引き継ぐ。

## 検証した組合せ

内部でbuildしたもので、配布物ではない。同じsourceでも、Serverのbinaryはbuildするdirectoryで変わる（[RELEASE.md](../../../RELEASE.md)「identityと機能の同一性」）。

| 項目 | 値 |
|---|---|
| Server source | commit `5731432683095a066437d3acc6dfe219a69d376e`。upstream `e26eb33ad186cd580a5004e09b87d06f26ceb7c8`にpatch 0001〜0028、PATCHED_TREE `7d43b97a82a40c82805d0f1ee4e519124396d5e8` |
| `PATCHES.sha256` | `6bf06ac2eeba146fda3fbce1dcc72f15fe6419dc4b2fbc89fef1227702967a22` |
| License | Vivado Basic、VNP4とCAMはHardware Evaluation |

| 組 | A: 標準のP4 | B: tableのないP4 |
|---|---|---|
| P4 | `p4/main.p4` | J10AとJ10Bの間だけを転送する試験用P4（table、register、counterは0件。このrepositoryには入れていない）。SHA-256 `b52ebaa84ec6f170b40d06fe77276cc9df4e7b4ff8f08cb8da3961a62500cd7b` |
| Runtime package | RC5.3の検証で使ったもの。`b5bd5ec42db7d5a849636d77aab3ccd2363863f88576c067a9e26c1d7d1240f8-r10` | tag `rc5.3`のsourceからbuild。`1a56f05b38b8fe046d461164bcea0afb630b77ecf3c1e80e3b51538784e998f9-r10` |
| `p4fab_kr260.bit.bin` | `46b78d315ed00106269ddbdb05bd90d9fe6e3bc52aba94c1477400b5539ddb60` | `97be89b07d3750e72f2b583119d17947cbe14365d9ce394712e7aa38cbb511b6` |
| `libvitisnetp4drv.a` | `7b7dc0a5949b8956516880b4e4a726dd41fc224d8544d5ec6f6f4603e96877fb` | `921b28f4afcf7c38039eda4521fb1f702fa0e72eb3ca602a591d6716ba7bb8bd` |
| P4Runtime Server | `19e18e864116aee76ba14a306f7d3aafe586a3967c2410d107f0ac9388891752` | `0474f95030280f5d43fe11cbdafb8c4a3c53b018e579d6960579d0ff9869df2c` |

tag `rc5.4`と上のcommitとの差は、文書だけである（[RELEASE.md](../../../RELEASE.md)「Source commitと検証済みbinary」）。

## Host試験

| 項目 | 結果 |
|---|---|
| QEMUでのServer回帰125件（既存120件、追加5件）、driver 3種類 | PASS |
| 修正だけを外した対照で、追加した試験が失敗すること | PASS |
| Bの組合せでの起動、P4Runtimeの41項目、MMIOアクセス0回 | PASS |
| RC5.3のServerとの比較（Exact 2種類、LPM、Ternary、Range、Optional、Register、Counterのpackage）で、応答とMMIOアクセスの列が一致 | PASS |
| TargetConfigの再生成（AはRC5.3と内容が同じ） | PASS |
| installerのHost試験 | PASS |

比較に使ったMMIOは模擬のもので、hardwareの動作は再現しない。

## 実機

| 組 | 項目 | 結果 |
|---|---|---|
| B | 標準install、Serverの起動、P4Runtimeの41項目。Serverのlogに記録されたMMIOアクセスは0回 | PASS |
| B | J10AとJ10Bの間のARPとping（両方向、1514 byteのframeを含む60回、欠落0） | PASS |
| B | 5入力からのraw Ethernet（60、98、1514 byte）。全byteと22 counterの照合 | PASS |
| A | 標準install、Exact tableの登録、読出し、変更、削除と、各操作後の転送 | PASS |
| A | Register 16セル、Counter 12セルの書込みと読出し | PASS |
| A | 5入力の転送、CPU port双方向、PAUSEの受信と送信 | PASS |
| A | Multicast、有限のRecirculation、STOPで終わる無制限Recirculation（30条件） | PASS |
| A | RC5.3のServerへ戻した後の、識別値と転送 | PASS |
| — | LPM、Ternary、Range、Optional | NOT RUN（Hostでの新旧比較で代替） |
| — | tag `rc5.4`のcommitから作り直したbinary | NOT RUN |
| — | 電源の入れ直し、自動load、48時間を超える稼働 | NOT RUN |

- Aの最初のinstallは、読み取り専用のpackage directoryを渡した作業側の誤りで失敗し、Serverは起動しなかった。その直後に続けて走った試験は無効とし、判定に使っていない。上の結果は、手順を直した後の試験のものである。
- Aの試験中のServerのlogは、RC5.3のServerへ戻したときに上書きされ、残っていない。判定は、試験側の記録（応答、受信frame、counter）による。
