# RC5.2 release notes

新規導入とRC5.1からの移行を、代表条件で実機確認した（2026-12-28、[validation/rc5.2/](validation/rc5.2/README.md)）。2つのrepositoryのtag `rc5.2`を組み合わせて使う（[../RELEASE.md](../RELEASE.md)）。

## 変わったこと

- Linux platformを、別のrepository `p4fab_kr260_rc5_platform`でsourceから作れるようにした。BootFWはAMD標準の1.07を使い、独自BootFWは要らない。
- kernel名を`6.8.0-1035-xilinx-p4fab-rc52`にした。標準UbuntuやRC5.1のkernelと並べて導入できる。
- packageが必要とするplatformをmanifestに記録し、合わなければServer停止より前に止める。
- `~/p4fab-runtime`を自動で作る。
- 起動時の自動load（`p4fab-autoload`）を加えた。既定は無効。

FPGA、P4、P4Runtime Serverの機能は、RC5.1と同じである。

## 知っておくこと

- sourceだけを配布する。Vivado 2026.1とVNP4 2.5のlicenseは利用者が用意する。
- VNP4の評価licenseで作ったFPGAは、load後およそ48時間で転送が止まることがある。
- 非DFX版である。確認していない項目は[../KNOWN_LIMITATIONS.md](../KNOWN_LIMITATIONS.md)にある。

## RC5・RC5.1で見つかった問題

RC5・RC5.1の修正版は出さない。RC5.2へ移行すること。

| 問題 | RC5・RC5.1での影響 | RC5.2 |
|---|---|---|
| packageの中の`p4fab-load`を直接実行すると、kernelやDevice Treeを確かめずにFPGAへ書き込む | 標準Ubuntuや別のplatformで実行すると、合わないFPGAがloadされる | `p4fab-load`は標準loaderからの実行だけを受け付ける |
| packageの中の`load.sh`を直接実行すると、kernelは確かめるが、Device TreeのABI、世代、addressを確かめない | 同じkernel名で別のDevice Treeを使う環境で、合わないFPGAがloadされる | packageに`load.sh`を入れない。標準loaderがDevice Treeまで確かめる |
| 標準installerが、合わないkernelをServer停止とPREPAREの後で拒否する | FPGAは書き換わらないが、動作中のServerが止まる | Server停止より前に拒否する |
| packageがどのLinux platform用か記録していない | 取り違えに気付きにくい | manifestに記録し、build時、転送前、導入前に照合する |

**すでに作ったRC5・RC5.1のpackageは、RC5.2の公開後も直らない。** 残っているpackageの`p4fab-load`と`load.sh`を直接実行しないこと。標準installer以外では使わないこと。

## 移行

手順は`p4fab_kr260_rc5_platform`の`docs/MIGRATE_FROM_RC51.md`にある。

- RC5・RC5.1のpackageは使えない。RC5.2のsourceで作り直す。
- 問題が起きたときの戻り先は標準Ubuntuである。RC5.1への完全な復元は保証しない。
- BootFWを1.07へ更新した後は、以前の独自BootFWへ戻さない。1.07では、RC5.1の元のboot scriptはCPU portを使えるようにしない。
