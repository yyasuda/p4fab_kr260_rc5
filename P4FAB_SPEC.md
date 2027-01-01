# P4Fab 機能仕様・設計上の決定

本ファイルが、P4Fabの機能仕様の正本である。

- **対象:** KR260 five-port、Atomic Multicast、Recirculation
- **状態:** 仕様と設計判断の記録。実機で確かめた範囲は[HARDWARE_VALIDATION.md](HARDWARE_VALIDATION.md)と、§7、§8に示す。

## 1. 目的と適用範囲

この文書は、P4Fabのうち直感的には導けない仕様、特にMulticast、Recirculation、metadata、ポート番号体系、停止・破棄条件を明示する。RTLやテストが本書と異なる場合、差異を記録して確認すること。**テストを通すために仕様を書き換えたり、仕様に反するRTLを黙って正当化してはならない。**

本書は現行版の仕様であり、以前の版には適用しない。

## 2. ポート識別の仕様

### 2.1 ビット割当

| Bit | 値 | ポート／用途 |
|---|---|---|
| 0 | `0x001` | J10A |
| 1 | `0x002` | J10B |
| 2 | `0x004` | J10C |
| 3 | `0x008` | J10D |
| 4–6 | `0x010`–`0x040` | 将来拡張用 |
| 7 | `0x080` | Recirculation宛先 |
| 8 | `0x100` | CPU / GEM2 |

### 2.2 `ingress_port` と `egress_port`

- `ingress_port` は **9-bit one-hot** （どれか 1 bit だけが立つ）の入力元識別子。（古い実装では通常の P4 スイッチのように J10B を 0, J10A を 1 などとポート番号を順に振っていたが、それはもう使わない。内部実装においても、各通常入力の生成時点から上記の値を用い、旧3-bit数値IDとの変換方式を残さない。）
- `egress_port` は **9-bit bitmask** の宛先集合。複数bitを同時に指定でき、`0` はdropを意味する。
- Recirculation後も **元の入力元の `ingress_port` を保持**する。`0x080`を再投入時のingress portとして設定されることは起きない。
- CPUのingressは `0x100`。

## 3. Fabric内部TUSERとVNP4 metadata

### 3.1 Fabric内部100-bit AXI-Stream TUSER

| Bits | フィールド | 幅 |
|---|---|---:|
| `[99:97]` | marker | 3 |
| `[96:88]` | ingress_port | 9 |
| `[87:80]` | recirc_count | 8 |
| `[79:16]` | ingress_timestamp | 64 |
| `[15:0]` | packet_length | 16 |

- 通常入力はmarker=`0`、Recirc再投入はmarker=`7`。CPUをRecircと誤認しない。
- 通常入力の `recirc_count` は0。
- **100-bit TUSERはfabric内部契約**であり、VNP4へ渡す **106-bit metadata ABI** とは別。
- VNP4の106-bit metadata ABIと、VNP4 aperture **1 MiB** は維持する。
- Recirc store内部の17-bit metadata `{ingress_port[8:0], recirc_count[7:0]}` は、timestamp/lengthを別sidebandで保持する現行方針と両立させる。

### 3.2 VNP4 106-bit metadata ABIの内訳と理由

VNP4に渡すmetadataは、従来の34-bit基本フィールドに64-bit timestampと8-bit recirculation countを追加した **106-bit** とする。これはfabric内部の100-bit TUSERとは別のインターフェースであり、TUSERの3-bit markerはVNP4 metadataには含めない。

| Bits | フィールド | 幅 | 用途 |
|---|---|---:|---|
| `[105:42]` | `ingress_timestamp` | 64 | 各Ingressで取得した時刻 |
| `[41:34]` | `recirc_count` | 8 | Recirculation回数・特別値254/255 |
| `[33:25]` | `egress_port` | 9 | 出力先bitmask |
| `[24:16]` | `ingress_port` | 9 | 入力元one-hot識別子 |
| `[15:0]` | `packet_length` | 16 | 当該Ingressで処理するフレームのbyte長 |
| **合計** | | **106** | `64 + 8 + 9 + 9 + 16` |

- 以前の基本ABIは `egress_port` 9-bit、`ingress_port` 9-bit、`packet_length` 16-bitの計34-bitであり、timestamp追加時に98-bit（34+64）となった。Recirculationのための8-bit `recirc_count` を加えたものが106-bitである。
- 既存の下位34-bitフィールド位置を維持することで、ポートとpacket lengthの既存契約を保つ。`recirc_count` はtimestampと下位34-bitの間に置く。
- このビット配置はVNP4 input/output adapter、P4 metadata定義、生成IPと一致させるべきABIであり、幅だけ106-bitならよいという意味ではない。

