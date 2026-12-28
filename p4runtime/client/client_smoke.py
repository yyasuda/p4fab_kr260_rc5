#!/usr/bin/env python3
"""Offline P4Info and p4runtime-shell API smoke test; opens no network channel."""

import argparse
import importlib.metadata as metadata
import json
from pathlib import Path
import sys

import grpc
from google.protobuf import json_format
from p4.config.v1 import p4info_pb2
from p4.v1 import p4runtime_pb2
import p4runtime_sh.shell as sh


EXPECTED = {
    "p4runtime-shell": "0.0.6",
    "p4runtime": "1.4.1",
    "grpcio": "1.85.0",
    "protobuf": "3.20.3",
    "ipython": "7.31.1",
    "jedi": "0.17.2",
}


def verify_distribution(name, version, distribution=None):
    actual = metadata.version(name)
    assert actual == version, f"{name}: expected {version}, got {actual}"
    dist = distribution or metadata.distribution(name)
    direct_url = dist.read_text("direct_url.json")
    assert not direct_url, f"host-local/direct install is not allowed: {name}: {direct_url}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--p4info", required=True, type=Path)
    args = parser.parse_args()

    if sys.version_info[:2] != (3, 10):
        parser.error("validated Python version is 3.10.x")
    if not args.p4info.is_file():
        parser.error(f"P4Info file does not exist: {args.p4info}")

    for name, version in EXPECTED.items():
        verify_distribution(name, version)

    p4info = p4info_pb2.P4Info()
    with args.p4info.open(encoding="utf-8") as stream:
        json_format.Parse(json.dumps(json.load(stream)), p4info)
    sh.context.set_p4info(p4info)

    table = sh.context.get_table("ThreeWayRouteProcessing.l2_fwd")
    action = sh.context.get_action("ThreeWayRouteProcessing.set_egress_port")
    assert table.preamble.id == 34371721
    assert table.match_fields[0].id == 1 and table.match_fields[0].bitwidth == 48
    assert action.preamble.id == 19714404
    assert action.params[0].id == 1 and action.params[0].bitwidth == 9

    entry = sh.TableEntry(table.preamble.name)(action=action.preamble.name)
    entry.match["headers.ethernet.dst_addr"] = "02:00:00:00:02:01"
    entry.action["port"] = "1"
    message = entry.msg()
    assert isinstance(message, p4runtime_pb2.TableEntry)
    assert message.table_id == 34371721
    assert message.match[0].field_id == 1
    assert message.match[0].exact.value == bytes.fromhex("020000000201")
    assert message.action.action.action_id == 19714404
    assert message.action.action.params[0].param_id == 1
    assert int.from_bytes(message.action.action.params[0].value, "big") == 1
    assert grpc.__version__ == "1.85.0"

    print("P4RUNTIME_CLIENT_IMPORT_PASS")
    print("P4INFO_PARSE_AND_ID_LOOKUP_PASS")
    print("TABLE_ENTRY_REQUEST_CONSTRUCTION_PASS")
    print("NETWORK_CONNECTIONS_OPENED=0")


if __name__ == "__main__":
    main()
