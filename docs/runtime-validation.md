# Runtime validation

この文書は、現行のP4Fab runtime package（`p4/main.p4`、`forwarding` table）を
KR260へinstallした後の最小確認事項と、実機で確認済みのpacket acceptanceを示します。
throughput、saturation、endurance testではありません。

## 接続とport encoding

```text
KR260 J10A       <----> Host j10a
KR260 J10B       <----> Host j10b
KR260 J10C/J10D  <----> Hostの対応port
KR260 CPU port   =      eth2
KR260 management =      USB Ethernet（MGMT_IFACEで指定）

egress_port:
  0x001 = J10A
  0x002 = J10B
  0x004 = J10C
  0x008 = J10D
  0x100 = CPU port eth2
  0x000 = drop
```

管理SSHはUSB Ethernetを使用します（`docs/prerequisites.md`、`RUNTIME.md`「USB管理interfaceの指定」）。
`eth0`と`eth1`はP4 datapath用のGEMで、管理には使えません。platform割当ては`GEM0=J10D/eth0`、`GEM1=J10C/eth1`、
`GEM2=P4Fab CPU port/eth2`、`GEM3=未使用`です。

J10A/J10Bの対向には1000BASE-T Full Duplex capable peerが必要です。PHY Auto
NegotiationはPAUSE capabilityをadvertiseし、1000/full成立後のPAUSE control frameは
verilog-ethernet MACが終端・生成します。10/100またはhalf-duplexは未対応です。

## Runtime packageの確認

標準install（`RUNTIME.md`）は、同じpackageのbitstream、P4Info、generated driver対応table toolを
KR260へ配置し、FPGA Managerが`operating`となり`eth2`を復元した後にだけ`current`を
atomicに切り替えます。`generation_id`はruntime bitstream（`p4fab_kr260.bit.bin`）のSHA-256です。
`package_id`は、bitstream、P4Info、`main.json`、TargetConfig、hardware ABI descriptorのSHA-256から
決まる別の値です（`RUNTIME.md`「稼働中のruntimeの識別」）。

install後はKR260で次を確認します。

```bash
readlink "$HOME/p4fab-runtime/current"
cd "$HOME/p4fab-runtime/current"
sha256sum --check --strict SHA256SUMS
cat /sys/class/fpga_manager/fpga0/state
ip -br link show eth2
```

期待値は、`current`が`releases/<package_id>`を指すこと、全hashが`OK`、
FPGA Managerが`operating`、`eth2`がinstall前のadministrative stateへ復元されて
いることです。

load前には既存known-good BootFW/FIT/DTBから正常bootしていることを確認します。
runtime load手順はそれらを変更しません。load後にFPGA ManagerまたはPL datapathが
回復しない場合はUSB SSHまたはUARTで状態を保存し、`RUNTIME.md`「Recovery」に従います。BootFW A/B imageの書換えやvalidationはruntime load手順に含みません。

## Statistics utility

5ポートruntimeはstatistics MMIO `0xA0100000-0xA0100FFF`とsource-built
`p4fab-stats`、`statistics-abi.env`を含む。恒久register仕様は
[statistics-abi.md](statistics-abi.md)を参照する。`show`の表示例、`port_mask`との対応、計数位置もそこに示す。

```bash
sudo "$HOME/p4fab-runtime/current/p4fab-stats" clear
sudo "$HOME/p4fab-runtime/current/p4fab-stats" show
sudo "$HOME/p4fab-runtime/current/p4fab-stats" -c show
sudo "$HOME/p4fab-runtime/current/p4fab-stats" -n show
"$HOME/p4fab-runtime/current/p4fab-stats" --abi
```

`clear`はliveだけをclearする。通常`show`はSNAPSHOTして固定shadowを表示し、`-c show`は
現在区間をSNAPSHOTし、同じclock edgeで次の区間を始める（RC5.6以降）。`-n show`はCONTROLへwriteせず最後のshadowを
読む。software CLEARではshadowは変化しない。`-c -n show`はusage errorである。