### 3.3 VNP4 AXI4-Lite apertureを1 MiBに固定する理由

P4FabはVNP4のcontrol-plane用アドレス領域を **base `0xA0000000`、size `0x100000`（1 MiB）** として固定する。範囲は `0xA0000000`–`0xA00FFFFF`。直後の `0xA0100000` はP4Fab statisticsのbaseであり、VNP4領域には含めない。

AMD VNP4 2.5のAXI4-Lite address mapでは、観測されたtable/extern objectごとに **8 KiB (`0x2000`) のslot** を割り当てる。従って、必要なgenerated apertureはP4プログラムに含まれるobjectの個数によって変わる。

| 構成例 | 必要slot | 割当済み領域 | generated apertureの例 |
|---|---:|---:|---:|
| Table 1個のみ | 1 | 8 KiB | 8 KiB (`S_AXI_ADDR_WIDTH=13`) |
| Table 1個＋Register 1個 | 2 | 16 KiB | 16 KiB (`S_AXI_ADDR_WIDTH=14`) |
| Table 1個＋Register 2個 | 3 | 24 KiB | 32 KiB (`S_AXI_ADDR_WIDTH=15`) |

- 各Registerの8 KiBは制御レジスタ用のslotであり、Register配列全体をその大きさで直接memory-mapする意味ではない。Registerのindex/data/statusを介する間接アクセスを使用する。観測範囲ではRegisterのwidth/depthによってslot sizeは変わらない。
- **1 MiBは現在のP4プログラムが実際に使用する容量ではなく、P4プログラム変更によるtable/extern増減を吸収し、platform/Device Tree/runtime packagingのアドレス契約を固定するための予約windowである。** 8 KiBや16 KiBへ構成ごとに縮小しない。
- 1 MiBは8 KiB slot換算で128 slot分のアドレス空間に相当するが、**128個の任意のtable/externをVNP4が必ず実装できるという保証ではない**。IP固有の制限、Statistics/Control等による追加領域もあり得る。
- Generated VNP4 IP自体の `S_AXI_ADDR_WIDTH` と実使用範囲はP4構成に応じて小さくてもよい。**生成IPの実使用apertureとP4Fabが予約する1 MiBのplatform windowは別物**である。生成物のaddress mapが予約windowを超える構成は、このABIでは扱わない。
- 1 MiBの固定はVNP4の制御アドレス契約であり、前節の106-bit packet metadata幅とは独立である。

## 4. Recirculationの動作

### 4.1 データ経路とMulticast

- Egress maskのbit7を指定すると、当該フレームをRecirc storeへ送り、Ingress MUXから再度VNP4へ投入する。
- Recircと物理／CPU出力を同時選択できる。選択された各出力へは **Atomic reserve/capture/commit** を適用し、部分的に完成したフレームを公開しない。
- Recircのみ（`0x080`）は外部ポートにコピーを出さない。検証では内部commit/drain/再投入を観測する。
- 既存のMulticastを壊さないこと。HOL blockingは許容するが、ハードウェアdeadlockを仕様として許容するものではない。空き不足時の扱いは§4.3。

### 4.2 `recirc_count`：特別値254/255

**この規則は意図的な仕様であり、一般的な8-bit飽和カウンタとは異なる。**

| Recirc前のcount | Recirc要求（egress bit7） | 規則 |
|---|---|---|
| `0`–`253` | あり | Recircを許可。再投入時のcountは `count+1` |
| `254` | あり | **Recirc宛先だけを抑止**。通常カウント経路から255へ進めない |
| `255` | あり | **特別な無制限Recircモード**。Recircを許可し、countは255のまま |
| 任意 | なし | Recircしない |

- `254` での「drop」は **Recircコピーの抑止**を意味する。例えば `count=254, mask=0x080` なら実効mask=0でフレームdrop、`mask=0x081` ならRecircだけを除外しJ10Aコピーは出力する。どちらも`recirc_drop_packets`で1回数える（§4.3）。
- `255` は通常の自動インクリメントでは到達しない**予約された特別値**。P4が明示的に設定することを想定する。P4によるcount書換え・0への再設定は許容する。
- `255` での無制限動作は意図的なRecirc継続を可能にするもので、**進行保証やdeadlock不在を意味しない**。空き不足ならdropされ、循環から消える（§4.3）。
- 旧RTLで `254` を抑止している条件を、単なるoff-by-oneバグと見なして削除しない。

