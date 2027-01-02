# 5ポートP4Fab runtime手順（RC5.5、非DFX）

Linux platform（1段階目、`p4fab_kr260_rc5_platform`）はkernel、modules、initramfs、DTB、boot FITを持ち、FPGA runtime package（本repository）はbit.bin、P4Info、table tools、statistics、lifecycle helperを持つ。両者は`config/platform-compatibility.env`とhardware ABIで対応付け、build時とinstall時に検査する。

FPGA runtime packageはGitHub Releaseで配布せず、利用者が`make runtime`で生成する。Package IDとhashはそのbuildの識別であり、hardware ABIとは別である。

## 構成

| Port | P4 port bit（9-bit） | Statistics slot |
|---|---|---:|
| J10A | `0x001` | 1 |
| J10B | `0x002` | 0 |
| J10C/GEM1 | `0x004` | 3 |
| J10D/GEM0 | `0x008` | 4 |
| Recirculation | `0x080` | — |
| CPU/GEM2 | `0x100` | 2 |

P4の`ingress_port`は9-bit one-hot、`egress_port`は9-bit bitmask（仕様は`P4FAB_SPEC.md` §2）。Statistics slotの順序は`statistics-abi.env`（`five-port-v2`）に従う。

GEM0/GEM1はDATAPATH role、GEM2は通常macb。PAUSE初期値は`quantum=64 / refresh=1638 / XOFF=8 / XON=4`。

## Linux platform

導入、1回だけの起動、常用化、rollbackは、1段階目のrepositoryのREADMEに従う。`make runtime`と標準installは、kernel、initramfs、DTB、FIT、起動設定を変更しない。

## PL loadとlifecycle

標準installでは、KR260側の`target/install_runtime_remote.sh`が次を1回のsequenceとしてfail-fastで実行する（下記「標準install」）。

1. package SHA256SUMS、manifest、（Serverありの場合）Server SHA・YAML、USB管理interface、**Linux platform**（下記）、`~/p4fab-runtime`を確認する。ここまでに問題があれば、何も変更せずに止まる。合格した後にServerを停止する。
2. GEM0/GEM1の`external_fifo_reload`を読み、RUN/RUNなら`prepare.sh`、BOOTSTRAP/BOOTSTRAP（boot直後）なら省略、その他は停止する。
3. kernel release `6.8.0-1035-xilinx-p4fab-rc52` build #40、USB管理link（利用者が`MGMT_IFACE`で指定したinterface。下記「USB管理interfaceの指定」）、dual DATAPATH role、両GEMのBOOTSTRAPとMAC RE/TE offを確認する。
4. `p4fab-load`でbit.binを1回loadし、`current`を更新する。`p4fab-load`はloaderの部品であり、直接実行すると拒否する（RC5・RC5.1のpackageの`p4fab-load`と`load.sh`は、合わないkernelやDevice Treeでも書き込むことがある。直接実行しないこと）。
5. GEM0、GEM1の順に`apply.sh GEM 64 1638 8 4`、`rearm.sh GEM`を各1回実行し、両RUN、handshake `0x7`、initial XON issue/confirm、fault/timeout 0を`audit.sh`で確認する。
6. `table_reset`を実行し（失敗は無視しない）、Serverありの場合はmatching Serverを起動してlistenを確認する。

helperは実装済みCSR offsetだけへアクセスする。未実装範囲の連続readや推測MMIO writeは禁止する。

`make install`は上記load/APPLY/rearmをfail-fastで実行するが、Linux platform、FIT、BootFW、
QSPI、production boot設定を変更しない。kernel/role/management pathが不一致ならload前に停止する。

```bash
make install TARGET_HOST=<usb-management-host> TARGET_USER=ubuntu MGMT_IFACE=<kr260-usb-management-interface>
```

manifest format 5、endpoint count 5、firmware hash、generation、FIT configuration、Linux compatibilityをload前に検証する。同じpackage IDで内容が異なるpackageは拒否する。Package生成時には`statistics-abi.env`と実際に収容する`p4fab-stats`のsource identity、SHA-256、5ポートmapping、22-counter ABIも照合し、不一致をfail-fastで拒否する。bitstreamが、このsourceの統計RTLから作られたことも照合する（`scripts/statistics_rtl_identity.sh`）。以前のbuild treeのbitstreamはpackageにできない。

