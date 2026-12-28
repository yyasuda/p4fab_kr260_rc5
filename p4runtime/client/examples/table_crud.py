#!/usr/bin/env python3
"""08b-2t: exercise one entry through the official p4runtime-shell API."""

import argparse
import logging

import p4runtime_sh.shell as sh


TABLE = "ThreeWayRouteProcessing.l2_fwd"
MATCH_FIELD = "headers.ethernet.dst_addr"
MATCH_VALUE = "02:00:00:00:02:01"
ACTION = "ThreeWayRouteProcessing.set_egress_port"
PARAM = "port"
PARAM_VALUE = "1"

TABLE_ID = 34371721
ACTION_ID = 19714404
MATCH_FIELD_ID = 1
PARAM_ID = 1


def entries():
    query = sh.TableEntry(TABLE)
    return list(query.read())


def verify_entry(entry):
    msg = entry.msg()
    assert msg.table_id == TABLE_ID, msg
    assert len(msg.match) == 1, msg
    assert msg.match[0].field_id == MATCH_FIELD_ID, msg
    assert msg.match[0].exact.value == bytes.fromhex("020000000201"), msg
    assert msg.action.action.action_id == ACTION_ID, msg
    assert len(msg.action.action.params) == 1, msg
    assert msg.action.action.params[0].param_id == PARAM_ID, msg
    assert int.from_bytes(msg.action.action.params[0].value, "big") == 1, msg
    print("ENTRY_VERIFY_PASS")
    print(msg)


def insert_read():
    before = entries()
    assert not before, f"server shadow is not empty before INSERT: {before}"
    print("PRE_INSERT_READ_EMPTY_PASS")

    entry = sh.TableEntry(TABLE)(action=ACTION)
    entry.match[MATCH_FIELD] = MATCH_VALUE
    entry.action[PARAM] = PARAM_VALUE
    request = entry.msg()
    verify_entry(entry)
    print(
        "INSERT_REQUEST_IDS "
        f"table={request.table_id} field={request.match[0].field_id} "
        f"action={request.action.action.action_id} "
        f"param={request.action.action.params[0].param_id}"
    )
    entry.insert()
    print("INSERT_RPC_PASS")

    after = entries()
    assert len(after) == 1, f"expected one entry after INSERT, got {len(after)}"
    verify_entry(after[0])
    print("READ_AFTER_INSERT_PASS count=1")


def delete_read():
    before = entries()
    assert len(before) == 1, f"expected one entry before DELETE, got {len(before)}"
    verify_entry(before[0])
    print("PRE_DELETE_READ_PASS count=1")

    entry = sh.TableEntry(TABLE)
    entry.match[MATCH_FIELD] = MATCH_VALUE
    request = entry.msg()
    assert request.table_id == TABLE_ID
    assert request.match[0].field_id == MATCH_FIELD_ID
    print(
        "DELETE_REQUEST_IDS "
        f"table={request.table_id} field={request.match[0].field_id}"
    )
    entry.delete()
    print("DELETE_RPC_PASS")

    after = entries()
    assert not after, f"expected empty table after DELETE, got {len(after)} entries"
    print("READ_AFTER_DELETE_EMPTY_PASS count=0")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("phase", choices=("insert-read", "delete-read"))
    parser.add_argument("--grpc-addr", required=True, metavar="KR260_ADDRESS:50051")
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
        table = next(t for t in sh.context.p4info.tables if t.preamble.id == TABLE_ID)
        assert table.preamble.name == TABLE
        assert table.match_fields[0].id == MATCH_FIELD_ID
        action = next(a for a in sh.context.p4info.actions if a.preamble.id == ACTION_ID)
        assert action.preamble.name == ACTION
        assert action.params[0].id == PARAM_ID
        print("ARBITRATION_AND_P4INFO_PASS")
        if args.phase == "insert-read":
            insert_read()
        else:
            delete_read()
    finally:
        sh.teardown()


if __name__ == "__main__":
    main()
