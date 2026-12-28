#!/usr/bin/env python3
"""Match an FPGA runtime against the Linux platform: 26 ABI items, the descriptor SHA, and the
platform version, register layout and kernel that the runtime package itself requires.

  build    --manifest M --compat C --descriptor D --layout L
           before a runtime package is finished; D and L are this repository's copies
  install  --manifest M --compat C --platform-dir DIR --mgmt-iface IF
           on the KR260, before PREPARE and load; DIR defaults to the active platform

'install' also runs the platform's own check of the running kernel, device tree and GEMs,
because a matching contract file does not show what is running.  Exit 0 only if all match.
No PL address is accessed."""
import argparse, hashlib, os, subprocess, sys

ABI = """pl_generation csr_abi endpoint_count fabric_port_j10b fabric_port_j10a fabric_port_j10c fabric_port_j10d
fabric_port_cpu_gem2 gem0_role gem1_role gem2_role vnp4_physical_base vnp4_platform_aperture statistics_physical_base
statistics_platform_aperture gem0_control_base gem0_fifo_status_base gem0_pause_config_base gem1_control_base
gem1_fifo_status_base gem1_pause_config_base handshake_abi bootstrap_handshake run_handshake fit_configuration
hardware_abi""".split()
SHA = "hardware_abi_descriptor_sha256"
REQUIRED = ["platform_version", "csr_register_layout_sha256", "kernel_release", "kernel_build"]      # required_* in the manifest


def stop(m): sys.exit(f"PLATFORM_CONTRACT_FAIL {m}")


def env(path, needed):
    out = {}
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except OSError as e:
        stop(f"cannot read {path}: {e.strerror}. Build and install p4fab_kr260_rc5_platform first."
             if path.endswith("platform-contract.env") else f"cannot read {path}: {e.strerror}")
    for line in lines:
        if not line or line.startswith("#"): continue
        k, eq, v = line.partition("=")
        if k in needed and (k in out or not v): stop(f"duplicate or empty {k} in {path}")
        if eq: out[k] = v
    missing = [k for k in needed if k not in out]
    if missing: stop(f"{path} lacks {' '.join(missing)}")
    return out


def file_sha(path): return hashlib.sha256(open(path, "rb").read()).hexdigest()


def main():
    a = argparse.ArgumentParser(); a.add_argument("mode", choices=("build", "install"))
    a.add_argument("--manifest", required=True); a.add_argument("--compat", required=True)
    a.add_argument("--descriptor"); a.add_argument("--layout")
    a.add_argument("--platform-dir", default="/usr/lib/p4fab-platform/current"); a.add_argument("--mgmt-iface"); a = a.parse_args()
    m = env(a.manifest, ABI + [SHA, "format_version"])
    if m["format_version"] == "5":
        if m.get("matching_identity_version") != "2": stop("unsupported matching identity version")
    elif m["format_version"] != "4": stop("unsupported runtime manifest format")
    c = env(a.compat, REQUIRED + [SHA, "minimum_package_revision"])
    if not any("required_" + k in m for k in REQUIRED):
        stop("this package does not say which Linux platform it needs (RC5.1 or older); use the installer of its own release with that release's kernel, or build the package again")
    m = env(a.manifest, ["required_" + k for k in REQUIRED] + ["package_revision"] + ABI + [SHA])
    rev = m["package_revision"]
    if not rev.isascii() or not rev.isdigit() or int(rev) < int(c["minimum_package_revision"]):
        stop(f"package_revision {rev} is not allowed; {c['minimum_package_revision']} or higher is needed (P4FAB_PACKAGE_REVISION)")
    if a.mode == "build":
        if not (a.descriptor and a.layout): stop("--descriptor and --layout are required")
        p = env(a.descriptor, ABI); p[SHA] = file_sha(a.descriptor); p["csr_register_layout_sha256"] = file_sha(a.layout)
        pinned = [SHA, "csr_register_layout_sha256"]
    else:
        if not a.mgmt_iface: stop("--mgmt-iface is required")
        path = os.path.realpath(a.platform_dir)
        p = env(path + "/platform-contract.env", ABI + ["contract_version", SHA] + REQUIRED)
        if p["contract_version"] != "1": stop("unsupported contract version")
        pinned = REQUIRED + [SHA]
    bad = [f"{k}: runtime={m[k]} platform={p[k]}" for k in ABI + [SHA] if m[k] != p[k]]
    bad += [f"{k}: supported={c[k]} platform={p[k]}" for k in pinned if c[k] != p[k]]
    bad += [f"{k}: package requires {m['required_' + k]}, supported={c[k]}" for k in REQUIRED if m["required_" + k] != c[k]]
    if a.mode == "install":
        bad += [f"{k}: package requires {m['required_' + k]}, platform={p[k]}" for k in REQUIRED if m["required_" + k] != p[k]]
    if bad: stop("; ".join(bad))
    if a.mode == "install":
        r = subprocess.run([path + "/check-platform.py", "--dir", path, "--stage", "running", "--mgmt-iface", a.mgmt_iface],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if r.returncode: stop("the running system does not match its contract:\n" + r.stdout)
    print(f"PLATFORM_CONTRACT_PASS mode={a.mode} items={len(ABI)} descriptor={m[SHA]} kernel={m['required_kernel_release']}")


main()