## P4 tableとstatistics

`table_reset`、generated APIによるInsert/GetByKey/Deleteを使う。raw MMIO table programmingは行わない。

`p4fab-stats`は次の22個の64-bit counterを扱う。

- 5ポートそれぞれの`ingress_packets`、`ingress_bytes`、`egress_packets`、`egress_bytes`：20個
- `p4_drop_packets`：1個
- `recirc_drop_packets`：1個。P4が要求した再循環を、Recirc storeの空き不足または回数上限（`recirc_count=254`）で拒否した回数（`P4FAB_SPEC.md` §4.3）

表示はJ10A `0x001`、J10B `0x002`、J10C/GEM1 `0x004`、J10D/GEM0 `0x008`、CPU/GEM2 `0x100`の順で、見出しに`port_mask`を示す。

runtime導入後は次のパスから実行する。

```bash
# 現在値をSNAPSHOTし、固定shadowから22 counterを表示
sudo "$HOME/p4fab-runtime/current/p4fab-stats" show

# live counterをclear（shadowの表示値は変更しない）
sudo "$HOME/p4fab-runtime/current/p4fab-stats" clear

# 前回の-c showからの区間の値を表示し、同時に次の区間を始める
sudo "$HOME/p4fab-runtime/current/p4fab-stats" -c show

# CONTROL writeを行わず、最後のshadowを表示
sudo "$HOME/p4fab-runtime/current/p4fab-stats" -n show
```

