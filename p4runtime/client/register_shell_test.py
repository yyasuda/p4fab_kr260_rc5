import importlib.util
import pathlib
import unittest
from types import SimpleNamespace

from p4.config.v1 import p4info_pb2, p4types_pb2
from p4.v1 import p4runtime_pb2, p4data_pb2

spec = importlib.util.spec_from_file_location("register_shell", pathlib.Path(__file__).with_name("register_shell.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def fixture():
    register = p4info_pb2.Register(size=4)
    register.preamble.id = 384247182
    register.preamble.name = "RegisterFixtureProcessing.unaligned_register"
    register.preamble.alias = "unaligned_register"
    register.type_spec.bitstring.bit.bitwidth = 13
    return register


class FakeClient:
    def __init__(self): self.update = None
    def write_update(self, update): self.update = update
    def read_one(self, entity):
        self.read_entity = entity
        response = p4runtime_pb2.ReadResponse()
        response.entities.add().register_entry.CopyFrom(p4runtime_pb2.RegisterEntry(
            register_id=384247182, index=p4runtime_pb2.Index(index=2),
            data=p4data_pb2.P4Data(bitstring=b"\x12\x34")))
        return iter([response])


class WrapperTest(unittest.TestCase):
    def setUp(self):
        self.client = FakeClient()
        self.shell = SimpleNamespace(client=self.client, context=SimpleNamespace(p4info=p4info_pb2.P4Info(registers=[fixture()])))

    def test_read_and_name_resolution(self):
        self.assertEqual(module.register_read("unaligned_register", 2, self.shell), 0x1234)
        self.assertEqual(self.client.read_entity.register_entry.register_id, 384247182)

    def test_write_builds_modify(self):
        module.register_write("unaligned_register", 1, 0x101, self.shell)
        self.assertEqual(self.client.update.type, p4runtime_pb2.Update.MODIFY)
        self.assertEqual(self.client.update.entity.register_entry.data.bitstring, b"\x01\x01")

    def test_bounds_and_width(self):
        with self.assertRaises(IndexError): module.register_read("unaligned_register", 4, self.shell)
        with self.assertRaises(ValueError): module.register_write("unaligned_register", 0, 0x2000, self.shell)


if __name__ == "__main__": unittest.main()
