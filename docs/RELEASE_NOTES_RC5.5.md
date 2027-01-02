# RC5.5 release notes

P4のbuildとKR260へのinstallを、2つのcommandだけでできるようにした版である。**FPGA、P4、P4Runtime Serverの動作はRC5.4と同じ**である。実機で確認した（2027-01-02、[validation/rc5.5/](validation/rc5.5/README.md)）。

```bash
cp my_program.p4 p4/main.p4
make runtime-build            # P4FAB_RUNTIME_BUILD_PASS
make runtime-install          # P4FAB_RUNTIME_INSTALL_PASS
```

設定は`config/local.mk`に1回書く。手順の正本は[../RUNTIME_BUILD_PROCEDURE.md](../RUNTIME_BUILD_PROCEDURE.md)「標準の操作」である。

## `make runtime-build`

- Stage A、P4Runtime Server、TargetConfig、Stage Bを、順に実行する。P4、driver、Server、packageなどが同じbuildのものであることをSHA-256で照合し、すべて合ったときだけ`P4FAB_RUNTIME_BUILD_PASS`を表示する。
- 各段の結果を、入力fileの内容と設定で見分けて再利用する。変更がなければ何も作り直さず、設定やServerだけを変えたときは、必要な段だけをやり直す。P4を元に戻せば、前の完成品をそのまま使う。
- P4に誤りがあれば、P4 compilerの診断を、失敗を示す最後の行の直前にもう一度表示する。

## `make runtime-install`

- 今のP4、source、設定に対応する完成品だけをinstallする。なければ、KR260へ何も送らずに止まる。
- 転送の前に、KR260の同じpackage IDのreleaseを、読むだけで確認する。内容が違う、壊れている、所有者や権限が合わない、確認できない場合は、何も送らず、Serverも止めない。内容が違うときは、`P4FAB_PACKAGE_REVISION`に書く値を表示する。
- 転送後は、これまでと同じ標準install（`scripts/install_p4runtime.sh`）を1回だけ実行する。失敗しても、自動ではやり直さない。

## 直した問題

- `make runtime`に、完成済みpackageと違うTargetConfig、revision、`P4FAB_SOURCE_DATE_EPOCH`を指定したとき、古いpackageを残したまま正常終了することがあった。Stage Bをやり直すようにした。

## 互換性

| 項目 | RC5.4から |
|---|---|
| Linux platform（1段階目、tag `rc5.2`）、BootFW、FIT、QSPI | 更新しない。そのまま使う |
| RTL、標準のP4 source、hardware ABI、generation（`0x085E0001`）、統計ABI（`five-port-v2`） | 同じ |
| P4Runtime Server（patch 0001〜0028）、KR260で動くloader、installer | 同じ |
| runtime package、Server | RC5.4で作ったものをそのまま使える |
| 各段を1つずつ実行する手順 | そのまま使える |

## 知っておくこと

- package IDが含むのは5つの入力だけである。P4のコメントだけを変えたときなどは、IDが同じで内容の違うpackageになり、revisionを手で上げる必要がある。
- 内容が同じTargetConfigでも、生成し直すとkey順が変わり、package IDが変わることがある。
- installのたびに、KR260の`/tmp`に約87 MBのstaging directoryが残る。空きの確認と、消してよいものは[../KNOWN_LIMITATIONS.md](../KNOWN_LIMITATIONS.md)「構成と運用」にある。

## 変わらないこと

- sourceだけを配布する。Vivado 2026.1とVNP4 2.5のlicenseは利用者が用意する。
- VNP4の評価licenseで作ったFPGAは、load後およそ48時間で転送が止まることがある。
- 非DFX版である。
