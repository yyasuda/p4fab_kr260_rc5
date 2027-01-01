# P4Runtime Server build reproduction

Server buildには、用途の異なる2つの経路がある。混同しないこと。

| 経路 | script | 入力 | 用途 |
|---|---|---|---|
| 利用者向けbuild | `p4runtime/scripts/build_server.sh` | 自身のStage A driver（`<BUILD_DIR>/software/driver`） | 自身のP4/bitstreamとmatchingなServerを作り、TargetConfig生成とinstallに使う |
| 開発者向け125件回帰 | `p4runtime/scripts/run_server_qemu_regression.sh` | 非配布の固定fixture store（固定upstream checkout、fixture、baseline driver） | patch列の内部qualification（試験内容と合格基準は固定） |

両経路とも、Server本体のbuildは`build_server.sh`で行う。
- upstream `e26eb33ad186cd580a5004e09b87d06f26ceb7c8`にpatch 0001〜0028を適用する（`prepare_source.sh`、`PATCHES.sha256`）。
- Cargo.toml、Cargo.lock、build.rsが変わっていないことを確認する。
- driverを静的linkする（build.rsの既定、`cargo:rustc-link-lib=static=vitisnetp4drv`）。
- Rust 1.90.0で、`--target aarch64-unknown-linux-gnu --locked --offline`のdebug buildを行う。

## 1. 利用者向けbuild

```bash
p4runtime/scripts/build_server.sh \
  --driver-root "$BUILD_DIR/software/driver" \
  --output /path/to/new/server-build \
  [--upstream URL_OR_LOCAL_CLONE] [--rust-env FILE] [--linker PATH] [--fetch]
```

- repository rootはscriptの位置から決まる。開発者固有の絶対pathは必要ない。
- `--rust-env`は任意。Rust 1.90.0をsourceするfileがある場合に指定する（例: `RUSTUP_HOME`、`CARGO_HOME`、`PATH`を設定するfile）。指定しない場合は`PATH`上の`cargo`/`rustc`を使う。どちらの場合も`rustc 1.90.0`でなければ停止する。
- 依存crateの取得:
  - `Cargo.lock`の依存（crates.ioとgit依存の`p4runtime`）が`CARGO_HOME`にない初回は、`--fetch`を付ける。`cargo fetch --locked`を実行するため、network accessが必要。
  - 取得済みであれば、`--fetch`なしのoffline buildになる。
  - offline buildで依存が不足している場合は、`cargo test --no-run`の段階で失敗して停止する。
- upstreamの既定は公式GitHub URLである。commitは`prepare_source.sh`で固定されるため、local cloneを`--upstream`に指定しても、同じcommitでなければ停止する。
- Host要件:
  - `aarch64-linux-gnu-gcc`（`--linker`で指定可）
  - libclang（bindgen）、`protoc`、`git`
- 出力（新規directory。既存なら停止する）:

| file | 内容 |
|---|---|
| `vnp4rs`, `vnp4rs-test` | Server binary、`src/lib.rs`のunit test binary |
| `BUILD-IDENTITY.txt` | 次の識別情報: upstream、PATCH_MANIFEST_SHA256、PATCHED_TREE、Cargo.toml/Cargo.lock/build.rsのSHA、driverの`.a`と`defs.h`のSHA、link方式、binaryのSHA |
| `driver-input.sha256` | 使用したdriverの全file SHA。build後に再照合する |
| `link-evidence.txt` | build scriptの`output`から取得したlink指示 |
| `toolchain.txt`, `commands.log`, `cargo-*.log`, `SHA256SUMS` | 環境、実行command、log |

link証跡は、cargoの表示ではなく`cargo-target/.../build/vnp4rs-*/output`から取得する。build scriptが再実行されないとき、cargoは表示しないためである。

binaryのSHA-256は、出力directoryのpathによって変わる（debug infoと、panic位置の文字列にsource pathが埋め込まれるため）。identityは、source、driver、link、binaryの各SHAの組で記録する。

## 2. 開発者向け125件回帰

```bash
p4runtime/scripts/run_server_qemu_regression.sh \
  --output /path/to/new/regression \
  --artifact-root /path/to/artifact-root \
  --qemu /path/to/qemu-aarch64 \
  [--rust-env FILE] [--linker PATH] [--sysroot DIR] [--driver-root DIR]
```

`--artifact-root`、`--qemu`、`--rust-env`、`--linker`は、それぞれ環境変数でも指定できる:
`P4FAB_SERVER_ARTIFACT_ROOT`、`P4FAB_QEMU_AARCH64`、`P4FAB_RUST_ENV`、`P4FAB_AARCH64_LINKER`。

artifact root（配布しない固定fixture）には、固定upstream checkout、fixture、baseline driver、R5 generation入力が入っている。これらは配布しない。

scriptは次を行う:
- upstream HEAD、`PATCHES.sha256`、patch 0019〜0028の存在、全fixtureのSHAを検査する。
- `build_server.sh`でbuildする。
- R5のTargetConfigを生成し、DriverIndexが`forward` 0、`drop` 1、`default_to_j10b` 2であることを確認する。
- 固定fixtureを割り当てたQEMU回帰（`--test-threads=1`）を実行し、`test result: ok. 125 passed; 0 failed`を合格基準とする。

`--driver-root`を省略すると、artifact rootの固定baseline driverを使う（従来の標準回帰）。Stage A driverでbuildしたServerを回帰する場合は、`--driver-root <BUILD_DIR>/software/driver`を指定する。両方のdriverで125/125を確認した。

fixtureの割当は次のとおり。`fixtures/table`は、generic Table/Pipelineには使用しない。

| 環境変数 | fixture |
|---|---|
| `VNP4_P4INFO_JSON` / `VNP4_TARGET_CONFIG_JSON` / `VNP4_PROGRAM_JSON` | `fixtures/standard-table/` |
| `VNP4_ACTION_ID_*` | `fixtures/current/` |
| `VNP4_REGISTER_*` / `VNP4_REGISTER_SV` | `fixtures/register/` |
| `VNP4_COUNTER_*` / `VNP4_COUNTER_SV` | `fixtures/counter/` |
| `VNP4_GLOBAL_ACTION_*` | `fixtures/global-action/` |
| `VNP4_OPTIONAL_FIELDMASK_*` | `fixtures/optional-field-mask/` |

## 3. TargetConfig

利用者向けbuildの`vnp4rs`を使い、`p4runtime/scripts/generate_target_config.sh`で生成する（`RUNTIME_BUILD_PROCEDURE.md`）。TargetConfigのbyte列は実行ごとに変わり得る（`ActionList`のkey順）。内容は、key順を正規化して比較する。

## 4. patchの追加

検証済みのpatch列は0001〜0028である（PATCHED_TREE `7d43b97a82a40c82805d0f1ee4e519124396d5e8`、QEMU回帰125件）。patchを追加するときは、patch本体、`PATCHES.sha256`、`prepare_source.sh`の適用リストを同時に更新し、clean sourceの生成、全回帰、識別値の記録を行う。

KR260上のnative buildは標準経路ではない。
