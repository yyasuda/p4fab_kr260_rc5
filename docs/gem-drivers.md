# GEM0/GEM1 External FIFO driver

## Architecture

- GEM0 → J10D、SGMII、PHY address 4
- GEM1 → J10C、RGMII、PHY address 8、共有MDIO owner
- GEM2 → CPU port、通常の`macb`

GEM0/GEM1はDevice Tree上のDATAPATH roleです。driverのmanagement-only modeはDMA/NAPI/data IRQを使わず、PHY、phylink、MDIO、clock、PM、MAC controlとLinux–PL lifecycleを管理します。packet dataはPL External FIFOを通るため、GEM0/GEM1 netdevを通常のLinux packet interfaceとして使用しません。

## Source

基準はUbuntu Noble `linux-xilinx 6.8.0-1035.36`です。patchは1段階目のrepositoryの`kernel/patches/`にあり、`macb.h`、`macb_main.c`、`cdns,macb.yaml`の最終差分を含みます。両GEMがDATAPATHで、GEM1がPHY@4/@8の共有MDIOを管理します。

## Lifecycle and PAUSE

| GEM | Handshake | PAUSE status | PAUSE config |
|---|---:|---:|---:|
| GEM0 | `0xA0101000` | `0xA0102000` | `0xA0103000` |
| GEM1 | `0xA0104000` | `0xA0105000` | `0xA0106000` |

正本は1段階目のrepositoryの`abi/hardware-abi.env`です。本repositoryの`linux-platform/manifests/hardware-abi.env`はその写しで、`config/platform.mk`との一致も検査します。

PL load後のBOOTSTRAPはhandshake `0x6`（READY=0、IDLE=1、ALIVE=1）、rearm後のRUNは`0x7`です。runtimeはPREPARE、load、APPLY、rearmの順序とgeneration/fault gateを守ります。未実装offsetの連続readや推測MMIO writeは行いません。

両GEMはIEEE 802.3x classic PAUSE RX/TXを使います。初期値はquantum 64、refresh 1638、XOFF 8、XON 4です。混雑時のXOFF/refresh、解消後のXON、initial XON completionを確認します。PFCは未対応です。

## Build, diagnostics, recovery

source preparation、固定config、buildは1段階目のrepository（`p4fab_kr260_rc5_platform`）にあります。Kernel releaseは`6.8.0-1035-xilinx-p4fab-rc52`です。Kernel、small initramfs、rootfs modulesは同一build setで揃えます。

`runtime-helper/audit.sh`でrole、generation、handshake、MAC/FIFO select、PAUSE、faultを確認します（PL load後のみ。USB管理interfaceを`sudo env MGMT_IFACE=<interface> bash .../audit.sh`のように明示します。[RUNTIME.md](../RUNTIME.md)「USB管理interfaceの指定」）。link/PHY/MDIOは`ip -br link`、`ethtool`、kernel logでも確認します。fault、AXI error、completion timeout、管理経路喪失時は後続操作を止め、USB SSH/UARTで状態を保存します。
