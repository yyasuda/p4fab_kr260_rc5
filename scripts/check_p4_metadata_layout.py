#!/usr/bin/env python3
"""Check the user metadata of the generated VNP4 IP against the P4 Board Interface.

usage: check_p4_metadata_layout.py XCI

The RTL is connected to the low 106 bits of the P4 metadata.  VNP4 writes the position of every
metadata field into USER_META_FORMAT of the XCI; the P4 source is not read here.  Each range below
must be exactly one field with this name (struct names are free).  More fields above bit 105 are
allowed: they stay inside the P4 program and do not reach the RTL.
"""

import json
import sys

PORT_WIDTH = 106
BOARD_INTERFACE = (  # field, high bit, low bit
    ("ingress_timestamp", 105, 42),
    ("recirc_count", 41, 34),
    ("egress_port", 33, 25),
    ("ingress_port", 24, 16),
    ("packet_length", 15, 0),
)


def fail(*lines):
    print("P4FAB_P4_METADATA_LAYOUT_FAIL", *lines, sep="\n  ", file=sys.stderr)
    raise SystemExit(1)


def read_fields(xci):
    """Return [(name, high, low)] from the text `name {length L start S end E} ...`."""
    try:
        with open(xci, encoding="utf-8") as stream:
            parameters = json.load(stream)["ip_inst"]["parameters"]["component_parameters"]
        text = parameters["USER_META_FORMAT"][0]["value"]
        words = text.replace("{", " ").replace("}", " ").split()
        if not words or len(words) % 7:
            raise ValueError(f"unexpected text: {text!r}")
        fields = []
        for i in range(0, len(words), 7):
            name, *rest = words[i : i + 7]
            if rest[0::2] != ["length", "start", "end"]:
                raise ValueError(f"unexpected entry: {words[i:i + 7]}")
            length, low, high = map(int, rest[1::2])
            if length != high - low + 1:
                raise ValueError(f"{name}: length {length} does not match [{high}:{low}]")
            fields.append((name, high, low))
        return fields
    except (OSError, KeyError, IndexError, TypeError, ValueError) as error:
        fail(f"cannot read USER_META_FORMAT of {xci}: {error!r}")


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    fields = read_fields(sys.argv[1])
    errors = []
    for leaf, high, low in BOARD_INTERFACE:
        found = [name for name, h, l in fields if (h, l) == (high, low)]
        if len(found) != 1 or found[0].split(".")[-1] != leaf:
            inside = [f"{n}[{h}:{l}]" for n, h, l in fields if h >= low and l <= high]
            errors.append(f"{leaf} must be at [{high}:{low}], found there: {', '.join(inside) or 'nothing'}")
    if errors:
        fail(
            *errors,
            "The five board fields must be the last members of the metadata struct, unchanged and in this order.",
            "Put your own fields before them (at the head of metadata_t), never after or between them.",
        )
    own = [f"{n}[{h}:{l}]" for n, h, l in fields if l >= PORT_WIDTH]
    print(f"P4_METADATA_LAYOUT=PASS width={max(h for _, h, _ in fields) + 1} own_fields={','.join(own) or 'none'}")


if __name__ == "__main__":
    main()