全64-bit counterは固定shadowのLOW/HIGHから再構成するためhigh-low-high retryは不要である。
正確な測定開始では`traffic stop -> pipeline drain -> clear -> traffic start`とし、traffic burst後に
drainを待って`show`または`-c show`する。

trafficを流したまま区間ごとに計測するときは、`-c show`を繰り返す。各区間の値と最後の`show`の値を足すと、全eventの数になる。

```bash
while sleep 10; do date; sudo "$HOME/p4fab-runtime/current/p4fab-stats" -c show; done
```

同時に別のprocessから`show`や`clear`を実行しないこと。RC5.5以前のFPGAでは、区間の切替えで取りこぼすことがある。

`scripts/verify_runtime_statistics.sh RUNTIME_DIRECTORY`はpackageの`SHA256SUMS`、
tool/metadata identity、5ポートmapping、22-counter ABI、runtime manifestをまとめて検証する。

## Generated table configuration

`table_info`はMMIOを行わず、binaryへlinkされたgenerated TargetConfigを表示します。
root権限は不要です。

```bash
"$HOME/p4fab-runtime/current/table_info"
```

現在のP4 programでは次を表示します。

```text
VNP4 physical base: 0xa0000000
Platform aperture:  0x00100000
Generated aperture: 0x00100000
Table count: 1

[0]
name:          forwarding
mode:          TINY_BCAM
local base:    0x00000000
local high:    0x000fffff
local range:   0x00100000
physical base: 0xa0000000
physical high: 0xa00fffff
```

`table_reset`はgenerated table list内の全table entryを破棄する操作です。標準installはServerの
起動前にこれを実行します。driverのshadow stateはprocessごとに持つため、P4Runtime Serverの稼働中には
実行せず、entryの削除はP4Runtimeで行ってください。

```bash
sudo "$HOME/p4fab-runtime/current/table_reset"
```

現在の1-table構成では`TargetInit`によるlocal `0x0008`のreadと、`forwarding`のresetに
よるlocal `0x0000`への`0x00000004`（`DELETE_ALL`）writeが発生します。成功条件は
AMD APIの成功だけでなく、toolが表示するMMIO `errors=0`かつ`rejected=0`です。

packageには`table_api_test`も入っていますが、以前の版のP4専用で、table名`l2_fwd`とaction名
`set_egress_port`を固定で使います。現行P4にはどちらも無いため、sourceからは失敗すると判断できます。
**現行packageの確認には使わないでください。** `tools/table_runtime/README.md`の`table_api_test`の説明も
以前の版のものです。table操作の確認には、P4Runtime用の`p4runtime/client/examples/rc5_forwarding.py`を
使います（`p4runtime/client/README.md`）。

## 現在のrouting contract

`p4/main.p4`の`forwarding` table（P4Info名`RecircRegisterCounterProcessing.forwarding`）は、
Ethernet destination MACをkeyとするexact-match tableで、16-entry `TINY_BCAM`です。

```text
EtherType 0x88B5のframe:
  table hit  -> forward(bit<9> port_mask) -> port_maskの全portへ出力
             -> drop()                    -> egress_port = 0（破棄）
             -> default_to_j10b()         -> J10B（0x002）
  table miss -> default action = default_to_j10b() -> J10B（0x002）
その他のEtherType:
  tableを参照しない -> egress_port = 0（破棄）
```

- **table missはdropではなくJ10Bへの転送です。** 破棄したいときは`drop` actionのentryを登録します。
- `port_mask`は宛先の集合です。例: `0x001`=J10A、`0x002`=J10B、`0x004`=J10C、`0x008`=J10D、
  `0x100`=CPU、`0x00e`=J10B/J10C/J10Dへのmulticast、`0x086`=J10B/J10Cと再循環。
- P4Runtimeでは、48-bitのMACと9-bitの`port_mask`を指定します（操作例は`rc5_forwarding.py`）。
- `EtherType 0x88B5`のframeでは、P4が**frame offset 14〜29（EtherTypeの直後16 byte）をmetadataで上書き**します。
  順に`ingress_port`、`egress_port`、`recirc_count`、`packet_length`（各16-bit）、`ingress_timestamp`（64-bit）です。
  試験用の連番や照合用dataは、offset 30以降に置いてください。