### 4.3 Recirc storeの空き不足とdrop

Recircは、低遅延で再投入するための小容量buffer（3 bank）を持つportである。**無損失は保証しない。**

| 条件 | 動作 |
|---|---|
| 空きbankがある | 再循環する |
| 空きbankがなく、ほかの有効な宛先がある | Recirc宛てのcopyだけをdropし、残りの宛先へ§4.1のatomicityで転送する |
| 空きbankがなく、ほかの有効な宛先がない | frame全体を読み捨てる |

- 判定は、controllerがframeの先頭を見た時点で1回だけ行う。空きを待たない。その後に空いても判定を変えない。
- **`recirc_drop_packets`は、P4が要求したRecirculationを、P4 Board Interface（P4 coreの外側にある、P4Fabの回路）が空き不足または回数上限（`254`、§4.2）によって拒否した回数である。** 1回の拒否で1だけ増える。両方に当たっても1である。
  `255`で再循環したとき、P4がbit7を指定しなかったとき、P4がmask 0を指定したときは増えない。回数上限まで再循環して終わったframeでも1増える。`p4_drop_packets`には入らない（`docs/statistics-abi.md`）。
- packet内のexport値は、P4が指定したmaskのままである。**bit7が立っていても、再循環したとは限らない。**
- storeは、VNP4の入力が進まないと空かない。VNP4の出口で空きを待つと互いに待ち合うため、待たずにdropする。
- **装置全体で再循環中のframeが常に2個以下なら、空き不足によるdropは起きない。3個以上では、dropが起きる可能性がある。** 1回に送るframeを2個以下にしても、前のframeが
  まだ循環していればdropが起こり得る。2個以下に保つ管理は、P4またはcontrol planeの責任とする。
- この規則が除くのは、Recirc storeの空き待ちによる循環待ちである。物理／CPU portのbackpressure、PAUSE、HOL blockingは残る。

## 5. Timestampの仕様

- Timestampの時刻源は`global_time_binary`の125 MHz free-running counterとする。1カウントは約8 nsである。
- J10A–J10D：各RX frame-storeがフレーム先頭beatをcaptureした時刻。
- CPU/GEM2：CPU RX frame-storeがフレーム先頭beatをcaptureした時刻。
- Recirc：**Recirc storeがフレーム先頭accepted beat（`TVALID && TREADY`）をcaptureした時刻**。
- Recirc storeは当該時刻を64-bit bank metadataに保存し、commit後のdrain／再投入時に同じ値を渡す。MUX通過時やVNP4入力時に再取得しない。
- Recirc timestampの時刻源は既存 `global_time_binary`。修正の際はクロックドメイン整合性に注意。
- フレーム待機中、stall中、bank再利用、abort/resetで別フレームのtimestampを混入させない。
- TimestampはMACピン上の厳密な受信瞬間ではなく、各frame-storeのcapture開始点を表す。

## 6. `packet_length` の仕様

- `packet_length` はP4Fab独自の106-bit metadata ABIフィールドであり、**当該VNP4処理へ入力されたAXI4-Streamフレーム長**を表す。
- 通常Ingressでは、RX frame-storeからVNP4へ渡される入力フレーム長を設定する。
- Recirc再投入時も、次のVNP4処理へ入力されるフレーム長を設定する。Recirc storeでフレームを再構成する場合は、accepted beatの `TKEEP` 有効byte数を加算し、`TLAST` accepted時にbankごとの16-bit lengthを確定する。
- P4のParser、Match-Action、Deparserでヘッダを追加・削除しても、**そのP4処理中の `packet_length` は変更しない**。したがって、P4処理後の出力フレーム実長や、Deparserで追加されたテストヘッダの長さを反映するフィールドではない。
- Recirc storeのlengthはフレーム本体と同じbank／transactionに紐付け、commit済みbankからdrainする際、次のVNP4入力metadataへ伝達する。
- Stall中にカウントを進めず、abort/reset後に古いlengthを再利用しない。
- AMD VNP4 Counterの `BYTES` / `PACKETS_AND_BYTES` もVNP4入力AXI4-Stream長を基準とするが、Counter値と本P4Fab metadataフィールドは別の機構である。

## 7. VNP4 Register / Counter のアーキテクチャ仕様と制約

本節は、前節までの **P4Fab が恣意的に定めた機能仕様**と区別し、AMD Vitis Networking P4（VNP4）2.5 のアーキテクチャに由来する記法・制約を記録する。以下は AMD UG1308（Vivado 2026.1 対応版）に基づく確認事項として整理したものであり、P4₁₆ 言語仕様そのものが同じ extern API を定義するという意味ではない。実際に使用する `xsa.p4`、生成ヘッダ、および対象ツール版との整合はビルド時にも確認する。

