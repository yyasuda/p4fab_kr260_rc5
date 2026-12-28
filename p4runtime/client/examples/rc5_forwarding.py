#!/usr/bin/env python3
"""RC5 production main.p4: forwarding table operation example (official p4runtime-shell 0.0.6).

Table   RecircRegisterCounterProcessing.forwarding  (Exact, key headers.ethernet.dst_addr bit<48>)
Actions RecircRegisterCounterProcessing.forward(port_mask bit<9>)
        RecircRegisterCounterProcessing.drop()
        RecircRegisterCounterProcessing.default_to_j10b()  (default action)

port_mask is the 9-bit egress bitmask of P4FAB_SPEC.md section 2:
J10A=0x001 J10B=0x002 J10C=0x004 J10D=0x008 RECIRC=0x080 CPU=0x100 (0 = drop).

`check-p4info` validates a P4Info JSON file without connecting to a Server.
All other phases connect, check the Server's P4Info against the expected
names and IDs, and stop on any mismatch before writing.
"""

import argparse
import json
import sys

TABLE = "RecircRegisterCounterProcessing.forwarding"
MATCH_FIELD = "headers.ethernet.dst_addr"
FORWARD = "RecircRegisterCounterProcessing.forward"
DROP = "RecircRegisterCounterProcessing.drop"
DEFAULT = "RecircRegisterCounterProcessing.default_to_j10b"
PARAM = "port_mask"

# IDs of the RC5 P4Info (SHA-256 b0866b81356bb63b5e9ae411c551c180ffbdbe46fe624b4ab91345a5d9e51926).
EXPECTED = {
    "table_id": 34712420,
    "match_field_id": 1,
    "match_bitwidth": 48,
    "forward_id": 21550959,
    "drop_id": 23531203,
    "default_id": 21553946,
    "param_id": 1,
    "param_bitwidth": 9,
}
PORT_MASKS = {"J10A": 0x001, "J10B": 0x002, "J10C": 0x004, "J10D": 0x008, "RECIRC": 0x080, "CPU": 0x100}


def summarize(tables, actions):
    """Return the IDs found for the RC5 names; tables/actions are dicts keyed by name."""
    t = tables.get(TABLE)
    if t is None:
        raise SystemExit(f"P4INFO_MISMATCH: table {TABLE} not found")
    mf = t["match_fields"].get(MATCH_FIELD)
    if mf is None:
        raise SystemExit(f"P4INFO_MISMATCH: match field {MATCH_FIELD} not found")
    fwd = actions.get(FORWARD)
    if fwd is None or DROP not in actions or DEFAULT not in actions:
        raise SystemExit("P4INFO_MISMATCH: forward/drop/default_to_j10b action not found")
    param = fwd["params"].get(PARAM)
    if param is None:
        raise SystemExit(f"P4INFO_MISMATCH: {FORWARD} has no parameter {PARAM}")
    found = {
        "table_id": t["id"],
        "match_field_id": mf["id"],
        "match_bitwidth": mf["bitwidth"],
        "forward_id": fwd["id"],
        "drop_id": actions[DROP]["id"],
        "default_id": actions[DEFAULT]["id"],
        "param_id": param["id"],
        "param_bitwidth": param["bitwidth"],
    }
    refs = set(t["action_refs"])
    if not {found["forward_id"], found["drop_id"], found["default_id"]} <= refs:
        raise SystemExit(f"P4INFO_MISMATCH: table action refs {sorted(refs)}")
    if found != EXPECTED:
        diff = {k: (EXPECTED[k], found[k]) for k in EXPECTED if EXPECTED[k] != found[k]}
        raise SystemExit(f"P4INFO_MISMATCH (expected, found): {diff}")
    print("P4INFO_RC5_FORWARDING_PASS", json.dumps(found, sort_keys=True))
    return found


