# Reproducible P4Runtime client environment

公式`p4runtime-shell` v0.0.6を、system Pythonを変更せずuser-owned virtual environmentへ構築する。
検証対象はCPython 3.10.12 / Linux x86_64である。他のPython/platformは未検証として扱う。

## Files

- `requirements.txt`: 利用者が明示的に導入するdirect dependency
- `constraints.txt`: 検証済みruntime transitive dependency closure
- `UPSTREAM.md`: tag/commit/source/license identity
- `client_smoke.py`: Serverへ接続しないP4Info/API smoke test（RC4 RM-A P4Info専用。RC5では`examples/rc5_forwarding.py check-p4info`を使う）
- `examples/validate_grpc.py`: arbitrationとP4Info identityの確認例
- `examples/rc5_forwarding.py`: **RC5・RC5.1 production `main.p4`**（P4Infoは同一）の`forwarding` table操作例
- `examples/table_crud.py`: RC4 DFX RM-A用のINSERT / Read / DELETE例（歴史記録。RC5のP4Infoには存在しないtableを使う）
- `register_shell.py`: upstream Shellを変更せず標準`RegisterEntry`を操作するwrapper

## Network installation

```bash
python3 --version                 # 3.10.xを確認
python3 -m venv /path/to/venv
/path/to/venv/bin/python -m pip install \
  --disable-pip-version-check pip==22.0.2 setuptools==59.6.0
/path/to/venv/bin/python -m pip install \
  --disable-pip-version-check \
  --constraint p4runtime/client/constraints.txt \
  --requirement p4runtime/client/requirements.txt
/path/to/venv/bin/python -m pip check
```

`sudo`やsystem-wide pipを使用しない。Python 3.10以外ではこのlockを検証済みとみなさない。
初回installにはPyPI accessが必要である。
pip/setuptoolsはclient runtime dependencyではないが、検証環境のinstaller identityを固定するため
bootstrap commandとconstraintsへ記録している。

## Smoke test

RPC、Server起動、hardware accessは行わない。RC5では、package内のP4Infoを指定して次を実行する。

```bash
/path/to/venv/bin/python p4runtime/client/examples/rc5_forwarding.py check-p4info \
  --p4info-json /path/to/release/<package-id>/p4fab.p4info.json
# P4INFO_RC5_FORWARDING_PASS {...}
```

`client_smoke.py`はRC4 RM-AのP4Info（`ThreeWayRouteProcessing.l2_fwd`）専用である。RC5のP4Infoを与えるとassertionで停止する。

## Offline reuse

Offline installを行う場合は、online環境でこのlockに対応するplatform-specific wheel setを取得し、
そのwheel setのSHA-256 manifestを別途管理して`--no-index --find-links`で導入する必要がある。
source-first policyではwheelをGit/Release assetへ収録しない。offline wheelhouseは
検証していないので、offlineでの再現性は未確認である。

## P4Runtime操作例（RC5）

標準installでServerが起動していることを確認してから実行する。`--grpc-addr`には自身のKR260のaddressを指定する。

| P4Info上の名前 | ID（RC5 P4Info `b0866b81…`） |
|---|---|
| table `RecircRegisterCounterProcessing.forwarding`（Exact、size 16） | 34712420 |
| match field `headers.ethernet.dst_addr`（bit<48>） | 1 |
| action `RecircRegisterCounterProcessing.forward`、param `port_mask`（bit<9>、id 1） | 21550959 |
| action `RecircRegisterCounterProcessing.drop` | 23531203 |
| action `RecircRegisterCounterProcessing.default_to_j10b`（default action） | 21553946 |

`port_mask`は9-bitのegress bitmaskで、値は次のとおり。複数bitを指定するとMulticastになる（例: `0x00e`＝J10B＋J10C＋J10D）。

| 宛先 | 値 |
|---|---|
| J10A | `0x001` |
| J10B | `0x002` |
| J10C | `0x004` |
| J10D | `0x008` |
| Recirculation | `0x080` |
| CPU | `0x100` |

```bash
PY=/path/to/venv/bin/python
EX=p4runtime/client/examples/rc5_forwarding.py
P4INFO=/path/to/release/<package-id>/p4fab.p4info.json
$PY $EX check-p4info --p4info-json "$P4INFO"          # Serverへ接続しない名前/ID確認
$PY $EX show   --grpc-addr <kr260-address>:50051
$PY $EX insert --grpc-addr <kr260-address>:50051 --dst-mac 02:00:00:00:00:b2 --port-mask J10C
$PY $EX modify --grpc-addr <kr260-address>:50051 --dst-mac 02:00:00:00:00:b2 --port-mask 0x008
$PY $EX modify-drop --grpc-addr <kr260-address>:50051 --dst-mac 02:00:00:00:00:b2
$PY $EX delete --grpc-addr <kr260-address>:50051 --dst-mac 02:00:00:00:00:b2
```

各phaseは、接続後にServerのP4Infoが上表の名前とIDに一致することを確認し、不一致なら書き込まずに停止する。
- 一致しない例: 自身でP4を変更した場合や、非Exact検証用packageの場合。
- P4Infoを変えた場合は、scriptの`EXPECTED`をそのP4Infoに合わせる。

同じ操作は、実機で確認した（INSERT→J10C、MODIFY→J10D、MODIFY drop、DELETE→default J10B）。ただし、そのときに使ったのは同等の内部scriptである。本scriptはoffline確認だけを行った（P4Info照合と、request messageのID・`port_mask` encoding）。実機での実行は未確認である。

## P4Runtime操作例（RC4 DFX RM-A、歴史記録）

以下はRC4のRM-A runtime用であり、RC5のP4Infoでは動作しない。
`table_crud.py`はtableが空であることを確認して1 entryをINSERTし、別起動で同じentryをDELETEする。

```bash
/path/to/venv/bin/python p4runtime/client/examples/validate_grpc.py \
  --grpc-addr <kr260-address>:50051 \
  --p4info-json /path/to/rm-a/p4info/p4fab.p4info.json

/path/to/venv/bin/python p4runtime/client/examples/table_crud.py \
  --grpc-addr <kr260-address>:50051 insert-read

/path/to/venv/bin/python p4runtime/client/examples/table_crud.py \
  --grpc-addr <kr260-address>:50051 delete-read
```

登録例は`02:00:00:00:02:01 -> set_egress_port(port=1)`である。実行前にP4Info、TargetConfig、
generated driver、active RMが同じartifact familyであることを確認する。Server稼働中に外部utilityの
TableReset/Insert/DeleteやDFX切替を並行実行しない。

## Register Shell wrapper

Register対応P4Infoへ接続した公式p4runtime-shell v0.0.6内で、repositoryのwrapperを読み込む。

```python
exec(open("/path/to/p4fab_kr260_rc5/p4runtime/client/register_shell.py").read())
register_write("aligned_register", 0, 12345)
register_read("aligned_register", 0)
```

初期対応はscalar unsigned `bit<W>`のsingle-index Read / MODIFYだけである。wildcard、INSERT、DELETE、
struct、reset/clearには対応しない。Registerの値はhardwareを正本とし、Server shadowは使用しない。
