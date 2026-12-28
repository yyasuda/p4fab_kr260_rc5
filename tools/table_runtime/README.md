# VNP4 table runtime sample

AMD Vitis Networking P4が生成したtarget configurationとruntime driverを利用する、
KR260 Linux userspace向けの小さなreference sampleです。

- table_info: generated TableListSize / TableListPtrを列挙するpure software toolです。
  /dev/memやTargetInit()を使用しません。
- table_reset: generated table listを列挙し、各tableへ
  XilVitisNetP4TableReset()を実行します。全entryを破棄する破壊的操作です。
- table_api_test: 以前の版のrelease validation専用です。現在の`l2_fwd`へ固定MAC
  `02:05:02:00:00:01`→P4 port 0をInsertし、GetByKeyで照合後、同じprocess内で
  Deleteします。汎用CLIではありません。

## Build

top-level flowでP4 generationと対応するAMD driverをAArch64 static libraryとして
installした後、そのlibraryとpublic headerを使ってcross-buildします。

    make p4-drivers
    make table-tools

出力は`build/software/table-tools/`下の`table_info`、`table_reset`、
`table_api_test`です。generated `.c`を
sample側から直接compileせず、`build/software/driver/lib/libvitisnetp4drv.a`へlink
します。追加のAMD SDK libraryは不要で、link dependencyはglibcとlibmです。

P4/VNP4をregenerateするとtarget config、driver、table list/addressが変わり得るため、
binaryも対応するgenerated treeを使って必ずrebuildしてください。通常はtop-level
Makefileの依存関係がこれを行い、runtime packageへbitstream/P4Infoと同時収容します。

## Address contract

table configのCamConfig.BaseAddrはVNP4内部のlocal addressです。KR260 PSから見た
platform physical base（既定値0xA0000000）とは別物で、physical addressは両者の和です。

2026.1の公開XilVitisNetP4TargetTableConfigはbaseを保持しますがtableごとの
HIGHADDR memberを持ちません。このsampleはgenerated AXI apertureと、次tableの
generated baseから各表示rangeを導出します。GENERATED_APERTUREはgenerated XCI /
defs headerと一致させ、PLATFORM_APERTUREはVivado system address assignmentと一致
させてください。generated apertureがplatform apertureを超える場合はMMIOせず失敗します。

platform physical base/rangeのtracked source of truthは`config/platform.mk`です。
Vivado address assignment、tool compile definition、runtime manifestはこの値を共有します。
generated apertureはVNP4生成物からreadbackし、platform aperture以下であることを
P4 generationとtool buildの両方でguardします。

table_resetはtableが0個なら/dev/memをopenせず正常終了します。tableがある場合だけ
apertureをmapし、32-bit alignedかつmapped範囲内のaccessだけを許可します。
AMD driver API returnに加え、MMIO callbackのerror/rejected accessも成功条件に含めます。
同一process内ではresetによりdriverのprocess-local shadow stateもclearされます。

## `table_api_test`（以前の版のP4専用）

**現行のP4では使えません。** 以前の版では、runtime packageをloadした後、次で実行します。

    sudo "$HOME/p4fab-runtime/current/table_api_test"

成功時はInsert、GetByKey、Deleteがすべて`PASS`となり、MMIO summaryの
`errors=0 rejected=0`を確認します。単一のTargetCtx/TableCtxを処理終了まで維持します。entry操作をraw MMIOで
実装していません。途中失敗時は同じcontextで可能な限りtest entryをDeleteします。
残存状態が疑われる場合は、別processからDeleteせず`table_reset`を使用します。
