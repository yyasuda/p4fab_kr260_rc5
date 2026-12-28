#!/usr/bin/env python3
"""Send a small number of fixed-length Ethernet test frames."""

import argparse
import socket
import time
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Send raw Ethernet frames; length excludes the 4-byte FCS"
    )
    parser.add_argument("interface")
    parser.add_argument("frame_length", type=int)
    parser.add_argument("count", type=int, nargs="?", default=1)
    args = parser.parse_args()

    if not 60 <= args.frame_length <= 1514:
        parser.error("frame_length must be between 60 and 1514 bytes")
    if not 1 <= args.count <= 100:
        parser.error("count must be between 1 and 100")

    mac_text = Path(f"/sys/class/net/{args.interface}/address").read_text().strip()
    source = bytes.fromhex(mac_text.replace(":", ""))
    destination = b"\xff" * 6
    ether_type = b"\x88\xb5"
    payload = bytes((index & 0xFF for index in range(args.frame_length - 14)))
    frame = destination + source + ether_type + payload

    with socket.socket(socket.AF_PACKET, socket.SOCK_RAW) as sock:
        sock.bind((args.interface, 0))
        for _ in range(args.count):
            sent = sock.send(frame)
            if sent != len(frame):
                raise RuntimeError(f"short send: {sent} of {len(frame)} bytes")
            time.sleep(0.02)

    print(f"sent {args.count} frame(s), {len(frame)} bytes each, on {args.interface}")


if __name__ == "__main__":
    main()
