# Clone前のシステム準備

## USB Ethernet管理

KR260へUSB Ethernet adapterを接続し、J10C/J10Dとは独立したSSH経路を用意します。interface名を`eth0`等に固定せず、次で検出します。

```bash
ip -br link
ip -br address
ip route
systemctl is-active ssh
systemctl is-active NetworkManager
systemctl is-active systemd-networkd
```

interface名（例: `enx<MAC>`）とaddressは環境ごとに異なります。NetworkManagerならMACに結び付いたconnection profile、systemd-networkdなら`.link`/`.network`を用いて、実環境の名称とIPを永続化します。既存networkを変更する前に設定とrollback方法を保存してください。本repositoryはhost package導入やnetwork設定変更を自動実行しません。

管理PCから`ssh ubuntu@<usb-management-address>`が再起動後にも成立することを確認します。

確認したKR260側のinterface名は、標準installで`MGMT_IFACE`として指定します（必須、既定値なし）。installerとloaderは、そのinterfaceが存在し、carrierがあり、USB配下のdeviceで、GEM（`eth0`/`eth1`/`eth2`）ではなく、SSH sessionの接続先addressがそのinterfaceに割り当てられていること（実際のpacket経路の測定ではありません）を、FPGA load前に確認します（[RUNTIME.md](../RUNTIME.md)「USB管理interfaceの指定」）。interface名をinstallerに合わせて変更する必要はありません。

## UART recovery

検証構成は管理PCの`/dev/ttyUSB1`、115200 bps、8N1です。

```bash
picocom -b 115200 /dev/ttyUSB1
```

device名はhost依存です。login promptへの送受信を確認し、USB SSHとUARTの両方が成立するまでone-shot bootやruntime loadを開始しません。

## J10C/J10Dからの移行

GEM1/J10CとGEM0/J10DはDATAPATH roleでExternal FIFOを管理します。PHY/phylink/MDIOはLinux driverが維持しますが、通常のDMA/NAPI packet interfaceではありません。既存管理接続がJ10C/J10Dに依存する場合、先にUSB SSHへ移行してください。

このrepositoryはrelease binary assetを配布しません（source-first）。clone後は`git submodule status`で固定submodule（`77320a9471d19c7dd383914bc049e02d9f4f1ffb`）を確認し、自身で生成したLinux platformとFPGA runtimeは、各手順の検証script（manifestとSHA-256の照合）で確認します。Linux platformの導入と起動は1段階目のrepositoryのREADMEを参照してください。

GEM0/J10D (`eth0`)とGEM1/J10C (`eth1`)をNetworkManagerの対象外にする設定は、1段階目の
`p4fab_kr260_rc5_platform`が導入します。P4FabのLinuxで起動したときだけ有効です。
USB EthernetとGEM2 (`eth2`)は対象外です。