### 7.1 Register / Counter の宣言と操作

| 項目              | VNP4 での記法・制約                                          |
| ----------------- | ------------------------------------------------------------ |
| Register 宣言     | `Register<W, S>(n)`                                          |
| Register 操作     | `read(index, value)` / `write(index, value)`                 |
| Counter 宣言      | `Counter<W, S>(n, type)`                                     |
| Counter 操作      | `count(index)`                                               |
| 配置場所          | `XilinxPipeline` の match-action control 内                  |
| Register アクセス | 1パケットにつき、同一インスタンスへの read と write は各1回まで |
| Counter 更新      | 1パケットにつき、同一インスタンスへの `count()` は1回まで    |

これらは **P4₁₆ の extern 機構を利用した VNP4 アーキテクチャ固有の定義**である。標準 P4₁₆ の構文・型システムと、特定アーキテクチャが提供する extern のインターフェースを混同しない。過去の `register_scalar.p4` / `counter_scalar.p4` は動作実績の参考資料であり、仕様上の根拠や移植元として無条件には扱わない。

複数の Register index を同じパケットで読み出す必要がある場合、同一インスタンスに対する複数 read を当然に許容する設計にしない。必要なインスタンス分割とアクセス回数を確認する。

### 7.2 Register の read-before-write 制約（AMD公式仕様）

同一パケット内で同一 Register インスタンスに対して read と write の両方を行う場合、**read を write より先に実行する必要がある。write → read の順序は非対応である。**

根拠:

- AMD *Vitis Networking P4 User Guide*（UG1308、2026.1 English、Release Date 2026-06-23、"Register Extern" ページ）に次の記載がある。
  - "Single read and/or write access per packet."
  - "Support for atomic read-modify-write operations to a single index per packet."
    - "In the case of both read and write access, read must occur first."
  - "A maximum latency of four clock cycles is supported."
  - "Continuous access to the same index can result in lower performance due to its atomic behavior."
  - "Note: The `@atomic` notation is optional in respect of the code sequence bounded by the read and write method calls."（`@atomic`の有無によらず、hardwareは常にatomic動作を実装する）
- 実際に同一パケット内write→read順のP4を記述すると、VNP4コンパイラが次のエラーで明示的に拒否することを確認済み。

  ```
  P4 COMPILER ERROR: ...main.p4(74): [--Werror=target-error] error:
  aligned_register.read(idx, v): Register RegisterProbeProcessing.aligned_register:
  Write occurs before read in the same packet
  ```

これはコンパイラの不具合や未確認の実装依存事項ではなく、**公式に文書化されたVNP4アーキテクチャ制約**である。同一パケット内write→readを必要とする設計をしないこと。

### 7.3 実機で観測されたRegister異常（根本原因未確定）

7.2のread-before-write制約とは別に、**実機検証**で、Read/Writeを排他的な条件分岐で実行する一部の構成において、次の異常が実機（KR260、non-DFX 1 MiB構成、VNP4 2.5）でのみ観測された。

- 単一Registerに対してRead/Writeを`if/else`で排他的に選択する構成（§7.6の「2.1」）では、**DP Writeが実際の格納値に反映されない**（DP Read自体は正常、CP経由のRead/Writeは正常）。16-bit Register・13-bit Registerの両方の単独構成で確認された。
- Register選択とRead/Write選択の両方を条件分岐で行う構成（§7.6の「2.2」）では、16-bit Registerは「DP Readは正常・DP Writeが反映されない」、13-bit Registerは逆に「**DP Readが常に0を返す**・DP Writeは正常」という、Register bit幅で異なる症状が同時に観測された。

**これをAMDの正式な仕様上の制約とはみなさない。** VNP4内部の根本原因は未特定であり、以下は確定原因として扱わない。

- 特定のAction ID（Action宣言順序・GlobalAction IDを変更しても異常は解消しなかった）
- Register bit幅（16-bitと13-bitでは症状が反転するが、どちらか一方が原因と断定する根拠はない）
- Registerアドレス誤り・クロストーク（他Register・他indexへのクロストークは観測されなかった）

コンパイル・パケット転送・CP経由のRead/Writeはいずれの異常発生時も正常に機能した。これらの異常が発生しない機能も含め、確認済み事実と未確定事項の区別は§7.6に詳細を記載する。

### 7.4 実機検証済みの回避方法

実機検証済みの、次のP4記述方式（V7、V8）を使用する。

