#!/usr/bin/env python3
"""usage: test_platform_contract.py [RUNTIME_MANIFEST PLATFORM_CONTRACT]     default: made from this repository's copies
Every one of the 27 values is changed alone, on either side; every change must be refused."""
import hashlib, os, pathlib, re, shutil, subprocess, sys, tempfile
root = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "scripts")); src = (root / "scripts/verify_platform_contract.py").read_text()
ABI = re.search(r'ABI = """(.*?)"""', src, re.S).group(1).split(); KEYS = ABI + ["hardware_abi_descriptor_sha256"]
tmp = pathlib.Path(tempfile.mkdtemp()); plat = tmp / "platform"; plat.mkdir()
desc = root / "linux-platform/manifests/hardware-abi.env"; layout = root / "linux-platform/manifests/csr-register-layout.tsv"
bad = 0; n = 0
if len(sys.argv) == 3: manifest, contract = (pathlib.Path(p).read_text() for p in sys.argv[1:3])
else:
    abi = re.sub(r"^format_version=.*\n", "", desc.read_text(), flags=re.M) + f"hardware_abi_descriptor_sha256={hashlib.sha256(desc.read_bytes()).hexdigest()}\n"
    manifest = "format_version=5\nmatching_identity_version=2\npackage_revision=10\n" + abi
    contract = "contract_version=1\n" + abi + "".join(l + "\n" for l in (root / "config/platform-compatibility.env").read_text().splitlines() if re.match("platform_version|csr_|kernel_", l))
    manifest += "".join(f"required_{l}\n" for l in contract.splitlines() if re.match("platform_version|csr_|kernel_", l))
REQ = ["platform_version", "csr_register_layout_sha256", "kernel_release", "kernel_build"]

def change(text, key):
    v = re.search(rf"^{key}=(.*)$", text, re.M).group(1)
    new = v[:-1] + ("1" if v[-1] != "1" else "2")
    return re.sub(rf"^{key}=.*$", f"{key}={new}", text, count=1, flags=re.M)

def run(mode, m, c=contract, live=0, compat=None):
    (tmp / "m").write_text(m); (plat / "platform-contract.env").unlink(missing_ok=True)
    if c is not None: (plat / "platform-contract.env").write_text(c)
    (plat / "check-platform.py").write_text(f"#!/bin/sh\necho stub $*\nexit {live}\n"); (plat / "check-platform.py").chmod(0o755)
    comp = root / "config/platform-compatibility.env"
    if compat: (tmp / "compat").write_text(compat(comp.read_text())); comp = tmp / "compat"
    cmd = [root / "scripts/verify_platform_contract.py", mode, "--manifest", tmp / "m", "--compat", comp]
    cmd += ["--descriptor", desc, "--layout", layout] if mode == "build" else ["--platform-dir", plat, "--mgmt-iface", "usb0"]
    r = subprocess.run([str(x) for x in cmd], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return r.returncode, r.stdout.strip().splitlines()[-1][:170] if r.stdout.strip() else ""

def expect(name, want_ok, result, names=None):
    global bad, n
    rc, out = result; ok = (rc == 0) == want_ok and (names is None or names in out); n += 1; bad += not ok
    print(f"{'PASS' if ok else 'FAIL'} {name}: {'accepted' if rc == 0 else 'refused'} | {out}")

assert len(KEYS) == 27
for mode in ("build", "install"):
    expect(f"{mode} matching pair", True, run(mode, manifest))
    for k in KEYS: expect(f"{mode} runtime changed {k}", False, run(mode, change(manifest, k)), k + ":")
for k in KEYS: expect(f"install contract changed {k}", False, run("install", manifest, change(contract, k)), k + ":")
for mode in ("build", "install"):
    expect(f"{mode} missing item", False, run(mode, re.sub(r"^gem1_role=.*\n", "", manifest, flags=re.M)))
    expect(f"{mode} duplicate item", False, run(mode, manifest + "gem1_role=datapath\n"))
    expect(f"{mode} format 6", False, run(mode, manifest.replace("format_version=5", "format_version=6", 1)))
    expect(f"{mode} descriptor not supported", False, run(mode, manifest, compat=lambda t: change(t, "hardware_abi_descriptor_sha256")))
# What the package itself requires.  RC51 is such a package's manifest as RC5.1 made it.
RC51 = re.sub(r"^required_.*\n", "", manifest, flags=re.M).replace("package_revision=10", "package_revision=1")
OLD = "6.8.0-1035-xilinx-06a1k2"; oldk = lambda t: re.sub(r"^((?:required_)?kernel_release)=.*$", rf"\1={OLD}", t, flags=re.M)
for mode in ("build", "install"):
    for k in REQ:
        expect(f"{mode} package requires another {k}", False, run(mode, change(manifest, "required_" + k)), k + ": package requires")
        expect(f"{mode} package lacks required_{k}", False, run(mode, re.sub(rf"^required_{k}=.*\n", "", manifest, flags=re.M)), "lacks required_" + k)
        expect(f"{mode} required_{k} twice", False, run(mode, manifest + f"required_{k}=x\n"), "duplicate")
    expect(f"{mode} RC5.1 package", False, run(mode, RC51), "RC5.1 or older")
    for r in ("1", "2", "9", "0", "-3", "x", "\u0663"): expect(f"{mode} revision {r!r}", False, run(mode, manifest.replace("package_revision=10", f"package_revision={r}")), "is not allowed")
    expect(f"{mode} revision 11", True, run(mode, manifest.replace("package_revision=10", "package_revision=11")))
expect("install RC5.1 package on RC5.1's kernel", False, run("install", RC51, oldk(contract)), "RC5.1 or older")
expect("install RC5.2 package, contract with RC5.1's kernel", False, run("install", manifest, oldk(contract)), OLD)
expect("install package for the old kernel on the old kernel", False, run("install", oldk(manifest), oldk(contract)), "supported=")
for k in REQ: expect(f"install package and table agree, platform has another {k}", False, run("install", manifest, change(contract, k)), k + ":")
expect("install no contract (RC5.1 platform)", False, run("install", manifest, None), "p4fab_kr260_rc5_platform")
expect("install contract lacks item", False, run("install", manifest, re.sub(r"^handshake_abi=.*\n", "", contract, flags=re.M)))
expect("install other platform version", False, run("install", manifest, change(contract, "platform_version")))
expect("install other kernel release", False, run("install", manifest, change(contract, "kernel_release")))
expect("install other kernel build", False, run("install", manifest, change(contract, "kernel_build")))
expect("install contract version 2", False, run("install", manifest, contract.replace("contract_version=1", "contract_version=2")))
expect("install contract matches but the running system does not", False, run("install", manifest, live=1))
shutil.rmtree(tmp); print(f"TOTAL {n} FAILED {bad}"); sys.exit(1 if bad else 0)
