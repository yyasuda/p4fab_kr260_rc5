# Known limitations（RC5.5、非DFX）

## 検証していない項目

RC5.5の実機試験（2027-01-02）は、`make runtime-build`と`make runtime-install`の操作と、導入後の代表機能の試験である。FPGAの設計とP4Runtime ServerはRC5.4と同じなので、既存機能の試験は繰り返していない。RC5.4の実機試験（2027-01-01）は、P4Runtime Serverの変更と、既存機能の代表条件の試験である。FPGAの設計はRC5.3と同じで、RC5.3の実機試験はRecirculationと既存機能の代表条件の試験だった。Linux platformはRC5.2と同じなので、導入と起動の試験は繰り返していない。次の項目は確認していない。

| 項目 | 状態 |
|---|---|
| 工場出荷時のBootFWからの1.07への更新 | 未確認。以前の独自BootFWからの更新は確認済み |
| RC5.1から移行した機体での、標準Ubuntuへのrollbackとuninstall | 未確認。新規導入した機体では確認済み |
| RC5.1から移行した機体の、電源を入れ直した起動 | 未確認。再起動は確認済み |
| FPGA load自体の失敗 | 模擬環境だけで確認 |
| 48時間を超える稼働 | 未確認 |
| 長時間・高負荷のPAUSEと無損失、最大性能 | 未評価 |
| PL内部へのbackpressure伝播 | INCONCLUSIVE（直接観測できない） |
| PAUSE、Register、P4 Counter、Multicast、Recirculation | RC5.5では再試験していない（NOT RUN）。RC5.4の実機結果を継承 |
| LPM、Ternary、Optional | RC5の実機結果を継承。RC5.4のServerでは、実機で再試験していない（NOT RUN）。Hostで、応答とMMIOアクセスの列がRC5.3のServerと一致した |
| Range（TCAM） | RC5より前のServerで64件を確認。RC5以降では再試験していない（NOT RUN）。Hostでの比較は上と同じ |
| tag `rc5.5`のcommitから作り直したbinary | 実機では未確認。検証に使ったbinaryとの差は、文書だけ（[RELEASE.md](RELEASE.md)） |
| 何もない状態からの`make runtime-build`を、依存sourceのnetwork取得まで含めて通しで実行すること | 未確認。Stage Aからの通しのbuild（取得済みのsourceを使用）と、network取得を使うServer以降のbuildは、別々に確認した |
| 破損や権限の問題がある`~/p4fab-runtime`に対する`make runtime-install`の拒否 | Hostの模擬環境だけで確認。実機では、同じpackage IDで内容が違う場合だけを確認 |
| RC5.3、RC5.4、RC5.5での電源を入れ直した起動、自動load | 未確認。RC5.2では確認済み |
| 自動更新を有効にした長期運用 | 未確認 |
| DFX | RC5.xの検証範囲外 |

標準Ubuntu（P4Fabの導入前）の起動が、21回中1回、途中で止まったことがある。原因は分かっていない。復旧方法は1段階目の`docs/RECOVERY.md`にある。

## Recirculation

- **無損失は保証しない。** 再循環用のbuffer（Recirc store）は3 bankだけの小さなものである。空きがなければ、待たずに再循環をやめる。ほかに有効な宛先があれば、そこへの転送は続ける。Recirculationだけを指定したframeは破棄する（`P4FAB_SPEC.md` §4.3）。
- 装置全体で再循環中のframeが常に2個以下なら、空き不足によるdropは起きない。3個以上では、dropが起きる可能性がある。同時に再循環する数は、P4またはcontrol planeで管理する。
- `recirc_drop_packets`は、空き不足と回数上限（`recirc_count=254`）で再循環を拒否した回数の合計である。内訳と、どのframeを拒否したかは記録しない。同時に2個以下でも、回数上限まで再循環するframeがあれば増える。
- 宛先がRecirculationだけのframeは、最後まで再循環したことを外部portから観測できない。実機では、転送が停止しないことと`recirc_drop_packets`の増分だけを確かめた。
- Recirc storeは、格納した順ではなくbank番号の小さい順に再投入する。再循環中のframeの順序が入れ替わることがある。特定のframeが長く待たされる可能性は、評価していない。

### RC5.2までの転送停止（RC5.3で対策済み）

RC5.2では、複数のframeを同時に再循環させると、**全portの転送が停止することがある**。標準の`p4/main.p4`で、128 byteのframe 4個をmask `0x082`で再循環させたときに、実機で確認した。停止中もP4Runtime Server、FPGA Manager、GEMの状態は正常に見え、FPGAの再loadで復旧する。