単一Registerの場合:

```p4
reg_read(index, value);
if (do_write) {
    reg_write(index, new_value);
}
```

複数Registerが共存する場合は、V8で検証したように、**両RegisterのReadを選択分岐の外で常に無条件に実行**し、Write対象と出力に使用するRead結果だけを条件によって選択する。

```p4
// V8: 両RegisterのReadは常に無条件で実行する
// （is_alignedによる選択はWrite対象とread_value格納元のみ）。
aligned_read(idx, aligned_value);
unaligned_read(idx, unaligned_value);

if (headers.probe.op == OP_WRITE) {
    if (is_aligned) {
        aligned_write(idx, headers.probe.write_value);
    } else {
        unaligned_write(idx, (bit<13>) headers.probe.write_value[12:0]);
    }
}

if (is_aligned) {
    headers.probe.read_value = aligned_value;
} else {
    headers.probe.read_value = (bit<16>) unaligned_value;
}
```

実機検証結果: V7は16-bit Register単独構成で基本4経路相当（R1/R2/R3/R4a/順序確認/READ副作用）36/36 PASS。V8は16-bit/13-bit両Register共存構成で両Register×全4 indexの80/80 PASSとなり、症状A（aligned DP Write無効化）・症状B（unaligned DP Read無効化）のいずれも再現しなかった。

### 7.5 Register使用の適用範囲と未検証事項

§7.2〜§7.4の検証範囲:

- VNP4 2.5（XCI `sdnet_p4@2026.06(HARDWARE_EVALUATION)`）、Vivado 2026.1、現行KR260 non-DFX 1 MiB構成（`p4fab-kr260-five-port-mask9-nondfx-1mib-v1`）。
- Register bit幅16-bitおよび13-bit、depth 4（`Register<bit<16>,bit<2>>(4)` / `Register<bit<13>,bit<2>>(4)`）。
- 単一Register構成（V5〜V7）および2 Register共存構成（V0・V4・V8）。
- R1（CP Write→CP Read）・R2（CP Write→DP Read）・R3（DP Write→CP Read）・R4a（DP Write→別パケットのDP Read）の基本4経路。
- 1パケットずつ送信し処理完了を確認する逐次試験（パケット間に十分な間隔を置く）。

以下は未検証または後続工程であり、本節の確認済み事実には含めない。

- 高負荷・連続パケット処理時のatomic性および競合（パケット間隔を詰めた場合の挙動は未確認）。
- 旧DFX経路の修復。
- VNP4内部で排他的Read/Write選択構成がDP Write無効化・DP Read常時ゼロを引き起こす根本原因そのもの（回避方法は確立したが、原因は未特定のまま）。

この回避方法は、production `main.p4`に適用して実機検証した（§7.9）。

### 7.6 P4プログラマ向け: Register記述パターン別動作ガイド

本節は§7.2〜§7.5の制約・回避方法を、実際にP4を記述するプログラマの視点で、記述パターンごとに整理したものである。例は、実機検証に使ったP4 sourceに基づく。**確認済み事実・観測された異常・仕様上非対応・未検証の4分類を明確に区別する。**

#### 7.6.1 正常動作確認済みパターン

| パターン | 構成 | bit幅/depth | 実機結果 |
|---|---|---|---|
| Readのみ（常時） | Write命令を一切持たない。production `main.p4`の`header_register`/`addend_register`/`unaligned_register`はTEST_ETHER_TYPE通常フレーム処理時に毎回readされるのみで、dataplane側からwriteされることはない | 16-bit/13-bit、depth 4 | 実機PASS（R2。実際にP4からアクセスされるindex——`header_register[0]`・`addend_register[0]`（main.p4のsource上index固定）・`unaligned_register[0..3]`（可変index、全4）——について、全14パケットで期待値と一致。`header_register`/`addend_register`の全4 indexをDataplaneから検証したという意味ではない） |
| Writeのみ（常時、V5） | Read命令を一切持たない | 16-bit、depth 4 | 実機PASS |
| 同一パケット内Read→Writeを常時実行（V6） | `reg_read`の後に無条件で`reg_write`を実行（read-then-write順守） | 16-bit、depth 4 | 実機PASS |
| **Readを常時実行し、Writeのみ条件付き（V7、推奨）** | `reg_read`は無条件、`reg_write`のみ`if`で条件付き実行 | 16-bit、depth 4 | 実機PASS（36/36） |
| **複数Registerを常時Readし、Write対象・出力値を条件付きで選択（V8、推奨）** | 両RegisterのReadを選択分岐の外で無条件実行。Write対象Registerと出力read_valueのみ、独立した条件分岐で選択 | 16-bit＋13-bit、各depth 4 | 実機PASS（両Register×全4 index、80/80） |