- 次の動作はRegisterで変わります。通常転送の確認は、Registerが初期値0の状態で行ってください。
  - `loop_register`: 無制限Recirculation。DA `02:04:f6:00:00:c1`（J10Cから入力）がSTART、
    `02:04:f6:00:00:d1`（J10Dから入力）がSTOP、`02:04:f6:00:00:a1`がloop対象です。通常試験のDAに使わないでください。
  - `header_register`: 0以外にすると、8-byte headerが挿入されます。
  - `addend_register`: 0以外にすると、metadataの`recirc_count`に加算されます。

TinyBCAM driverのshadow stateはprocess-localで、`TargetInit()`は既存hardware entryから
shadow stateを再構築しません。contextを失った場合のrecoveryは、標準installのやり直しです。

## 実機確認済みpacket acceptance（2026-12-26。RC5.2と同じ`bit.bin`で確認。RC5.3以降の結果は[validation/rc5.3/](validation/rc5.3/README.md)、[validation/rc5.4/](validation/rc5.4/README.md)、[validation/rc5.5/](validation/rc5.5/README.md)）

| 試験 | 設定 / 経路 | 結果 |
| --- | --- | --- |
| Table miss（default） | table空、J10A/J10B/J10C/J10D/CPU → J10B | 各20/20、全byte照合 |
| Physical → CPU | `forward(0x100)`、J10A → `eth2` | 20/20 |
| Physical → physical | `forward(0x004)`、J10A → J10C | 100/100 |
| MODIFY | 同じkeyを`forward(0x008)`へ変更、J10A → J10D | 100/100 |
| Drop | 同じkeyを`drop()`へ変更 | 出力0、`p4_drop_packets` +100 |
| DELETE | entry削除後、default → J10B | 100/100 |
| Multicast | `forward(0x00e)`、J10A → J10B/J10C/J10D | 各20/20 |

検証したidentityと、ほかの試験（PAUSE RX、Register/Counter、Recirculation、warm reboot）は
[HARDWARE_VALIDATION.md](../HARDWARE_VALIDATION.md)、検証していない項目は[KNOWN_LIMITATIONS.md](../KNOWN_LIMITATIONS.md)を参照してください。

## Frame生成とcaptureの注意

DAを指定できるsenderは`tools/send_l2_test_frame.py`です。Linux `AF_PACKET` RAW socketを
使用し、DA、frame length、送信数を指定します。

```bash
sudo python3 tools/send_l2_test_frame.py \
  j10a 02:04:f6:00:00:01 100 1
```

SAは送信interface自身、既定EtherTypeは`0x88b5`、payloadは`00 01 02 ...`の反復です。
受信frameのoffset 14〜29はmetadataに置き換わるので、内容の照合はoffset 30以降で行います。
table空ならJ10Bに届きます。別のportで受けるときは、先にそのDAのentryを登録してください。
受信側の`tcpdump`が`listening on ...`となったことを確認してから送信します。

既存の`tools/send_raw_frames.py`もLinux `AF_PACKET` RAW socketからframeを送ります。

```bash
sudo python3 tools/send_raw_frames.py INTERFACE FRAME_LENGTH [COUNT]
```

`FRAME_LENGTH`はEthernet headerを含み、MACが付加する4-byte FCSを含みません。
EtherTypeは`0x88b5`、source MACは送信interface自身、destination MACはbroadcast固定です。
tableが空なら、broadcastもtable missとしてJ10Bへ転送されます。

captureはpacket送信前に`tcpdump`を起動し、`listening on ...`を確認してから送信します。
終了はControl-C（SIGINT）で行い、終了統計のkernel dropとmatching frame countを確認します。ambient trafficとは
DA、SA、EtherType、length、payloadで区別してください。

CPU portへ送るunknown EtherType frameでは、packet-socket consumerがない場合に
Linuxの`rx_dropped`が増えることがあります。`tcpdump`がframeをconsumeした試験では
完全なframeを受信しkernel dropはありませんでした。`rx_dropped`だけをPL datapathの
pass/fail判定に使用しないでください。
