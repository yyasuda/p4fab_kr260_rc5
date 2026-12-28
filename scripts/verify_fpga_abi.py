#!/usr/bin/env python3
"""Verify the FPGA HWH and RTL against the ABI descriptor (FPGA half; the DTB and macb
driver half is scripts/verify-dtb-abi.py of p4fab_kr260_rc5_platform)."""

from __future__ import annotations

import hashlib
import pathlib
import re
import sys
import xml.etree.ElementTree as ET
import zipfile


def fail(message: str) -> None:
    raise SystemExit(f"ERROR: {message}")


if len(sys.argv) != 6:
    fail("usage: verify_fpga_abi.py XSA DESCRIPTOR REGISTER_LAYOUT REPOSITORY OUTPUT")

xsa, descriptor, layout, repo, output = map(pathlib.Path, sys.argv[1:])
for item in (xsa, descriptor, layout):
    if not item.is_file():
        fail(f"missing input: {item}")
if not repo.is_dir():
    fail(f"missing repository: {repo}")


def sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


values: dict[str, str] = {}
for line in descriptor.read_text(encoding="utf-8").splitlines():
    if not line or line.startswith("#"):
        continue
    if "=" not in line:
        fail(f"malformed descriptor line: {line}")
    key, value = line.split("=", 1)
    if not key or not value or key in values:
        fail(f"empty or duplicate descriptor field: {key}")
    values[key] = value

required = {
    "hardware_abi", "pl_generation", "csr_abi",
    "vnp4_physical_base", "vnp4_platform_aperture",
    "statistics_physical_base", "statistics_platform_aperture",
    "gem0_control_base", "gem0_fifo_status_base", "gem0_pause_config_base",
    "gem1_control_base", "gem1_fifo_status_base", "gem1_pause_config_base",
}
missing = sorted(required - values.keys())
if missing:
    fail(f"descriptor missing: {','.join(missing)}")

expected_instances = {
    "M_AXI_VNP4": ("vnp4_physical_base", "vnp4_platform_aperture"),
    "M_AXI_STATS": ("statistics_physical_base", "statistics_platform_aperture"),
    "gem0_csr": ("gem0_control_base", None),
    "gem0_pause_status": ("gem0_fifo_status_base", None),
    "gem0_pause_config": ("gem0_pause_config_base", None),
    "gem1_csr": ("gem1_control_base", None),
    "gem1_pause_status": ("gem1_fifo_status_base", None),
    "gem1_pause_config": ("gem1_pause_config_base", None),
}

with zipfile.ZipFile(xsa) as archive:
    hwh_names = [name for name in archive.namelist() if name.endswith(".hwh")]
    if not hwh_names:
        fail("XSA contains no HWH")
    memranges: dict[str, tuple[int, int]] = {}
    for name in hwh_names:
        root = ET.fromstring(archive.read(name))
        for node in root.iter("MEMRANGE"):
            instance = node.attrib.get("INSTANCE")
            base = node.attrib.get("BASEVALUE")
            high = node.attrib.get("HIGHVALUE")
            if instance in expected_instances and base and high:
                current = (int(base, 0), int(high, 0))
                if instance in memranges and memranges[instance] != current:
                    fail(f"conflicting HWH ranges for {instance}")
                memranges[instance] = current

if set(memranges) != set(expected_instances):
    fail(f"HWH instance mismatch: found={sorted(memranges)}")

rows: list[str] = []
occupied: list[tuple[int, int, str]] = []
for instance, (base_key, range_key) in expected_instances.items():
    actual_base, actual_high = memranges[instance]
    expected_base = int(values[base_key], 0)
    expected_size = int(values[range_key], 0) if range_key else 0x1000
    if (actual_base, actual_high) != (expected_base, expected_base + expected_size - 1):
        fail(
            f"HWH mismatch {instance}: actual=0x{actual_base:08X}-0x{actual_high:08X} "
            f"expected=0x{expected_base:08X}-0x{expected_base + expected_size - 1:08X}"
        )
    occupied.append((actual_base, actual_high, instance))
    rows.append(
        f"HWH\t{instance}\t0x{actual_base:08X}\t0x{actual_high:08X}\tPASS"
    )
for index, left in enumerate(sorted(occupied)):
    for right in sorted(occupied)[index + 1:]:
        if right[0] <= left[1]:
            fail(f"AXI overlap: {left[2]} and {right[2]}")

# Register-layout and access-width contract: these exact offsets are consumed by
# the macb driver and implemented by the unchanged 32-bit AXI-Lite CSR RTL.
handshake_rtl = (repo / "rtl/p4fab_gem1_handshake_csr.sv").read_text(encoding="utf-8")
pause_rtl = (repo / "rtl/p4fab_pause_config_csr.sv").read_text(encoding="utf-8")
for text, token, owner in (
    (handshake_rtl, "input  wire [31:0] s_axi_wdata", "handshake RTL"),
    (pause_rtl, "input wire [31:0] s_axi_wdata", "pause RTL"),
):
    if token not in text:
        fail(f"32-bit/register contract token missing in {owner}: {token}")
table = [line.split() for line in layout.read_text(encoding="utf-8").splitlines() if line and not line.startswith("#")]
if len(table) != 9:
    fail("register layout table")
# Each name must select the RTL register that the driver expects at that offset; a mere
# occurrence of the constant somewhere in the RTL is not enough.
squeezed = re.sub(r"\s+", "", pause_rtl)
signals = {
    "EXT_CFG_XOFF": "s_axi_rdata<={26'd0,shadow_xoff}", "EXT_CFG_XON": "s_axi_rdata<={26'd0,shadow_xon}",
    "EXT_CFG_REFRESH": "s_axi_rdata<=shadow_refresh", "EXT_CFG_STATUS": "s_axi_rdata<={16'h0001,last_error,",
    "EXT_CFG_CONTROL": "if(wdata_hold==2)", "EXT_CFG_ACTIVE_XOFF": "s_axi_rdata<={26'd0,committed_xoff}",
    "EXT_CFG_ACTIVE_XON": "s_axi_rdata<={26'd0,committed_xon}", "EXT_CFG_ACTIVE_REFRESH": "s_axi_rdata<=active_refresh",
    "EXT_CFG_GENERATION": "s_axi_rdata<=GENERATION_ID",
}
if {name for name, _ in table} != set(signals):
    fail("register layout names")
for name, offset in table:
    if f"8'h{int(offset, 0):02x}:{signals[name]}" not in squeezed:
        fail(f"pause RTL register mismatch: {name} {offset}")

output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(
    "\n".join([
        f"xsa={xsa.resolve()}", f"xsa_sha256={sha256(xsa)}",
        f"register_layout_sha256={sha256(layout)}",
        f"descriptor={descriptor.resolve()}", f"descriptor_sha256={sha256(descriptor)}",
        f"hardware_abi={values['hardware_abi']}", f"pl_generation={values['pl_generation']}",
        "access_width=32", "register_layout=dual-gem-datapath-v1",
        "source\tconsumer\tbase\thigh\tresult", *rows, "verification=PASS", "",
    ]), encoding="utf-8",
)
print(f"FPGA_ABI_PASS output={output}")
