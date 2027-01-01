# Known limitations（RC5.2、非DFX）

## 検証していない項目

RC5.2の実機試験（2026-12-28）は代表条件の試験である。次の項目は確認していない。

| 項目 | 状態 |
|---|---|
| 工場出荷時のBootFWからの1.07への更新 | 未確認。以前の独自BootFWからの更新は確認済み |
| RC5.1から移行した機体での、標準Ubuntuへのrollbackとuninstall | 未確認。新規導入した機体では確認済み |
| RC5.1から移行した機体の、電源を入れ直した起動 | 未確認。再起動は確認済み |
| FPGA load自体の失敗 | 模擬環境だけで確認 |
| 48時間を超える稼働 | 未確認 |
| 長時間・高負荷のPAUSEと無損失、最大性能 | 未評価 |
| PL内部へのbackpressure伝播 | INCONCLUSIVE（直接観測できない） |
| LPM、Ternary、Optional | RC5の実機結果を継承（Serverのsourceは同じ） |
| Range（TCAM） | RC5より前のServerで64件を確認。RC5以降では再試験していない |
| 有限・無制限Recirculation、Register、Counterの詳細試験 | RC5.1の実機結果を継承（`bit.bin`とServerのsourceは同じ） |
| 自動更新を有効にした長期運用 | 未確認 |
| DFX | RC5.xの検証範囲外 |

標準Ubuntu（P4Fabの導入前）の起動が、21回中1回、途中で止まったことがある。原因は分かっていない。復旧方法は1段階目の`docs/RECOVERY.md`にある。

## 複数frameの同時Recirculationによる転送停止

複数のframeを同時に再循環（egress maskのbit 7、`0x080`）させると、**全portの転送が停止することがある**。原因は調査中である。

- 標準の`p4/main.p4`で、128 byteのframe 4個を間隔を空けずに送り、mask `0x082`（J10BとRecirculation）で再循環させたときに、停止を確認した。同じ条件の1、2、3個では停止しなかった（各1回の試験）。
- 発生する条件は、frame長やほかのtrafficにも依存する可能性がある。**安全に同時再循環できるframe数は確定していない。** 3個以下なら安全という意味ではない。
- 停止中も、P4Runtime Server、FPGA Manager、GEMの状態は正常に見える。時間をおいても回復しなかった。
- FPGAを標準手順で再loadすると復旧することを確認した（`RUNTIME.md`）。
- 再循環するframeが同時に1個だけの試験では、この停止は起きていない。再循環を使わない転送での発生は確認していない。

## VNP4 Hardware Evaluation license

- 評価licenseでIPを作ると、Vivadoが次の警告を出す。

  ```text
  WARNING: [xilinx.com:ip:vitis_net_p4:2.5-0] vitis_net_p4_core: License 'sdnet_p4@2026.06' detected as EVALUATION license. Any bitstream generated using this license will be disabled after a period of 48 hours.
  ```

- 実機でも、FPGA loadから約48時間で、制御側が動いたまま転送だけが止まり、再loadで復旧した例がある。停止の仕組みと、時間の正確な起点は確かめていない。
- 長時間の運用には、正規licenseでの作り直しが必要である。自動loadでは防げない。
- この制限はVNP4 IPのもので、Vivado本体のlicenseとは別である。

## RC5・RC5.1のpackage

packageの中の`p4fab-load`と`load.sh`を直接実行すると、合わないFPGAがloadされることがある。**実行しないこと。** RC5.2では直したが、作成済みの古いpackageは直らない。詳細は[docs/RELEASE_NOTES_RC5.2.md](docs/RELEASE_NOTES_RC5.2.md)。

## 機能

- J10A〜J10Dは1 Gb/s Full Duplexだけに対応する。PAUSEはIEEE 802.3x classic PAUSEだけで、PFCには対応しない。
- table match typeごとの検証範囲は`P4FAB_SPEC.md` §8に限る。混在構成などは未検証である。
- Registerは`P4FAB_SPEC.md` §7の記述patternに従う。高負荷・同時アクセス時の挙動は未検証である。
- P4Runtime Serverは、`SetForwardingPipelineConfig`、PacketIn/PacketOut、Meter、runtimeでのdefault action変更、`varbit`に対応しない。P4Runtimeの全機能は実装していない。
- p4runtime-shellの依存固定は、CPython 3.10.12 / Linux x86_64で確認した。

## 構成と運用

- 1段階目のplatform（version `rc5.2`、kernel `6.8.0-1035-xilinx-p4fab-rc52`）と、AMD標準BootFW 1.07だけを対象とする。
- J10C（GEM1）とJ10D（GEM0）はP4の転送用で、通常のLinux networkには使えない。管理にはUSB Ethernetを使う。
- FPGAの内容は再起動で消える。毎回標準手順で導入するか、自動loadを有効にする（`RUNTIME.md`）。
- **FPGAをloadする前に、`audit.sh`、`p4fab-stats`、PL addressへの`devmem`を実行しないこと。** bus errorになる。
- `ethtool eth0`／`eth1`は`No data available`を返す。linkはcarrierと`operstate`で確認する。
- 標準installのstaging directoryは自動では消えない。
- Generation IDは手動の値で、P4 source固有のIDではない。packageの区別にはpackage IDを使う。
- JTAGによる内部波形の観測はできない（ILAは入っていない）。
