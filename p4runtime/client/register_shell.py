"""Scalar RegisterEntry helpers for the pinned p4runtime-shell v0.0.6.

In an interactive shell use ``exec(open(PATH).read())`` and then call
``register_read(name, index)`` or ``register_write(name, index, value)``.
The upstream shell is not modified.
"""

from p4.v1 import p4runtime_pb2, p4data_pb2


def _active_shell():
    from p4runtime_sh import shell
    if shell.client is None or shell.context.p4info is None:
        raise RuntimeError("p4runtime-shell is not connected")
    return shell


def _resolve_register(name, shell):
    matches = []
    for register in shell.context.p4info.registers:
        full = register.preamble.name
        if name in (full, register.preamble.alias) or full.endswith("." + name):
            matches.append(register)
    if len(matches) != 1:
        raise KeyError("register {!r} has {} P4Info matches".format(name, len(matches)))
    register = matches[0]
    if not register.type_spec.HasField("bitstring") or not register.type_spec.bitstring.HasField("bit"):
        raise TypeError("only scalar unsigned bit<W> registers are supported")
    return register, register.type_spec.bitstring.bit.bitwidth


def _validate_index(register, index):
    if not isinstance(index, int) or isinstance(index, bool):
        raise TypeError("register index must be an integer")
    if index < 0 or index >= register.size:
        raise IndexError("register index {} is outside depth {}".format(index, register.size))


def _encode(value, bitwidth):
    if not isinstance(value, int) or isinstance(value, bool):
        raise TypeError("register value must be an integer")
    if value < 0 or value >= (1 << bitwidth):
        raise ValueError("register value does not fit bit<{}>".format(bitwidth))
    return value.to_bytes(max(1, (value.bit_length() + 7) // 8), "big")


def register_read(name, index, _shell=None):
    shell = _active_shell() if _shell is None else _shell
    register, bitwidth = _resolve_register(name, shell)
    _validate_index(register, index)
    entity = p4runtime_pb2.Entity(register_entry=p4runtime_pb2.RegisterEntry(
        register_id=register.preamble.id,
        index=p4runtime_pb2.Index(index=index),
    ))
    responses = list(shell.client.read_one(entity))
    entries = [item.register_entry for response in responses for item in response.entities if item.HasField("register_entry")]
    if len(entries) != 1 or not entries[0].HasField("data") or not entries[0].data.HasField("bitstring"):
        raise RuntimeError("Server did not return one scalar RegisterEntry")
    raw = entries[0].data.bitstring
    value = int.from_bytes(raw, "big")
    if value >= (1 << bitwidth):
        raise ValueError("Server returned a value wider than bit<{}>".format(bitwidth))
    return value


def register_write(name, index, value, _shell=None):
    shell = _active_shell() if _shell is None else _shell
    register, bitwidth = _resolve_register(name, shell)
    _validate_index(register, index)
    update = p4runtime_pb2.Update(type=p4runtime_pb2.Update.MODIFY)
    update.entity.register_entry.CopyFrom(p4runtime_pb2.RegisterEntry(
        register_id=register.preamble.id,
        index=p4runtime_pb2.Index(index=index),
        data=p4data_pb2.P4Data(bitstring=_encode(value, bitwidth)),
    ))
    shell.client.write_update(update)
