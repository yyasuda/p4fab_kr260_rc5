# Ingress timestampの構成

仕様は[P4FAB_SPEC.md](../P4FAB_SPEC.md) §5、VNP4へ渡す106-bit metadataの配置は同 §3.2が正本である。本書は、時刻の取得とclock domainの渡し方を説明する。

## Ingress timestampの意味

`ingress_timestamp`は、ingress frame storeがfree bankへframeの最初のbyteを
受理した時点の共通64-bit unsigned free-running counter値とする。counterは125 MHz
`gtx_clk` domain、1 tick = 8 ns、reset時0、自然wrapとする。UTC/PTP時刻でも
PHY/SFD timestampでもない。

- J10B/J10Aはphysical-port RX frame storeが受理した最初のTEMAC RX byteでcaptureする。
- CPUはCPU RX frame storeがGMII frontendから受理した最初のbody byteでcaptureする。
- 値はbank metadataとして保持し、buffering、commit queue、CDC、MUX arbitrationでは
  変更しない。
- bad、overflow、busy-dropされたframeのtimestampは後段へ公開しない。

CPU RX storeは`gtx_clk`と同一domainなのでcounterを直接使用する。各physical RX clock
domainには共通counterをGray code化してport別synchronizerで渡し、binaryへ戻してから
captureする。このCDCにより数clock程度の不確定性を含み、wire-timeの精密timestampは
提供しない。

## 搬送

- `gtx_clk` domainの共通timebaseが、64-bit binary counterと、そのGray codeを出力する。
- J10A、J10Bは、それぞれのRX clock domainで、`ASYNC_REG`属性を持つ2段のsynchronizerとGray-to-binary変換を通した値を使う。
- frame storeは、timestampをbankごとに保存し、packetの全beatで同じ値を出力する。bankを再利用するときは、新しいframeの最初のbyteで上書きする。
- timestampは`packet_length`と一緒にClock ConverterとMUXを通り、VNP4 input adapterでmetadataに入る。

## 確認した範囲

- simulation（`sim/run_rx_frame_store_timestamp_sim.sh`、`sim/run_ingress_timebase_cdc_sim.sh`、`sim/run_timestamp_metadata_transport_sim.sh`）: captureの位置、bankとの対応、backpressure、破棄、reset後の復帰、CDC後の単調性。
- 実機: 各入力portのtimestampがpacket順に増えること。
- table entryの登録を含むVNP4のbehavioral simulationは、実施していない。