V5のコード例（Write-only）:

```p4
// V5: Readを一切実行せず、indexが有効な場合のみwriteする。
if (valid_index) {
    aligned_write(idx, headers.probe.write_value);
}
```

V7のコード例（Read常時・Write条件付き、単一Register）:

```p4
// V7: Readは無条件、Writeのみop==OP_WRITEの場合に限定する。
aligned_read(idx, read_value);
if (headers.probe.op == OP_WRITE) {
    aligned_write(idx, headers.probe.write_value);
}
headers.probe.read_value = read_value;
```

V8のコード例は§7.4を参照。**現時点でV7・V8を、実機検証済みの推奨記述パターンとして示す。**

#### 7.6.2 異常動作確認済みパターン

**2.1 単一RegisterでReadとWriteを排他的に実行する構成（V2・V3）**

```p4
// V2（16-bit, aligned_register単独）。do_read/do_writeは排他（opはOP_READかOP_WRITEの一方）。
bool do_read = valid_index && headers.probe.op == OP_READ;
bool do_write = valid_index && headers.probe.op == OP_WRITE;

if (do_read) {
    bit<16> v = 16w0;
    aligned_read(idx, v);
    result_value = v;
} else if (do_write) {
    aligned_write(idx, headers.probe.write_value);
}
headers.probe.read_value = result_value;
```

（V3は同一構造を`unaligned_register`単独に適用したもの）

観測された異常現象:

- コンパイルは成功する。パケットの処理・転送も正常に行われる。
- DP Readは正常に機能する。
- **DP WriteがRegister値に反映されない。**
- CP ReadおよびDP Readでは書込み前の値が取得される。
- CP経由のRead/Writeは正常に機能する。
- 16-bitおよび13-bitの単独Register構成の双方で確認された（V2=16-bit・V3=13-bit、いずれも症状は同じ「DP Write無効化」）。

**2.2 Register選択とRead/Write選択の両方を条件分岐で行う構成（V0・V4）**

```p4
// V0/V4: reg_sel（Register選択）とop（Read/Write選択）の両方が条件分岐。
if (do_read) {
    if (is_aligned) {
        aligned_read(idx, v);
    } else {
        unaligned_read(idx, uv);
    }
} else if (do_write) {
    if (is_aligned) {
        aligned_write(idx, headers.probe.write_value);
    } else {
        unaligned_write(idx, (bit<13>) headers.probe.write_value[12:0]);
    }
}
```

（V0の構成。V4は、同じ構造でAction宣言順序を変えたもの）

観測された異常現象:

| 操作 | 16-bit Register | 13-bit Register |
|---|---|---|
| DP Read | 正常 | **常に0を返す** |
| DP Write | **値が更新されない** | 正常 |

追加の確認事項:

- コンパイルおよびパケット転送は正常。CP経由のRead/Writeは正常。
- 他Register・他indexへのクロストークは観測されなかった。
- Action宣言順序およびGlobalAction IDを変更しても異常は解消しなかった。
- 単一Register構成（2.1のV2/V3）への変更により、13-bit RegisterのRead/Writeの成否が逆転した（V0/V4では13-bit Writeが正常・Readが異常だったのに対し、V3単独構成では13-bit Writeが異常・Readが正常になった）。この逆転はRegisterインスタンス・構成（2 Register共存か単独か等）の違いに伴って観測された事実であり、13-bitというbit幅そのものが原因であると確定したものではない。

**2.3 ReadとWriteを独立したif文に配置する構成（コンパイル時の異常。2.1・2.2とは区別する）**

**2.1・2.2が「コンパイルは成功するが実機でのみ異常が現れる」ケースであるのに対し、本項は実機を問わずコンパイル段階で拒否される異常であり、性質が異なる。** 相互排他のRead/Write分岐を`if(do_read){...}` `if(do_write){...}`という2つの独立した`if`文として記述したところ、VNP4コンパイラ内部エラーが発生した。

```
ERROR: [xilinx.com:ip:vitis_net_p4:2.5-0] vitis_net_p4_core: Compilation loop detected,
aborting... Please contact customer support.
```

このエラーを発生させた厳密なP4ソースは保存されておらず、上記は**概念的な例**であり、厳密な再現コードとはみなさない。production `main.p4`の`loop_write`/`loop_read`が単一`if/else`（`if (do_read) {...} else if (do_write) {...}`）で排他分岐している実績パターンに倣って書き換えたところ、このエラーは解消した。**この「2つの独立したif文」という形が一般的に使用不可能であるとは断定しない**（本件はこの特定の構成・VNP4バージョンでの1回の観測であり、網羅的な切り分けは行っていない）。