原因は、Recirc storeの空きを待つframeが、空きを作るための再投入を妨げる循環待ちである。RC5.3では空きを待たないようにした。同じ条件を含む実機試験で、停止は起きていない（[docs/validation/rc5.3/](docs/validation/rc5.3/README.md)）。**RC5.2を使っている場合は、RC5.3へ入れ替えること。** 作成済みのRC5.2のpackageは直らない。

この対策が除くのは、Recirc storeの空き待ちによる停止である。system全体に、ほかの原因による停止がないことを保証するものではない。

## VNP4 Hardware Evaluation license

- 評価licenseでIPを作ると、Vivadoが次の警告を出す。

  ```text
  WARNING: [xilinx.com:ip:vitis_net_p4:2.5-0] vitis_net_p4_core: License 'sdnet_p4@2026.06' detected as EVALUATION license. Any bitstream generated using this license will be disabled after a period of 48 hours.
  ```

- 実機でも、FPGA loadから約48時間で、制御側が動いたまま転送だけが止まり、再loadで復旧した例がある。停止の仕組みと、時間の正確な起点は確かめていない。
- 長時間の運用には、正規licenseでの作り直しが必要である。自動loadでは防げない。
- この制限はVNP4 IPのもので、Vivado本体のlicenseとは別である。

## RC5・RC5.1のpackage

packageの中の`p4fab-load`と`load.sh`を直接実行すると、合わないFPGAがloadされることがある。**実行しないこと。** RC5.2以降では直したが、作成済みの古いpackageは直らない。詳細は[docs/RELEASE_NOTES_RC5.2.md](docs/RELEASE_NOTES_RC5.2.md)。

## 機能

- J10A〜J10Dは1 Gb/s Full Duplexだけに対応する。PAUSEはIEEE 802.3x classic PAUSEだけで、PFCには対応しない。
- table match typeごとの検証範囲は`P4FAB_SPEC.md` §8に限る。混在構成などは未検証である。
- Registerは`P4FAB_SPEC.md` §7の記述patternに従う。高負荷・同時アクセス時の挙動は未検証である。
- P4Runtime Serverは、`SetForwardingPipelineConfig`、PacketIn/PacketOut、Meter、runtimeでのdefault action変更、`varbit`に対応しない。P4Runtimeの全機能は実装していない。
- RC5.3までのP4Runtime Serverは、table、register、counterが1つもないP4では起動しない。RC5.4で直した（[docs/RELEASE_NOTES_RC5.4.md](docs/RELEASE_NOTES_RC5.4.md)）。
- p4runtime-shellの依存固定は、CPython 3.10.12 / Linux x86_64で確認した。

## 構成と運用

- 1段階目のplatform（version `rc5.2`、kernel `6.8.0-1035-xilinx-p4fab-rc52`）と、AMD標準BootFW 1.07だけを対象とする。
- J10C（GEM1）とJ10D（GEM0）はP4の転送用で、通常のLinux networkには使えない。管理にはUSB Ethernetを使う。
- FPGAの内容は再起動で消える。毎回標準手順で導入するか、自動loadを有効にする（`RUNTIME.md`）。
- **FPGAをloadする前に、`audit.sh`、`p4fab-stats`、PL addressへの`devmem`を実行しないこと。** bus errorになる。
- `ethtool eth0`／`eth1`は`No data available`を返す。linkはcarrierと`operstate`で確認する。
- 標準installのたびに、KR260の`/tmp`にstaging directoryが残る（実測で約87 MB。大半はServerのbinary）。`~/p4fab-runtime/servers/`にも、SHA-256の違うServerごとに約87 MB増える。Serverは、buildする場所やdriverが変わるとSHA-256が変わる。自動では消えないので、繰り返しinstallするときは`df -h /tmp "$HOME"`で空きを確かめる。
  - 消してよいのは、**installが成功した後の、自分が作ったstaging directoryだけ**である。installの表示の`target=`の後ろにあるpathと一致することを確かめる。
  - `~/p4fab-runtime`の中は、稼働中のもの（`current`が指すpackageと、そのServer、YAML）、戻すときに使うもの、自動loadで使うものを消さない。区別がつかなければ、何も消さない。
- TargetConfigは、内容が同じでも、生成のたびに`ActionList`のkey順が変わることがある。そのときはpackage IDも変わる。完成品を再利用する間は変わらない（[RELEASE.md](RELEASE.md)「identityと機能の同一性」）。
- Generation IDは手動の値で、P4 source固有のIDではない。packageの区別にはpackage IDを使う。
- JTAGによる内部波形の観測はできない（ILAは入っていない）。
