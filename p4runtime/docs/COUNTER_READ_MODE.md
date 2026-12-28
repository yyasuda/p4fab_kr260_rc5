# VNP4 Counter Read Mode設計契約

## 目的

P4Fab P4Runtime Serverが標準`CounterEntry` Readを非破壊操作として提供するための、
VNP4 Counter Extern固有の初期化契約を定める。

## AMD / VNP4仕様

AMD *Vitis Networking P4 User Guide* UG1308 v2026.1の「Counter Externs」および
「Counter Extern Register Map」では、Counter Extern baseからoffset `0x0c`に
Read Mode Controlを定義している。

| bit | 値 | 動作 |
|---:|---:|---|
| 0 | 0 | clear-on-read（hardware default） |
| 0 | 1 | read-without-clear |

UG1308はAXI4-Lite制御にoptional clear-on-readがあることも明記している。ここでいうoptionalは
hardware defaultが非破壊であるという意味ではなく、Read Mode Controlで選択できることを指す。

VNP4 2.5 generated driverの一次資料は、生成IP内の
`src/sw/drivers/counter/src/counter_extern.c`である。このsourceは
`XIL_VITIS_NET_P4_COUNTER_READ_MODE (0x0C)`を定義する。一方、次の関数はRead Modeを変更しない。

- `XilVitisNetP4CounterInit()`
- `XilVitisNetP4CounterSimpleRead()`
- `XilVitisNetP4CounterComboRead()`

同版の公開`counter_extern.h`にもRead Mode設定APIは存在しない。このため、Driverを通常どおり
初期化しただけではhardware defaultのclear-on-readが残る。

## P4Runtime Server契約

通常のP4Runtime `CounterEntry` ReadはCounter値を消費しないものとする。Serverは各Counter
contextを解決した直後、TargetConfigの`CounterConfig.BaseAddr`を使用して次を実行する。

1. 既存`XilVitisNetP4EnvIf.WordRead32`で`base + 0x0c`を読む。
2. 既存値のbit 0を1にして`WordWrite32`で書く。
3. 同じaddressをreadbackし、bit 0が1であることを確認する。
4. callback欠落、MMIO error、readback不一致時はDevice起動を失敗させる。

処理はCounter modelのcontext初期化部分へ局所化する。VNP4公開APIが追加された場合は置換を
検討できるが、非破壊Readとreadback guardを維持すること。Server shadowでclear-on-readを
隠蔽してはならない。

## Lifecycle

Read Mode ControlはCounter Extern instanceごとのhardware registerなので、全Counterに個別設定が
必要である。P4Fabの既存運用ではDFX RM交換中にServerを停止し、partial load、reset、TableReset、
GEM APPLY/rearm完了後にmatching Serverを再起動する。再起動時の`Device::open()`がTargetを初期化し、
全Counter context生成時にRead Modeを再設定する。

RM交換、VNP4 reset、Counter hardware resetはregister値をdefaultへ戻す可能性がある。これらを
Server稼働中に実行することは既存責任分界の対象外である。実施した場合はServerを停止し、既存
workflow完了後にmatching構成で再起動しなければならない。単に古いServer processを継続して
Read Modeが保持されると仮定しない。

## 必須回帰試験

設定処理、offset、初期化順序を削除・変更する場合は、少なくとも次を再検証する。

- Server起動前のdefault値と起動後のbit 0 readback
- 全index MODIFY後の連続Readが同値であること
- single-index MODIFY後も他indexが保持されること
- PACKETS / BYTES / PACKETS_AND_BYTESの連続Read
- MMIO read/write failureとreadback mismatchで起動が失敗すること
- RM交換・reset後のServer再起動で全Counterへ再設定されること

既定値がclear-on-readであることと、3 Counterすべてをbit 0に設定した後の連続Readを、KR260実機で確認した。