正確な区間測定では、trafficを停止してpipeline drainを待ち、`clear`後にtrafficを開始する。終了時にもdrainを待って`show`または`-c show`を実行する。trafficを止めずに計測するときは、`-c show`を繰り返す。区間の切替えでeventを取りこぼしたり、二重に数えたりしない（RC5.6以降のFPGA。条件は[Statistics ABI](docs/statistics-abi.md#control-11の区間の境界)）。`-c -n show`はusage errorであり、独立した`snapshot` commandはない。

register配置、SNAPSHOT/CLEAR semantics、counter read contractは[Statistics ABI](docs/statistics-abi.md#runtime-cli)、runtimeでの測定例は[Runtime validation](docs/runtime-validation.md#statistics-utility)を参照する。

Packageを独立検証する場合は次を実行する。

```bash
scripts/verify_runtime_statistics.sh build/five-port/runtime/release
```

`p4fab-stats --abi`はMMIOへアクセスせず、tool自身のABI/source identityをmachine-readable形式で表示する。

## Recovery

異常時は追加load/APPLY/rearm/rebootを自動実行しない（下記「起動時の自動load」も、1回の起動につき1度だけで、再試行しない）。USB SSHとUARTで状態を保存する。one-shot評価はproduction FITを変更しないため、必要なwarm rebootはユーザー指示のもとでproduction bootへ戻す（one-shotの前にrootfs modulesを切り替えた場合は、rebootの前にmodulesを戻す）。physical cold bootが必要ならユーザーへ電源OFF/ONを依頼する。Source-first DFX familyのfull/RM exchange/recoveryは`source_first_transaction.sh`のglobal-lock contractを使用し、P4Runtime Server稼働中には実行しない。

現行の標準installでは、非DFX sequenceを`target/install_runtime_remote.sh`に集約する。`make install`と`install_five_port_runtime.sh`はServerなし、`install_p4runtime.sh`はmatching Serverありで同じloaderを使用する。Serverありでは停止、PREPARE、`p4fab-load`一回、current確認、APPLY、REARM、audit、TableReset、Server起動、Host側P4Info取得確認の順で、失敗を無視しない。PREPAREの要否は`current`の有無ではなく、stage済みpackageの`runtime-helper/common.sh`で読んだGEM0/GEM1の`external_fifo_reload`で決める。RUN/RUNでは従来どおりPREPAREし、BOOTSTRAP/BOOTSTRAP（boot直後。`current`が残っていても同じ）ではPREPAREを省略する。混在・不明・読取り失敗では停止する。いずれの経路でも、Server停止とPREPAREの前に`--mgmt-iface`で指定されたUSB管理interfaceを確認し（下記「USB管理interfaceの指定」）、load前にkernel、管理link、dual DATAPATH role、両GEMのBOOTSTRAPとMAC RE/TE offを確認し（PL CSRには触れない）、満たさなければloadしない。復旧用stagingからも同じloaderをtarget userとして直接起動する。

## 稼働中のruntimeの識別

PL generation、hardware ABI、P4Infoは、packageが違っても同じことがある。稼働中のruntimeは次で識別する。

```bash
readlink "$HOME/p4fab-runtime/current"     # releases/<package-id>
grep -E '^(package_id|generation_id|source_commit)=' "$HOME/p4fab-runtime/current/runtime-manifest"
```

- `package_id`: 5つの入力（bitstream、P4Info、`main.json`、TargetConfig、hardware ABI descriptor）のSHA-256から決まる。
- `generation_id`: `p4fab_kr260.bit.bin`のSHA-256。PL generationとは別の値である。
- `source_commit`: buildに使ったGit commit。

自分でbuildしたpackageのIDは、release文書のIDと一致しない（`RELEASE.md`「identityと機能の同一性」）。installしたpackageのIDを記録しておくこと。

## RC5.4からの入れ替え

RC5.5で変わったのは、Host側のbuildとinstallの操作だけである。RTL、P4、P4Runtime Server、TargetConfigの生成、KR260で動くloaderとinstallerは、RC5.4と同じである。

- RC5.4で作って導入したpackageとServerは、そのまま使ってよい。入れ替える必要はない。
- 新しい操作を使うときは、tag `rc5.5`を新しいdirectoryに取得し、`config/local.mk`に設定を書いて（`config/local.mk.example`）、`make runtime-build`と`make runtime-install`を実行する（[RUNTIME_BUILD_PROCEDURE.md](RUNTIME_BUILD_PROCEDURE.md)「標準の操作」）。
- 元のpackageへ戻すときは、そのpackage、Server、YAMLを渡して、下記「標準install」をやり直す。

## RC5.3からの入れ替えと、戻すとき

RC5.4で変わったのはP4Runtime Serverだけで、RC5.5のServerはRC5.4と同じsourceである。RC5.3で作ったruntime packageと、そのpackageのServer YAMLをそのまま使い、Serverだけを作り直して、下記「標準install」で導入する。TargetConfigの内容は変わらないので、作り直さなくてよい。この組合せは実機で確認した（[docs/validation/rc5.4/](docs/validation/rc5.4/README.md)）。

1. tag `rc5.5`を新しいdirectoryに取得する。
2. packageを作ったときのVNP4 driver（RC5.3のbuild treeの`build/software/driver`）を指定して、Serverを作る。

   ```bash
   p4runtime/scripts/build_server.sh --driver-root /path/to/rc5.3-tree/build/software/driver \
     --output /path/to/new-server-build --fetch
   ```

3. 標準installに、RC5.3のpackage、新しいServer、そのSHA-256を渡す。FPGAはloadし直される。

driverを残していない場合は、`rc5.5`のsourceでStage Aから作り直す。

RC5.3のServerへ戻すときも、元のServerとSHA-256を渡して標準installをやり直す。Serverのlogはpackage IDごとに1つで、起動のたびに上書きされる。必要なら先に保存する。自動loadを使っている場合は、入れ替えた後に`sudo p4fab-autoload automatic`を実行し直す（下記「自動load」の節）。

## RC5.2からの入れ替えと、戻すとき

RC5.3、RC5.4、RC5.5は、RC5.2と同じLinux platform（version `rc5.2`）で動く。このrepositoryのsourceで作ったpackageを、下記「標準install」で導入するだけでよい。BootFW、FIT、QSPI、Linux platformは更新しない。

`p4fab-stats`はpackageに入っているので、一緒に入れ替わる。**古い`p4fab-stats`の写しを別に使わないこと。** 統計ABIが違う（`docs/statistics-abi.md`）。

RC5.2のpackageへ戻すときも、標準installを使う。ただしRC5.2では、複数frameの同時再循環で全portの転送が止まることがある。自動loadを使っている場合は、入れ替えた後に`sudo p4fab-autoload automatic`を実行し直す（下記「自動load」の節）。

## RC5・RC5.1のpackage

本repositoryのinstallerは、RC5・RC5.1のpackageを受け付けない。1段階目のLinux platform（version `rc5.2`）とはkernelが違うためで、Server停止より前に止まる。同じ機能を使うときは、このrepositoryのsourceでpackageを作り直す。

問題が起きたときの戻り先は標準Ubuntuである（1段階目の`docs/RECOVERY.md`）。RC5.1への復元は開発・検証環境だけで行い、完全な復元は保証しない（1段階目の`docs/MIGRATE_FROM_RC51.md`「戻すとき」）。

## 標準install

`make runtime-build`で作った完成品は、`make runtime-install`で導入する（[RUNTIME_BUILD_PROCEDURE.md](RUNTIME_BUILD_PROCEDURE.md)「標準の操作」）。中では、同じpackage IDのreleaseを転送前に確認してから、下記の`scripts/install_p4runtime.sh`を1回だけ実行する。直接実行した場合は、この確認はない（`p4fab-load`が、Server停止とPREPAREの後に確認する）。以下は、その内容と、直接実行するときの手順である。

Host側で次を用意する。

| 入力 | 内容 |
|---|---|
| `--package` | Stage Bで生成し、保全したruntime package directory（`runtime-manifest`を含む） |
| `--server` / `--server-sha256` | そのpackageのTargetConfig生成に使ったServer（`build_server.sh`の出力`vnp4rs`と`BUILD-IDENTITY.txt`の`SERVER_BINARY_SHA256`） |
| `--server-config` | `p4runtime/server/config/server-rc5-nondfx.yaml.example`をcopyしたYAML（MMIO `0xA0000000`/`1048576`、`cpuPort: eth2`）。`targetConfig`/`p4Info`はloaderが書き換える |
| `--grpc-addr` | Host側からServerへ到達できるKR260の`HOST:PORT`（必須。既定値はない） |
| `TARGET_HOST` / `TARGET_USER` | KR260のUSB管理interfaceのhost名（またはaddress）とuser。SSH/scpで接続でき、KR260上で非対話の`sudo -n`が使えること（loaderが確認する） |
| `MGMT_IFACE` | KR260側のUSB管理interface名（`ip -br link`で確認する。例: `enx<MAC>`）。必須で既定値はない。下記「USB管理interfaceの指定」 |
| `TARGET_STAGE_DIR` | KR260上の`/tmp/`配下の新規stageの接頭辞（実際のstageは`<接頭辞>-<package hash>-<Host側PID>`。package hashはpackage IDから`-rN`を除いた部分） |
| `P4RUNTIME_PYTHON` | install後のP4Runtime接続確認（`scripts/check_p4runtime_connection.py`）に使うp4runtime-shell 0.0.6 venvの`python`（必須。既定値はない。pathまたはPATH上のコマンド名） |

```bash
export TARGET_HOST=<kr260-management-host> TARGET_USER=ubuntu
export MGMT_IFACE=<kr260-usb-management-interface>
export TARGET_STAGE_DIR=/tmp/p4fab-p4runtime-<run-id>
export P4RUNTIME_PYTHON=/path/to/p4runtime-shell-venv/bin/python
cp p4runtime/server/config/server-rc5-nondfx.yaml.example /path/to/server.yaml
scripts/install_p4runtime.sh --package /path/to/release/<package-id> \
  --server /path/to/server-build/vnp4rs --server-sha256 <64-hex> \
  --server-config /path/to/server.yaml --grpc-addr <kr260-address>:50051
# P4FAB_P4RUNTIME_INSTALL_PASS package=<package-id>
```

KR260へ何かを送る前に、installerはHost側でpackageの互換性情報（下記「Linux platformの検査」）と次を確認し、満たさなければ転送せずに終了コード2で止まる。
- 必須入力（`--grpc-addr`、`TARGET_HOST`、`TARGET_USER`、`MGMT_IFACE`、`P4RUNTIME_PYTHON`）があること。`MGMT_IFACE`は下記「USB管理interfaceの指定」の文字種・長さに合い、`eth0`/`eth1`/`eth2`でないこと。`--grpc-addr`は`HOST:PORT`（port 1〜65535）であること。`TARGET_STAGE_DIR`は`/tmp/`配下であること。
- packageの必須fileと`SHA256SUMS`、Server SHA-256、YAMLの`targetConfig`/`p4Info`行と`/tmp`不使用。
- `P4RUNTIME_PYTHON`で接続確認scriptを実行できること（`--offline-check`でp4runtime-shellのimportとpackage P4Infoのparseだけを行う。接続はしない）。

install後のtable操作例はproduction `main.p4`用の`p4runtime/client/examples/rc5_forwarding.py`（`p4runtime/client/README.md`）。

- stageは毎回未使用の新規pathとする。`p4fab-load`は正常終了・異常終了の両方でstage内のpackage filesを消費するため、使用済みstageを再利用しない。
- Server YAMLはHostで作成し、`/tmp`を含めない（installerとloaderが拒否する）。`targetConfig`/`p4Info`は各1行とし、loaderが`~/p4fab-runtime/releases/<package-id>/`へ書き換える。KR260上には`~/p4fab-runtime/server-configs/<package-id>/server.yaml`として永続化され、同じpackageの再installでは書き換え後の内容が一致しなければ停止する（同じpackageへ別のYAMLを使う場合は別revisionのpackageとする）。
- install後は`/proc/<pid>/exe`のSHA-256、`current`、device上の`SHA256SUMS`、`audit.sh`、P4Info取得で識別する。名前やgenerationだけで判断しない。
- **warm reboot後**: FPGA runtimeはvolatileで、GEMは`bootstrap`、`current`は前回のpackageを指したまま起動する。この状態から同じpackage・Server・YAMLで新しいstageから標準installする。loaderは観測したGEM lifecycleで判定するため、この状態から標準installできる（実機確認済み）。`current`を手動で削除・退避して回避しないこと。

### Linux platformの検査

packageの`runtime-manifest`には、必要なLinux platformの情報が入っている。値は`config/platform-compatibility.env`から写される。

| 項目 | 内容 |
|---|---|
| `required_platform_version` | platformの版 |
| `required_kernel_release`、`required_kernel_build` | kernel名とbuild番号 |
| `required_csr_register_layout_sha256` | CSR配置表 |
| `hardware_abi_descriptor_sha256`とABIの26項目 | hardware ABI |

この情報がないpackage（RC5.1以前）と、値が違うpackageは、build時、転送前、KR260での変更前のどの検査でも拒否される。package revisionが10未満の場合も拒否される。

loaderは、Server停止・PREPARE・FPGA loadの前に、次を確認する。省略するoptionはない。

- KR260に導入済みのplatform（`/usr/lib/p4fab-platform/current/platform-contract.env`）のversion、kernel、hardware ABIが、packageと`platform-compatibility.env`に合うこと。
- 今動いているkernel、Device Tree、GEM、moduleが、そのplatformのものであること（1段階目の`check-platform.py --stage running`）。

不一致（FAIL）だけでなく、確認できない項目が残った場合（UNVERIFIED）も止まる。止まっても、動作中のP4Fabには影響しない。

### `~/p4fab-runtime`の作成

loaderを実行した利用者のhome directoryに`p4fab-runtime`がなければ、上の検査の後で作る（所有者はその利用者、permissionは0755）。手作業での作成は要らない。

- 既にあるdirectoryは、中身もpermissionも変えずに使う。
- 同名の通常file、symbolic link、他人の所有物、誰でも書けるdirectoryがある場合は止まる。内容を確かめ、自分で移動してからやり直す。
- `HOME`がその利用者のhomeと違う場合（`sudo`で環境を引き継いだ場合など）も止まる。

### USB管理interfaceの指定（`MGMT_IFACE`）

標準installは、KR260側のUSB管理interfaceを利用者が`MGMT_IFACE`で指定する。interface名は環境ごとに異なる。KR260上で`ip -br link`、`ip -br address`を実行し、SSHに使っているUSB Ethernetのinterface名を確認する。

- 全標準経路で同じ指定方法である: `install_p4runtime.sh`（Serverあり）、`install_five_port_runtime.sh`と互換名`install_runtime.sh`（Serverなし）、`make install`（環境変数またはmakeの引数）。
- Host側installerは、KR260へ接続する前に`MGMT_IFACE`を検査し、未設定・空・不正値では終了コード2で止まる（SSH/scpは行わない）。許す文字は先頭が英数字、以降が英数字と`_`、`.`、`-`で、全体で1〜15文字。`eth0`（GEM0/J10D）、`eth1`（GEM1/J10C）、`eth2`（GEM2/CPU port）は管理interfaceとして拒否する。
- Host側installerは値を`--mgmt-iface`としてKR260上の`target/install_runtime_remote.sh`へ渡す。loaderは同じ検査に加え、Server停止・PREPARE・FPGA loadの前に次を確認し、満たさなければ何も変更せずに停止する。
  - `/sys/class/net/<name>`が存在し、carrierが1であること。
  - 物理deviceを持ち、USB配下のdeviceであること。GEM（`ff0b0000`/`ff0c0000`/`ff0d0000`/`ff0e0000.ethernet`）でないこと。
  - SSHから実行している場合、`SSH_CONNECTION`が示すKR260側の接続先addressが、そのinterfaceに割り当てられたaddressであること（addressの所属を確認するもので、実際のpacket経路は測定しない）。
  - package内の`runtime-helper/common.sh`が、指定した名前を管理interfaceとして解決し、`require_management`がPASSすること。
- sudoは既定で環境変数を引き継がない（`env_reset`）。loaderは`MGMT_IFACE`を環境変数として継承させず、sudo内で位置引数から明示的に設定して、GEM lifecycle判定、PREPARE、load前提確認、APPLY、REARM、auditの各helperへ渡す。`sudo`の`env_keep`設定は不要である。
- KR260上でloaderを直接実行する場合（復旧用stagingからの再実行など）も`--mgmt-iface`が必須である。
- loaderが参照する`P4FAB_SYSFS_NET_ROOT`（`/sys/class/net`の代わりのdirectory）は、Host側mock回帰（`scripts/test_five_port_install.sh`）専用である。通常の実機installでは設定しない。

```bash
# KR260上で、stage済みのloaderを直接実行する場合
# loaderと同じdirectoryに verify_platform_contract.py と platform-compatibility.env が必要（Host側installerが転送する）
bash /tmp/<stage>/install_runtime_remote.sh --package /tmp/<stage>/package --mgmt-iface <kr260-usb-management-interface>
```

開発者がpackageのhelperを個別に実行する場合も、`MGMT_IFACE`を明示する（指定しないと、helperは検証環境のinterface名を既定値として使う）。

```bash
sudo env MGMT_IFACE=<kr260-usb-management-interface> bash "$HOME/p4fab-runtime/current/runtime-helper/audit.sh"
```

- **FPGA runtime未ロード時**（boot直後、loadが失敗した後等）は、PL CSRを読む`audit.sh`、`p4fab-stats`、PL addressへの`devmem`を実行しない（PLが応答せずbus errorで停止する）。状態確認はsysfs（`external_fifo_reload`、FPGA Manager state）とPS GEM registerに限定する。

## 起動時の自動load（`p4fab-autoload`）

起動後に、導入済みのpackageをloadし、P4Runtime Serverを起動する。**既定はManualで、何もしない。** cold bootとwarm rebootで実機確認した（2026-12-28、代表条件）。FPGA load自体の失敗と、`load.env`が途中で止まった状態からの復旧は、Host試験だけである。

### 導入と設定

```bash
TARGET_HOST=<host> TARGET_USER=<user> scripts/install_autoload.sh      # P4FAB_AUTOLOAD_INSTALL_PASS。mode=Manual
```

KR260で使うcommand:

| Command | 内容 |
|---|---|
| `p4fab-autoload status` | mode、設定、この起動での結果、FPGA load時刻、最後に終わった段階、Serverの有無を表示する。何も変更せず、PLも読まない |
| `sudo p4fab-autoload automatic` | 次の起動からAutomaticにする |
| `sudo p4fab-autoload manual` | 次の起動からManualにする。動作中のP4Fabは止めない。標準Ubuntuの稼働中にも使える |
| `sudo p4fab-autoload run` | Automaticと同じ処理を、いま1回だけ行う。失敗した後に、原因を直してから使う |
| `sudo p4fab-autoload uninstall` | 取り除く。`~/p4fab-runtime`（package、Server、設定、log）と動作中のServerは残る |

`automatic`は、**同じ起動中に`install_p4runtime.sh`による導入が最後まで成功し、Serverが動いているとき**だけ受け付ける。標準loaderは、導入に使ったpackage、Server、YAMLのSHA-256を成功記録に残す。`automatic`は、いま導入されているfileがその記録と一致する場合だけ、記録の値を`/etc/p4fab-autoload/settings.env`へ登録する。導入後にfileが変わっていれば拒否する。導入の処理中も拒否する。別のpackageを導入したときや、`install_autoload.sh`で更新したときは、もう一度`automatic`を実行する。それまでは起動時に何もloadしない。

### Automaticの処理

導入処理は、起動の約90秒後に始まる。4の中のplatform検査に時間がかかるので、FPGAのloadが始まるのはその後である。検証した環境では、起動の約135秒後だった（1回の測定。保証値ではない）。

1. 1段階目のkernel（version `rc5.2`）であることを確認する。管理用USB Ethernetのlinkを最大60秒待つ。
2. `current`、package、Server、YAMLが、設定の記録と一致することを確認する。packageは写しを作ってloadするので、標準loaderが、その写しと使うYAMLをもう一度、設定の値と比べる。
3. 1段階目の`p4fab-kernel-log.service`で、起動時のkernel logを記録する。
4. 標準loader（`install_runtime_remote.sh`）を実行する。**Hostからの標準installと同じfile、同じ順序**である: platform検査、load前提の確認、FPGA load、APPLY、REARM、audit、TableReset、Server起動。

どこかで止まると、その後の段階へは進まず、再試行もしない。Linux、USB管理通信、SSHには影響しない。自動loadが失敗しても、`systemctl --failed`には出ない（出すと、次の手動installのplatform検査が止まるため）。結果は`p4fab-autoload status`か`journalctl -u p4fab-autoload`で見る。

- 自動loadは、1回の起動につき1度だけである。先に手動でloadを始めていた場合や、Serverが動いている場合は、何もしない。
- 標準loaderは、手動でも自動でも同じlock（`/run/lock/p4fab-runtime.lock`）を取る。同時に始めると、後の方が何も変えずに止まる。
- `systemctl stop`／`restart p4fab-autoload.service`は拒否される。package更新時の自動再起動で、Serverが止まったり、FPGAが書き換わったりしないようにするためである。
- **VNP4の評価licenseの約48時間の停止は、自動loadでは防げない。** 定期的な再loadは行わない。`status`がloadからの経過時間を表示する。

### 自動loadを止める方法

| 使えるもの | 方法 |
|---|---|
| SSHまたはUART | 起動後およそ90秒以内にloginし、`sudo p4fab-autoload manual`。間に合えば、その起動のloadも行われない |
| UARTだけ（Linuxが使えない） | U-Bootで標準Ubuntuを1回起動する: `setenv boot_scripts boot-ubuntu.scr.uimg; run bootcmd`。自動loadは動かない。loginして`sudo p4fab-autoload manual` |
| PCだけ | microSDのFAT partitionに、空のfile `p4fab-autoload-off`を作る |

### 途中で止まったとき

標準loaderは、最初の変更からの経過を`/run/p4fab-runtime/load.env`に記録する（手動installも同じ）。再起動で消える。

| 項目 | 意味 |
|---|---|
| `result` | `running`、`PASS`、`FAIL`。`running`のままloaderがいなければ、`status`は`INTERRUPTED`と表示する |
| `done` | 最後に終わった段階: `runtime_root`、`server_stop`、`prepare`、`fpga_load`、`apply`、`rearm`、`audit`、`table_reset`、`server_start` |
| `step` | 実行中、または失敗した段階 |
| `fpga_load_started`、`fpga_load_finished` | FPGA loadの時刻と、起動からの秒数（起動直後は時計がずれることがあるため、両方を記録する） |

`fpga_load_started`だけがあるときは、FPGAの中身が分からない。PLのaddress（`audit.sh`、`p4fab-stats`、`devmem`）を読まないこと。原因を調べ、`sudo p4fab-autoload run`か標準installでやり直す。`GEM lifecycle`が混在して止まる場合は、再起動してからやり直す。
