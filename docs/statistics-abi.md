# P4Fab statistics ABI

P4Fab infrastructure statisticsの恒久ABIを示す。
P4 counter externではなく、packet fabric自身の観測機能である。

## Counter semantics

statistics slotは`0=J10B / 1=J10A / 2=CPU-GEM2 / 3=J10C-GEM1 / 4=J10D-GEM0`である。各portは64-bitの
`ingress_packets`、`ingress_bytes`、`egress_packets`、`egress_bytes`を持ち、globalに
64-bitの`p4_drop_packets`と`recirc_drop_packets`を持つ。構造は将来のport追加に対応する。CPU/GEM2も物理portと同じ4 counterを持つ。

P4の`port_mask`、statistics slot、旧fabric IDは別の番号である。利用者が使うのは`port_mask`で、slotとfabric IDは
CSR配置とABI定義（`statistics-abi.env`）のための内部値である。

| Port（表示順） | `port_mask` | slot | CSR bank | fabric ID（ABI定義の旧値） |
|---|---:|---:|---:|---:|
| J10A | `0x001` | 1 | `0x040` | 1 |
| J10B | `0x002` | 0 | `0x020` | 0 |
| J10C/GEM1 | `0x004` | 3 | `0x080` | 2 |
| J10D/GEM0 | `0x008` | 4 | `0x0a0` | 3 |
| CPU/GEM2 | `0x100` | 2 | `0x060` | 7 |

再循環したframeはingressへ再計数されず、Recircへのcopyはegressに計数されない。Recirculation（`0x080`）の
専用counterは、再循環の要求を拒否した回数の`recirc_drop_packets`だけである。

計数位置と意味:

- ingress packet: MUX SIの`TVALID && TREADY && TLAST`
- ingress byte: 同じeventで既存`packet_length`を加算。FCSを含まないAXIS body長
- egress packet: Atomic Multicast controllerのcommit。全宛先のTX storeへの格納が完了したとき、宛先portごとに1回
- egress byte: 同じcommitで、格納中に`popcount(TKEEP)`を積算したframe長を加算。P4処理後の長さで、FCSとMACのpaddingは含まない
- P4 drop: P4が指定した`egress_port == 9'h000`のframe先頭accepted beatでframeごとに1回
- Recirc drop: P4が要求したRecirculation（maskのbit7）を、P4 Board Interface（P4 coreの外側にある、P4Fabの回路）が拒否した回数。frameの先頭を見た時点で判定し、
  次のどちらか、または両方に当たれば1回数える。ほかの宛先への転送の有無によらない。その後に残りの宛先がabortしても、取り消さない
  - 空き不足: Recirc storeに空きbankがない
  - 回数上限: `recirc_count=254`である（`255`は無制限なので、当たらない）

ingressは「P4Fab fabricが受理したframe」、egressは「TX storeへ確定したframe」を数える。MACやLinuxでの送受信完了数ではない。

- fabric到達前にRX側で破棄したframe（preamble不正、runt、RX storeの空き不足、長さ超過、bad frame）は、どのcounterにも入らない。
  CPU portでは、`eth2`の送信frame数とCPU/GEM2の`ingress_packets`の差で確認できる。
- 途中でabortしたframeはegressに計数されない。
- zero以外のmaskで有効な宛先が無くなったframe（予約bitだけのmask、停止中のGEMだけを指定したmaskなど）は、
  破棄されるが`p4_drop_packets`へは含めない。Recirculationだけを指定して拒否されたframeは`recirc_drop_packets`だけに入る。

`recirc_drop_packets`は、異常の数とは限らない。回数上限まで再循環して終わるframeは、正常に動作していても1増える。
空き不足と回数上限の内訳は、このcounterだけでは分からない。次の終わり方は数えない。

- P4がbit7を指定せずに再循環を終えた
- P4がmask 0を指定した（`p4_drop_packets`で数える）

## SNAPSHOTとCLEAR

live counterとshadow snapshotを分離する。shadowは多数のcounterを同一SNAPSHOT時点で固定し、
softwareが順番に一貫して読むためのものであり、CDCのためではない。