**2.4 同一パケット内Write → Read**

§7.2参照。これは2.1〜2.3の「実機でのみ観測される原因未特定の異常」とは明確に区別する、**AMD公式仕様上の制約**である。コンパイル時に次のエラーで拒否される。

```
Register RegisterProbeProcessing.aligned_register: Write occurs before read in the same packet
```

根拠: AMD UG1308（§7.2参照）。

#### 7.6.3 異常現象の一覧表

| 異常 | 検出段階 | DP Write | DP Read | Registerインスタンス・構成による違い | 異常時にも正常な機能 | 検出方法 | 対応variant | 回避方法 |
|---|---|---|---|---|---|---|---|---|
| write→read順序不可 | **コンパイル時** | — | — | なし | — | コンパイルエラー `Write occurs before read in the same packet` | — | read→writeの順を守る（§7.2） |
| 2本の独立if文での内部コンパイラエラー | **コンパイル時** | — | — | なし | — | コンパイルエラー `Compilation loop detected` | — | 単一`if/else`に統合する（§7.6.2「2.3」） |
| 単一Register排他Read/Write時のDP Write無効化 | **実機のみ** | 反映されない | 正常 | なし（16-bit単独=V2・13-bit単独=V3とも同症状） | コンパイル・転送・CP Read/Write・DP Read | DP Write後にCP Read/DP Readで書込み前の値を観測 | V2・V3 | Read常時・Write条件付きへ変更（§7.4、V7/V8） |
| 2重選択時の16-bit DP Write無効化 | **実機のみ** | 反映されない | 正常 | ○（単独構成=V3では13-bitの成否が逆転） | コンパイル・転送・CP Read/Write・他Register/index独立性 | 同上 | V0・V4 | 同上 |
| 2重選択時の13-bit DP Read常時ゼロ | **実機のみ** | 正常 | 常に0 | ○（単独構成=V3では成否が逆転） | コンパイル・転送・CP Read/Write・他Register/index独立性 | DP Readの出力が常に`0x0000`（CP Readでは正しい値が読める） | V0・V4 | 同上 |

#### 7.6.4 プログラマ向けの注意事項

- P4コンパイルの成功は、Register機能の正常動作を保証しない（2.1・2.2は両方ともコンパイル成功する）。
- CP経由のRegister Read/Writeが成功していても、DP側の動作が正常とは限らない（2.1・2.2はいずれもCP側Read/Writeは常に正常）。
- パケット転送が正常であっても、Register Writeが正常とは限らない（2.1・2.2はいずれもパケット転送自体は正常）。
- 16-bit Registerで動作する構成が、13-bit Registerでも同様に動作するとは限らない（2.2参照。V0/V4の2 Register共存構成とV3の13-bit単独構成とでは症状が逆転しており、これはRegisterインスタンス・構成の違いに伴う観測であって、bit幅そのものが原因と確定したものではない）。
- Register構成や制御フロー（選択分岐の位置・条件の掛け方）を変更した場合は、基本4経路（R1/R2/R3/R4a）の再検証を推奨する。
- DP Write試験では初期値と書込み値を異なる値にすること（同値では「反映されていない」ことを検出できない）。
- DP Read試験では、既知の初期値と衝突しないdummy値を使用し、出力パケットの内容から判定すること（CP側の値ではなくDP側の出力で判定する）。
- **排他的Read/Write構成（2.1・2.2）をVNP4仕様上の禁止事項とは記載しない**（AMDの公式文書にこれを禁止する記述はなく、観測された異常の根本原因もVNP4内部では特定できていない）。
- 逆に、**無条件Read・条件付きWrite構成（V7/V8）があらゆるP4プログラムで正常動作するとも保証しない**（検証範囲は§7.5のとおり限定的である）。

### 7.7 Counter のバイト数と複合値

- `CounterType_t.BYTES` が計測するのは、**VNP4 入力時の AXI4-Stream パケット長**であり、P4 によるヘッダ編集後の出力フレーム長ではない。
- `CounterType_t.PACKETS_AND_BYTES` の値は、**上位29 bitがパケット数、下位35 bitがバイト数**の構成である。
- Recirculation の周回を数える試験では、初回入力・再投入・最終処理のどの段階で `count()` を実行するかを P4 コード上で定義し、Counter 値の意味を明記する。
- Counter の非破壊 Read は P4 の `count()` 記法とは別に、VNP4 runtime API / P4Runtime Server 側の Read 動作として検証する。

