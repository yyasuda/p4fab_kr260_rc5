#!/usr/bin/env python3
import argparse
import difflib
import json
import logging

from google.protobuf import json_format
from p4.config.v1 import p4info_pb2
import p4runtime_sh.shell as sh


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--grpc-addr", required=True)
    parser.add_argument("--p4info-json", required=True)
    args = parser.parse_args()

    logging.basicConfig(level=logging.DEBUG)
    sh.setup(
        device_id=1,
        grpc_addr=args.grpc_addr,
        election_id=(0, 1),
        config=None,
        ssl_options=sh.SSLOptions(True, None, None, None),
    )
    try:
        actual = sh.context.p4info
        expected = p4info_pb2.P4Info()
        with open(args.p4info_json, encoding="utf-8") as stream:
            json_format.Parse(json.dumps(json.load(stream)), expected)

        actual_json = json_format.MessageToJson(actual, preserving_proto_field_name=True, indent=2)
        expected_json = json_format.MessageToJson(expected, preserving_proto_field_name=True, indent=2)
        with open("p4info-rpc-actual.json", "w", encoding="utf-8") as stream:
            stream.write(actual_json)
        with open("p4info-canonical-expected.json", "w", encoding="utf-8") as stream:
            stream.write(expected_json)
        if actual != expected:
            print("P4INFO_RAW_PROTOBUF_PRESENCE_DIFF")
            print("".join(difflib.unified_diff(
                expected_json.splitlines(True), actual_json.splitlines(True),
                fromfile="canonical", tofile="rpc")), end="")
        normalized_actual = p4info_pb2.P4Info()
        normalized_actual.CopyFrom(actual)
        normalized_expected = p4info_pb2.P4Info()
        normalized_expected.CopyFrom(expected)
        if not normalized_actual.type_info.ListFields():
            normalized_actual.ClearField("type_info")
        if not normalized_expected.type_info.ListFields():
            normalized_expected.ClearField("type_info")
        assert normalized_actual == normalized_expected, (
            "RPC P4Info differs from canonical VNP4 P4Info after empty type_info normalization"
        )
        table = next(t for t in actual.tables if t.preamble.id == 34371721)
        action_ids = sorted(a.preamble.id for a in actual.actions)
        assert action_ids == [19714404, 26942823]
        assert table.preamble.name == "ThreeWayRouteProcessing.l2_fwd"
        assert table.size == 16
        assert len(table.match_fields) == 1
        assert table.match_fields[0].id == 1
        assert table.match_fields[0].bitwidth == 48
        action = next(a for a in actual.actions if a.preamble.id == 19714404)
        assert len(action.params) == 1
        assert action.params[0].id == 1
        assert action.params[0].bitwidth == 9
        print("STREAMCHANNEL_ARBITRATION_PASS device_id=1 election_id=0,1 primary=true")
        print("GET_FORWARDING_PIPELINE_CONFIG_PASS")
        print(f"table={table.preamble.name} id={table.preamble.id} size={table.size}")
        print(
            f"match={table.match_fields[0].name} id={table.match_fields[0].id} "
            f"bitwidth={table.match_fields[0].bitwidth} match_type={table.match_fields[0].match_type}"
        )
        for item in actual.actions:
            print(f"action={item.preamble.name} id={item.preamble.id}")
        print(f"param={action.params[0].name} id={action.params[0].id} bitwidth={action.params[0].bitwidth}")
        print("P4INFO_SEMANTIC_PROTOBUF_EQUAL_PASS empty_type_info_presence_normalized=true")
    finally:
        sh.teardown()


if __name__ == "__main__":
    main()