| CONTROL bit 1:0 | Operation |
|---:|---|
| `00` | no-op |
| `01` | SNAPSHOT: `shadow <= live` |
| `10` | live statistics CLEAR |
| `11` | SNAPSHOTと、新しい区間の開始を、同じclock edgeで行う（atomic snapshot-and-clear。RC5.6以降） |

software CLEARはlive counterとframe-local stateだけをclearし、shadowを変更しない。shadowは最後の
SNAPSHOTを次のSNAPSHOTまたはpacket/module resetまで保持する。packet/module resetはliveとshadowを
0にし、AXI protocol resetはAXI stateだけを初期化する。BUSY、DONE、SNAPSHOT_VALID、
automatic/periodic snapshotは存在しない。

### CONTROL `11`の区間の境界

境界は1つのclock edgeである。22個すべてのcounterが、同じedgeで切り替わる。

- shadowは、edgeの直前までのliveを取り込む。これが終わった区間の値である。
- 同じedgeで起きたeventは、新しい区間に入る。edgeの後のliveは、0ではなくそのedgeの加算値になる（eventがなければ0）。
- どのeventも、前後どちらかの区間に1回だけ入る。CONTROL `11`を繰り返せば、**各区間の値の合計と、最後に残ったlive（通常の
  `show`で読む）の和が、全eventの数に一致する**。
- egressの途中のframeは、TLASTまたはcommitが起きた区間に、frame全体のbyte数で1回入る。

区間の和が保証するのは、counterごとのeventの数である。次のことは保証しない。

- 1つのframeのingressとegressは、別のeventである。処理中に境界が来ると、隣り合う区間に分かれる。
- 単独のCLEAR（`10`）は、CLEARのedgeで起きたeventと、egressの途中のbyte数を捨てる。区間をつなぐ用途には使わない。
- 複数のprocessが同時にSNAPSHOTすると、読出し中のshadowが上書きされる。FPGAの再load、packet/module reset、64-bitの桁あふれをまたぐ区間も対象外である。
- `p4fab-stats -c show`が表示の途中で失敗した場合、その区間の値はliveには残っていない。次のSNAPSHOTより前なら、`-n show`で読み直せる。

**RC5.5以前のFPGAでは、この保証は成り立たない。** clock NでSNAPSHOT、clock N+1でlive CLEARを行っていたため、この2 edgeで起きた
eventはどの区間にも入らなかった。registerの配置とABI version（`five-port-v2`）は同じなので、`p4fab-stats`では見分けられない。
使っているpackageの`runtime-manifest`の`source_commit`で、FPGAを作ったsourceを確認する。

## Physical addressとregister map

```text
VNP4       0xA0000000-0xA00FFFFF  range 0x100000
statistics 0xA0100000-0xA0100FFF  range 0x1000
```

値の正本は`p4fab_kr260_rc5_platform`の`abi/hardware-abi.env`である。`linux-platform/manifests/hardware-abi.env`はその写しで、`config/platform.mk`との一致も検査する。

statistics local map:

```text
0x000 CONTROL
0x004 reserved
0x008 recirc_drop_packets LOW
0x00c recirc_drop_packets HIGH
0x010 p4_drop_packets LOW
0x014 p4_drop_packets HIGH
0x018 reserved future p4_drop_bytes LOW
0x01c reserved future p4_drop_bytes HIGH
0x020-0x03f port 0 / J10B
0x040-0x05f port 1 / J10A
0x060-0x07f port 2 / CPU-GEM2
0x080-0x09f port 3 / J10C-GEM1
0x0a0-0x0bf port 4 / J10D-GEM0
```

port `p`のbaseは`0x020 + p * 0x20`である。

```text
+0x00 ingress_packets LOW
+0x04 ingress_packets HIGH
+0x08 ingress_bytes LOW
+0x0c ingress_bytes HIGH
+0x10 egress_packets LOW
+0x14 egress_packets HIGH
+0x18 egress_bytes LOW
+0x1c egress_bytes HIGH
```

reserved/undefined readは0、writeはno-op、responseはOKAYである。shadowはsoftwareが次のSNAPSHOTを
行うまで固定なので、LOW/HIGHを順番に読めばよくhigh-low-high retryは不要である。

