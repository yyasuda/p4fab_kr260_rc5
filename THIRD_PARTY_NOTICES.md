# Third-party components and release review

P4Fab original source and original integration material are licensed under the top-level MIT `LICENSE`, copyright 2026 P4Fab contributors. That grant does not relicense third-party or generated material listed below.

## verilog-ethernet

`third_party/verilog-ethernet` is pinned as a Git submodule (`https://github.com/alexforencich/verilog-ethernet.git`) at commit `77320a9471d19c7dd383914bc049e02d9f4f1ffb`. Its MIT license text is retained in `third_party/verilog-ethernet/COPYING`.

## P4Runtime Server (vnp4_runtime_server)

The P4Runtime Server is built from the upstream project `iHalt10/vnp4_runtime_server` at commit `e26eb33ad186cd580a5004e09b87d06f26ceb7c8`, which is distributed under the MIT License:

> The MIT License (MIT)
>
> Copyright © 2026 Takeaki Oura, Vites Netwarking P4 Runtime Server contributors
>
> (The copyright line is quoted verbatim from the upstream `LICENSE` file, including its spelling.)

This repository does not contain the upstream source tree. `p4runtime/server/patches/0001`–`0027` are P4Fab modifications of that upstream code. P4Fab's own changes are covered by the top-level MIT `LICENSE`; the upstream code they modify and reproduce as context remains under the upstream MIT License, whose copyright and permission notice above must be retained. `p4runtime/server/prepare_source.sh` fetches the fixed upstream commit and applies the patches in order (`p4runtime/server/PATCHES.sha256`). The full upstream license text, including the permission notice, is included unmodified in `p4runtime/server/UPSTREAM_LICENSE`. It is a byte-for-byte copy of the upstream `LICENSE` file at that commit (SHA-256 `34a5e0ded21affbd466e0963e97d39b896ffca01d69dd540f533c18e31e53f12`).

The Server's Rust crate dependencies are resolved from the upstream `Cargo.lock` and remain under their own licenses. No Server binary is distributed; a user who distributes a binary built from this source is responsible for the notices of the crates linked into it, and for the AMD VNP4 driver library that the binary links statically.

## p4runtime-shell

The validated P4Runtime client is the official `p4runtime-shell` 0.0.6 (`https://github.com/p4lang/p4runtime-shell`, commit `bd97fb1c4b42d216fb7e601b14ff3ddee2596f14`), licensed under the Apache License 2.0. It is not included in this repository; users install it into their own virtual environment (`p4runtime/client/README.md`, `p4runtime/client/UPSTREAM.md`). Its transitive Python dependencies remain under their own licenses.

## Linux kernel

This repository contains no Linux kernel source, patch, or configuration. The kernel patch (GPL-2.0), the device tree, the boot script, and the scripts that build the Linux platform are in the separate repository `p4fab_kr260_rc5_platform`, together with their notices.

## AMD / Vitis Networking P4

Building the FPGA runtime requires AMD Vivado 2026.1, Vitis Networking P4 2.5 (`sdnet_p4`), and the CAM licenses (`hcam_base`, `hcam_advanced`). Users obtain the tools and licenses from AMD and accept AMD's terms themselves. A bitstream generated with a Hardware Evaluation license is subject to a time limit (`KNOWN_LIMITATIONS.md`).

This repository contains no AMD tool, license file, IP source, or generated artifact: no XCI, HDL, netlist, driver, header, P4Info, TargetConfig, `main.json`, DCP, bitstream, XSA, or runtime package. P4Fab source instantiates AMD IP and primitives and calls the generated driver API by name; the implementations come from the user's own AMD installation. The generated driver Makefile and its `x86.mak` are used in place from the user's generated IP; only the compiler commands are given.

Files that users generate remain subject to AMD's terms and are not covered by the P4Fab MIT grant. The files that VNP4 generates carry the notice that they contain confidential and proprietary information of AMD. A license to use a tool or an IP core does not by itself permit redistribution of what it generates. Check the agreement for each core with AMD before giving generated files or binaries, including a P4Runtime Server that links the generated driver, to anyone else.

Export and import laws can apply to the tools, the generated files, and their use. Users are responsible for compliance in their own countries.

## Exclusions from the P4Fab MIT grant

The top-level MIT license covers only P4Fab original source and original integration material. It does not cover verilog-ethernet beyond its own license, the upstream P4Runtime Server beyond its own MIT license and notice (`p4runtime/server/UPSTREAM_LICENSE`), p4runtime-shell, AMD tools/IP, or AMD/VNP4 generated artifacts.
