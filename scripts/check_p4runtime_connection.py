#!/usr/bin/env python3
import argparse
import json
from google.protobuf import json_format
from p4.config.v1 import p4info_pb2
import p4runtime_sh.shell as sh

parser = argparse.ArgumentParser()
parser.add_argument("--grpc-addr")
parser.add_argument("--p4info-json", required=True)
parser.add_argument("--offline-check", action="store_true",
                    help="import p4runtime-shell and parse the P4Info, then exit without connecting")
args = parser.parse_args()
if not args.offline_check and not args.grpc_addr:
    parser.error("--grpc-addr is required")
expected = p4info_pb2.P4Info()
with open(args.p4info_json, encoding="utf-8") as stream:
    json_format.Parse(json.dumps(json.load(stream)), expected)
if args.offline_check:
    print(f"P4FAB_P4RUNTIME_CHECKER_READY tables={len(expected.tables)} actions={len(expected.actions)}")
    raise SystemExit(0)
sh.setup(device_id=1, grpc_addr=args.grpc_addr, election_id=(0, 1),
         config=None, ssl_options=sh.SSLOptions(True, None, None, None))
try:
    actual = sh.context.p4info
    normalized_actual = p4info_pb2.P4Info(); normalized_actual.CopyFrom(actual)
    normalized_expected = p4info_pb2.P4Info(); normalized_expected.CopyFrom(expected)
    if normalized_actual.type_info.ListFields() == []:
        normalized_actual.ClearField("type_info")
    if normalized_expected.type_info.ListFields() == []:
        normalized_expected.ClearField("type_info")
    if normalized_actual != normalized_expected:
        raise SystemExit("P4Info retrieved from Server does not match package P4Info")
    print("P4FAB_P4RUNTIME_P4INFO_READ_PASS")
    print(f"tables={len(actual.tables)} counters={len(actual.counters)} actions={len(actual.actions)}")
finally:
    sh.teardown()