現行5ポートで20個のport counterとglobal drop 2個、合計22個を実装する。statistics種類が
compact mapへ収まらなくなった場合は、既存ABIを壊さず別のextended bankを追加する。

## Clock、AXI、reset

statisticsのlive counter、shadow、AXI4-Lite slaveはすべて125 MHz `gtx_clk` domainにある。
PS `M_AXI_HPM0_FPD`側約100 MHzのSmartConnect（`NUM_SI=1 / NUM_MI=8 / NUM_CLKS=1`）との間は、標準IPの
AXI Clock Converter（`stats_axi_clock_converter`）が渡す。custom counter CDCはない。

```text
packet resetn -> live counters / shadow
control_aresetn -> reset synchronizer @ gtx_clk -> stats_axi_aresetn -> AXI protocol state
```

packet resetだけでoutstanding AXI `BVALID/RVALID`を破壊しないことは04i-4b simulationで確認済みである。

## Runtime CLI

```text
p4fab-stats clear     live CLEAR、表示なし
p4fab-stats show      SNAPSHOT後にshadowを表示
p4fab-stats -c show   SNAPSHOTと同時に新しい区間を開始し、終わった区間のshadowを表示
p4fab-stats -n show   CONTROL writeなしでlast shadowを表示
p4fab-stats --abi     MMIOなしでmachine-readable ABI/source identityを表示
```

`-c -n show`はusage errorで、独立した`snapshot` commandはない。

`show`、`-c show`、`-n show`は、portを`port_mask`の小さい順に表示する。slotとfabric IDは表示しない。
次は08-7-2の実機試験後の出力である（5入力から各20 frameをJ10Bへ、J10Aから20 frameをCPU/GEM2へ、最後にJ10Aから
20 frameをJ10Bへ転送。1 frame 128 byte）。

```text
Port J10A port_mask=0x001
  ingress_packets  60
  ingress_bytes    7680
  egress_packets   0
  egress_bytes     0
Port J10B port_mask=0x002
  ingress_packets  20
  ingress_bytes    2560
  egress_packets   120
  egress_bytes     15360
Port J10C/GEM1 port_mask=0x004
  ingress_packets  20
  ingress_bytes    2560
  egress_packets   0
  egress_bytes     0
Port J10D/GEM0 port_mask=0x008
  ingress_packets  20
  ingress_bytes    2560
  egress_packets   0
  egress_bytes     0
Port CPU/GEM2 port_mask=0x100
  ingress_packets  20
  ingress_bytes    2560
  egress_packets   20
  egress_bytes     2560
Global
  p4_drop_packets  0
  recirc_drop_packets 0
```

## Build/package identity

`stats_abi.h`の単一定義からport count、counter count、label、statistics slot、fabric ID、
register baseをC実装とABI出力の双方へ展開する。Host native toolが`statistics-abi.env`を生成し、
AArch64 toolには同じsource identityを埋め込む。

5ポートpackagerは次を検証してからpackageを作成する。

- ABI version `five-port-v2`
- port count 5、counter count 22
- 全slot/label/fabric ID/register base
- CONTROL/drop/Recirc drop/stride offset
- executableに埋め込まれたsource identity
- executable SHA-256
- runtime manifestのendpoint countとstatistics slot mapping
- bitstreamが、このsourceの統計RTLから作られたこと（`reports/statistics_rtl_identity.txt`）

`five-port-v1`（RC5.2まで。21 counter）との違いは、`0x008`／`0x00c`の`recirc_drop_packets`だけである。既存counterのoffset、
意味、SNAPSHOT、CLEARは変わらない。v1のbitstreamでは`0x008`／`0x00c`は常に0と読めるので、**v2の`p4fab-stats`をv1のbitstreamに
使うと「dropなし」と区別できない**。packageに入っている`p4fab-stats`を使うこと。

RC5.6で、CONTROL `11`の区間の境界をatomicにした（上記）。register配置、counterの数と意味、CLIの出力は変わらないので、versionは
`five-port-v2`のままである。packagerは`reports/statistics_rtl_identity.txt`により、RC5.5以前のbitstreamをRC5.6のsourceで
packageにすることを拒否する。

`SHA256SUMS`が一致するだけ、またはmanifestに`endpoint_count=5`があるだけではPASSとしない。