### 7.8 仕様と実装検証の区別

§7.1、§7.2、§7.7はVNP4の仕様、§7.3〜§7.6はP4Fabの実機検証の結果である。実機検証は§7.5の条件に限る。VNP4内部の根本原因は未特定である。

### 7.9 production main.p4への適用

V7パターン（Readを無条件で実行し、Writeだけを条件付きにする記法）を、`main.p4`の`loop_register`（無制限RecirculationのSTART/STOP制御）に使っている。

- `loop_read(2w0, loop_value)`は、START/STOPの判定の外側で、test frameの全パケットに対して実行する。`loop_write`は`start_packet || stop_packet`のときだけ実行する。
- 実機では、`loop_register[0]`がSTARTで`0xff`（255）、STOPで`0x0`になり、無制限Recirculationの開始と停止、停止後の転送が正しく動いた。
- 有限Recirculation（mask `0x086`、255回で自動停止）は`loop_register`を使わない。`forward()`のport_maskにRECIRC bitを含めて実現する。
- 高負荷・連続パケット処理時の`loop_register`のatomic性と競合は、未検証である（§7.5）。

**参照資料:** AMD *Vitis Networking P4 User Guide*（UG1308、2026.1 対応版）、対象 VNP4 2.5 のアーキテクチャ定義（`xsa.p4`）および生成ヘッダ。

## 8. Table match type別のVNP4実装・実機検証範囲

本節もVNP4アーキテクチャに由来する制約の記録であり、P4Fabが恣意的に
定めた仕様ではない。KR260で実機検証した範囲だけを記す。
未検証の組み合わせを「対応済み」と解釈しないこと。

LPM tableとして受理するのは、STCAM modeだけである。ほかのmode（TCAM等）でLPMだけのtableを
構成すると、`TableError::Unimplemented`で拒否する。NumMasksはpriority幅と受理条件に影響しない。

| match type | VNP4実装 | 実機検証 | 備考 |
|---|---|---|---|
| Exact | BCAM | 済 | — |
| Ternary | TCAM | 済（37試験） | 単一ternary fieldのtableのみ検証。priority幅は`clog2(NumEntries)` |
| Ternary（STCAM構成） | STCAM、explicit priority | 済（P4Runtime 17試験はnum_masks=8のみ） | priority幅`clog2(NumEntries)`はNumMasksに依存しないことをdriver-direct probeで確認済み（num_masks=8と4の2構成、折返し境界が同一）。ただしP4Runtime CRUD試験はnum_masks=8のみで実施 |
| LPM | STCAM | 済（176試験、うち5件は中立判定OBSERVED） | priority幅は`clog2(NumEntries)`であり、NumMasksには依存しないことを実機確認済み（NumEntries=64/NumMasks=8、NumEntries=1024/NumMasks=8、NumEntries=64/NumMasks=4の3構成）。受理条件はSTCAM modeかつ単一LPM field・field幅1〜32bit・field幅<NumEntriesのみで、NumMasksは条件に含まれない。この形状外（他mode、混在field、幅超過）は`TableError::Unimplemented`で明示的に拒否される |
| Range | TCAM | 済（64試験） | 同一hardware上でoverlapping rangeがcontrol-plane経由INSERTで受理されることを確認（compile-time診断とは無関係） |
| Optional | TCAM（`otherMatchType: field_mask`経由） | 済（53試験） | 標準packaging経路が`field_mask`を`matchType: OPTIONAL`へ自動変換する（手動P4Info編集不要）。標準installで実機確認済み |

Server側の正式patch適用範囲はpatch 0001〜0028（`p4runtime/server/patches/`）。

Recirculation（有限、無制限、Multicastとの同時動作）と、LPM、Ternary、Optionalは、patch 0001〜0027のServerで実機確認した。Recirculationの空き不足時のdrop（§4.3）は、RC5.3で実機確認した。
patch 0001〜0028のServer（RC5.4）では、Exact、Register、Counter、代表のMulticastとRecirculationを実機で確認した。LPM、Ternary、Range、Optionalは、Hostで応答とMMIOアクセスの列がpatch 0001〜0027のServerと一致することを確かめ、実機では再試験していない。
Range（TCAM）はpatch 0027までのServerでは再試験しておらず、上表の64件はそれ以前の結果である。
結果の要約と、RC5.2以降で再試験していない項目は[HARDWARE_VALIDATION.md](HARDWARE_VALIDATION.md)にある。
