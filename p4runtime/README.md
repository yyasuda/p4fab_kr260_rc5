# P4Runtime development

このdirectoryはP4Fab KR260向けP4Runtime Server開発の入口である。ServerはRC5.2・RC5.3のもの（patch 0001〜0027）にpatch 0028を加えたもので、
固定upstreamへpatch 0001〜0028を適用し、Stage Aで生成したVNP4 driverを静的linkしてAArch64向けにbuildする（検証済みの識別値は`../docs/validation/rc5.4/`）。

## Directory roles

- `server/`: P4Runtime RPC serverとprocess lifecycle
- `backend/`: VNP4 generated driver/table APIへの変換層
- `proto/`: 使用するP4Runtime/P4Info schemaと生成規則
- `tests/`: host unit/integration test
- `docs/`: architecture、運用、再現手順

## 構成

- VNP4 2.5専用である。`iHalt10/vnp4_runtime_server` `e26eb33ad186cd580a5004e09b87d06f26ceb7c8`へ、`server/prepare_source.sh`が
  patch 0001〜0028を`PATCHES.sha256`の順に適用する。
- buildはx86_64 Linux HostでのAArch64 cross-buildで、test binaryはAArch64 QEMUで実行する
  （[build再現手順](docs/baseline/BUILD_REPRODUCTION.md)）。KR260上のnative buildは標準経路ではない。
- VNP4が生成したP4Infoを、唯一のID正本とする。pipeline名は`main_control`。`varbit`には対応しない。
- Exactに加えて、Ternary、LPM、Range、Optionalに対応する。実機検証済みの構成と制約は`../P4FAB_SPEC.md` §8を正本とし、
  未検証の組み合わせを対応済みと解釈しない。
- runtimeでのdefault action変更は、VNP4に公開APIがないため`UNIMPLEMENTED`とする。
- MMIO直接操作は、既存の検証済みaddressとoffset以外へ広げない。

VNP4 Counter Externのhardware defaultはclear-on-readである。標準P4Runtime Counter Readを
非破壊にする初期化、RM/reset lifecycle、必須回帰試験は
[Counter Read Mode設計契約](docs/COUNTER_READ_MODE.md)に従う。
