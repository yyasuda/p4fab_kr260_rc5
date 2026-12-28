#!/usr/bin/env python3
"""Send deterministic Ethernet frames with an explicit destination MAC."""

import argparse
import socket
import time
from pathlib import Path


def mac_bytes(value: str) -> bytes:
    try:
        address = bytes.fromhex(value.replace(":", ""))
    except ValueError as error:
        raise argparse.ArgumentTypeError("MAC address must use aa:bb:cc:dd:ee:ff") from error
    if len(address) != 6:
        raise argparse.ArgumentTypeError("MAC address must contain exactly 6 bytes")
    return address


def ether_type(value: str) -> int:
    try:
        number = int(value, 0)
    except ValueError as error:
        raise argparse.ArgumentTypeError("EtherType must be an integer") from error
    if not 0 <= number <= 0xFFFF:
        raise argparse.ArgumentTypeError("EtherType must fit in 16 bits")
    return number


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Send raw Ethernet frames; length excludes the 4-byte FCS"
    )
    parser.add_argument("interface")
    parser.add_argument("destination", type=mac_bytes)
    parser.add_argument("frame_length", type=int)
    parser.add_argument("count", type=int, nargs="?", default=1)
    parser.add_argument("--ether-type", type=ether_type, default=0x88B5)
    args = parser.parse_args()

    if not 60 <= args.frame_length <= 1514:
        parser.error("frame_length must be between 60 and 1514 bytes")
    if not 1 <= args.count <= 100:
        parser.error("count must be between 1 and 100")

    mac_text = Path(f"/sys/class/net/{args.interface}/address").read_text().strip()
    source = mac_bytes(mac_text)
    header = args.destination + source + args.ether_type.to_bytes(2, "big")
    payload = bytes((index & 0xFF for index in range(args.frame_length - len(header))))
    frame = header + payload

    with socket.socket(socket.AF_PACKET, socket.SOCK_RAW) as sock:
        sock.bind((args.interface, 0))
        for _ in range(args.count):
            sent = sock.send(frame)
            if sent != len(frame):
                raise RuntimeError(f"short send: {sent} of {len(frame)} bytes")
            time.sleep(0.02)

    print(
        f"sent {args.count} frame(s), {len(frame)} bytes each, "
        f"da={args.destination.hex(':')}, sa={source.hex(':')}, "
        f"ethertype=0x{args.ether_type:04x}, interface={args.interface}"
    )


if __name__ == "__main__":
    main()