def from_json_file(path):
    with open(path, encoding="utf-8") as stream:
        d = json.load(stream)
    tables = {
        t["preamble"]["name"]: {
            "id": t["preamble"]["id"],
            "match_fields": {m["name"]: {"id": m["id"], "bitwidth": m["bitwidth"]} for m in t.get("matchFields", [])},
            "action_refs": [a["id"] for a in t.get("actionRefs", [])],
        }
        for t in d.get("tables", [])
    }
    actions = {
        a["preamble"]["name"]: {
            "id": a["preamble"]["id"],
            "params": {p["name"]: {"id": p["id"], "bitwidth": p["bitwidth"]} for p in a.get("params", [])},
        }
        for a in d.get("actions", [])
    }
    return tables, actions


def from_server(p4info):
    tables = {
        t.preamble.name: {
            "id": t.preamble.id,
            "match_fields": {m.name: {"id": m.id, "bitwidth": m.bitwidth} for m in t.match_fields},
            "action_refs": [a.id for a in t.action_refs],
        }
        for t in p4info.tables
    }
    actions = {
        a.preamble.name: {
            "id": a.preamble.id,
            "params": {p.name: {"id": p.id, "bitwidth": p.bitwidth} for p in a.params},
        }
        for a in p4info.actions
    }
    return tables, actions


def parse_mask(text):
    if text.upper() in PORT_MASKS:
        return PORT_MASKS[text.upper()]
    value = int(text, 0)
    if not 0 <= value <= 0x1FF:
        raise argparse.ArgumentTypeError("port_mask must be within 0..0x1ff")
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("phase", choices=("check-p4info", "show", "insert", "modify", "modify-drop", "delete"))
    parser.add_argument("--p4info-json", help="P4Info JSON (required for check-p4info)")
    parser.add_argument("--grpc-addr", help="Server address HOST:PORT (required except check-p4info)")
    parser.add_argument("--dst-mac", default="02:00:00:00:00:b2", help="Exact key (destination MAC)")
    parser.add_argument("--port-mask", type=parse_mask, default=PORT_MASKS["J10C"],
                        help="9-bit egress mask, number or port name (default J10C=0x004)")
    args = parser.parse_args()

    if args.phase == "check-p4info":
        if not args.p4info_json:
            parser.error("check-p4info requires --p4info-json")
        summarize(*from_json_file(args.p4info_json))
        return
    if not args.grpc_addr:
        parser.error(f"{args.phase} requires --grpc-addr")

    import p4runtime_sh.shell as sh  # imported here so that check-p4info needs no Server

    sh.setup(device_id=1, grpc_addr=args.grpc_addr, election_id=(0, 1), config=None,
             ssl_options=sh.SSLOptions(True, None, None, None))
    try:
        summarize(*from_server(sh.context.p4info))

        def show(label):
            entries = list(sh.TableEntry(TABLE).read())
            print(label, "TABLE_COUNT", len(entries))
            for e in entries:
                print(e.msg())

        if args.phase == "show":
            show("SHOW")
        elif args.phase in ("insert", "modify"):
            e = sh.TableEntry(TABLE)(action=FORWARD)
            e.match[MATCH_FIELD] = args.dst_mac
            e.action[PARAM] = str(args.port_mask)
            e.insert() if args.phase == "insert" else e.modify()
            print(f"{args.phase.upper()}_PASS dst={args.dst_mac} port_mask=0x{args.port_mask:03x}")
            show("AFTER")
        elif args.phase == "modify-drop":
            e = sh.TableEntry(TABLE)(action=DROP)
            e.match[MATCH_FIELD] = args.dst_mac
            e.modify()
            print(f"MODIFY_DROP_PASS dst={args.dst_mac}")
            show("AFTER")
        elif args.phase == "delete":
            e = sh.TableEntry(TABLE)
            e.match[MATCH_FIELD] = args.dst_mac
            e.delete()
            print(f"DELETE_PASS dst={args.dst_mac}")
            show("AFTER")
    finally:
        sh.teardown()


if __name__ == "__main__":
    sys.exit(main())
