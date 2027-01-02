#!/usr/bin/env python3
"""make runtime-build and make runtime-install with the real Makefile and the real workflow script.

Vivado, the Server build, QEMU, the packager and the installer are replaced by small programs in a
copy of the source, so this needs neither Vivado nor a KR260 and connects to nothing.  It tests the
order, the reuse and the refusals, not the contents of a real build.
"""
import hashlib
import os
import re
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STAGES = ["stage-a", "server", "targetconfig", "stage-b"]

# One program for every replaced step.  $0 decides which one.  Output contents depend on the P4.
STUB = r'''#!/bin/bash
set -eu
T=@T@; name=$(basename "$0"); p4=$(sha256sum "$T/src/p4/main.p4" | cut -c1-64); sha() { sha256sum "$1" | cut -c1-64; }
step() {  # log the call; then fail, stay silent or hang when the test asks for it
  echo "$1" >> "$T/calls"; [[ $(cat "$T/hang" 2>/dev/null) != "$1" ]] || { touch "$T/hanging"; sleep 60; }
  [[ $(cat "$T/edit" 2>/dev/null) != "$1" ]] || echo "// edited" >> "$T/src/p4/main.p4"
  [[ ! -e $T/p4error || $1 != stage-a ]] || { cat "$T/p4error"; exit 7; }
  [[ $(cat "$T/fail" 2>/dev/null) != "$1" ]] || { echo "$1 broke" >&2; exit 7; }
  [[ $(cat "$T/silent" 2>/dev/null) != "$1" ]] || exit 0; }
opt() { local n=$1; shift; while (($#)); do [[ $1 != "$n" ]] || { echo "$2"; return; }; shift; done; }
case $name in
build-make)
  for x; do [[ $x != BUILD_DIR=* ]] || b=${x#*=}; done; ip=$b/p4/vivado_project/ip/vitis_net_p4_core
  echo "MAKEFLAGS=${MAKEFLAGS:-} $*" >> "$T/args"
  mkdir -p "$ip/src/verilog" "$b/p4/p4info" "$b/software/driver/"{lib,include} "$b/five-port/"{artifacts,reports}
  for f in "$ip/main.json" "$ip/vitis_net_p4_core.xci" "$ip/src/verilog/vitis_net_p4_core_pkg.sv" "$b/p4/p4info/p4fab.p4info.json" "$b/p4/"{runtime-config.env,provenance.env,input-identity.env,generation-guard.txt} \
    "$b/software/driver/lib/libvitisnetp4drv."{a,so} "$b/software/driver/include/vitis_net_p4_core_defs.h" "$b/five-port/artifacts/p4fab_five_port."{bit,xsa} "$b/five-port/reports/statistics_rtl_identity.txt"; do echo "$(basename "$f") $p4 $(cat "$T/salt" 2>/dev/null)" > "$f"; done
  step stage-a; echo RUNTIME_BUILD_INPUTS_PASS;;
build_server.sh)
  o=$(opt --output "$@"); d=$(opt --driver-root "$@"); mkdir "$o" "$o/cargo-target"; echo "server $p4" > "$o/vnp4rs"; echo "$RUSTUP_TOOLCHAIN $* LC_ALL=$LC_ALL" >> "$T/args"
  (cd "$d" && find lib include -type f -print0 | sort -z | xargs -0 sha256sum) > "$o/driver-input.sha256"; touch "$o/"{toolchain.txt,link-evidence.txt,SHA256SUMS}
  printf 'DRIVER_LIB_A_SHA256=%s\nDRIVER_DEFS_H_SHA256=%s\nDRIVER_FILE_LIST_SHA256=%s\nSERVER_BINARY_SHA256=%s\n' "$(sha "$d/lib/libvitisnetp4drv.a")" "$(sha "$d/include/vitis_net_p4_core_defs.h")" "$(sha "$o/driver-input.sha256")" "$(sha "$o/vnp4rs")" > "$o/BUILD-IDENTITY.txt"
  step server; echo P4FAB_SERVER_BUILD_PASS;;
generate_target_config.sh)
  o=$(opt --output "$@"); b=$(opt --build-dir "$@"); mkdir "$o"; cd "$o"; ip=$b/p4/vivado_project/ip/vitis_net_p4_core
  cp "$(opt --server "$@")" vnp4rs; cp "$b/software/driver/lib/libvitisnetp4drv.so" "$ip/main.json" "$b/p4/p4info/p4fab.p4info.json" .
  sha256sum vnp4rs libvitisnetp4drv.so main.json p4fab.p4info.json > inputs.sha256; touch inputs.txt summary.txt p4info-check.log; echo "tc $p4 $(date +%N)" > target-config.json   # the real one differs every time, too
  step targetconfig; echo P4FAB_TARGETCONFIG_PASS;;
package_five_port_runtime.sh)
  s=$2/../software; p=$2/../p4; o=$3; mkdir -p "$o"; cp "$s/driver/lib/libvitisnetp4drv.a" "$s/driver/include/vitis_net_p4_core_defs.h" "$p/p4info/p4fab.p4info.json" "$p/vivado_project/ip/vitis_net_p4_core/main.json" "$T/src/p4/main.p4" "$1/runtime/five_port/common_07d5k.sh" "$o/"; echo reset > "$o/table_reset"
  cp "$P4FAB_TARGET_CONFIG" "$o/target-config.json"; cp "$2/artifacts/p4fab_five_port.bit" "$o/p4fab_kr260.bit.bin"
  printf 'package_revision=%s\npackage_id=%s-r%s\nsource_commit=%s\nverilog_ethernet_commit=%s\np4_source_sha256=%s\ndriver_library_sha256=%s\ntarget_config_sha256=%s\nmain_json_sha256=%s\nbitstream_sha256=%s\np4info_sha256=%s\nsource_date_epoch=%s\n' "$P4FAB_PACKAGE_REVISION" "$(sha "$o/target-config.json")" "$P4FAB_PACKAGE_REVISION" "$P4FAB_SOURCE_COMMIT" "$P4FAB_VERILOG_ETHERNET_COMMIT" "$p4" \
    "$(sha "$o/libvitisnetp4drv.a")" "$(sha "$o/target-config.json")" "$(sha "$o/main.json")" "$(sha "$o/p4fab_kr260.bit.bin")" "$(sha "$o/p4fab.p4info.json")" "${P4FAB_SOURCE_DATE_EPOCH:-of-the-commit}" > "$o/runtime-manifest"
  (cd "$o"; find . -type f ! -name SHA256SUMS ! -name .complete -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS); touch "$o/.complete"; step stage-b; echo FIVE_PORT_RUNTIME_PACKAGE_PASS;;
verify_p4_provenance.sh) ;;
install_p4runtime.sh) echo "$TARGET_USER@$TARGET_HOST $MGMT_IFACE $P4RUNTIME_PYTHON $TARGET_STAGE_DIR $*" >> "$T/args"; step install;;
ssh) echo "$*" >> "$T/ssh"; [[ ! -e $T/ssh-fails ]] || exit 255; cat "$T/noise" 2>/dev/null || true
  [[ ! -e $T/ssh-silent ]] || exit 0; export HOME=$T/kr260; as=(); [[ ! -e $T/home ]] || HOME=$(cat "$T/home")
  # ~/p4fab-runtime of another user: a directory of root is mounted over it, only for this process (as in test_five_port_install.sh)
  [[ ! -e $T/foreign ]] || as=(unshare --user --map-root-user --mount bash -c 'mount --bind /usr/share "$HOME/p4fab-runtime"; u=$1 g=$2; shift 2; exec unshare --user --map-user="$u" --map-group="$g" "$@"' _ "$(id -u)" "$(id -g)")
  exec "${as[@]}" bash -c "${*: -1}";;   # what sshd does, in a directory that stands for the KR260
rustc) echo "rustc 1.90.0 (test)";;
cargo) echo "cargo 1.90.0 (test)";;
*) echo "forbidden: $name" >> "$T/calls"; exit 99;;
esac
'''
LOCAL = """TARGET_HOST ?= local-host
TARGET_USER ?= ubuntu
MGMT_IFACE ?= enx020000000001
P4RUNTIME_PYTHON ?= /venv/python
"""


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


class Workflow(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(prefix="p4fab-workflow.")
        self.addCleanup(t.cleanup)
        self.t, self.src = Path(t.name), Path(t.name) / "src"
        names = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "-z"], cwd=ROOT,
                               capture_output=True, text=True, check=True).stdout.split("\0")
        for n in names:
            if re.match(r"(Makefile|config|constraints|linux-platform|p4|rtl|tcl|tools|runtime|scripts|target|p4runtime)(/|$)", n) \
                    and (ROOT / n).is_file():
                (self.src / n).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / n, self.src / n)
        (self.src / "third_party/verilog-ethernet/rtl").mkdir(parents=True)
        (self.src / "third_party/verilog-ethernet/rtl/x.v").write_text("x\n")
        (self.src / "config/local.mk").write_text(LOCAL)
        self.bin = self.t / "bin"
        self.bin.mkdir()
        (self.t / "kr260").mkdir()
        # scp and vivado must never be reached; ssh only for the read-only question about the package ID
        for p in [self.bin / n for n in ("build-make", "rustc", "cargo", "ssh", "scp", "vivado", "qemu-aarch64",
                                         "protoc", "aarch64-linux-gnu-gcc")] + [self.src / n for n in (
                "p4runtime/scripts/build_server.sh", "p4runtime/scripts/generate_target_config.sh",
                "scripts/package_five_port_runtime.sh", "scripts/verify_p4_provenance.sh", "scripts/install_p4runtime.sh")]:
            p.write_text(STUB.replace("@T@", str(self.t)))
            p.chmod(0o755)
        self.env = {"PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(self.t), "LC_ALL": "C.UTF-8",
                    "P4FAB_SOURCE_COMMIT": "1" * 40, "P4FAB_VERILOG_ETHERNET_COMMIT": "2" * 40, "AARCH64_SYSROOT": str(self.t)}
        self.p4, self.rt = self.src / "p4/main.p4", self.src / "build/runtime-build"

    def args(self, target, *more):
        return ["make", "-C", str(self.src), target, f"MAKE_COMMAND={self.bin}/build-make", *more]

    def make(self, target, *more, ok=True, **env):
        """Output, and the steps that ran."""
        (self.t / "calls").write_text("")
        (self.t / "ssh").unlink(missing_ok=True)
        r = subprocess.run(self.args(target, *more), env={**self.env, **env}, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, text=True)
        self.assertEqual(r.returncode == 0, ok, r.stdout)
        word = f"P4FAB_RUNTIME_{'BUILD' if 'build' in target else 'INSTALL'}_"
        if "build" in target:
            self.assertFalse((self.t / "ssh").exists())
        self.assertEqual((word + "PASS" in r.stdout, word + "FAIL" in r.stdout), (ok, not ok), r.stdout)
        return r.stdout, (self.t / "calls").read_text().split()

    def build(self, *a, **k): return self.make("runtime-build", *a, **k)
    def install(self, *a, **k): return self.make("runtime-install", *a, **k)
    def ask(self, what, step): (self.t / what).write_text(step)
    def sets(self): return sorted(p for p in self.rt.glob("complete-*") if ".old-" not in p.name)

    def replace_keeping_mtime(self, path, text):
        st = path.stat()
        path.write_text(text)
        os.utime(path, ns=(st.st_atime_ns, st.st_mtime_ns))

    def refused(self, *a, **k):
        out, calls = self.install(*a, ok=False, **k)
        self.assertEqual((calls, (self.t / "ssh").exists()), ([], False), out)
        self.assertRegex(out, r"Run: make runtime-build|Set in config/local.mk")
        return out

    def test_build_reuse_install(self):
        self.assertIn("make runtime-build", self.refused())
        out, calls = self.build()
        self.assertEqual(calls, STAGES)
        self.assertTrue(out.strip().split("\n")[-2 if "Leaving" in out else -1].startswith("P4FAB_RUNTIME_BUILD_PASS reused=no"), out)
        one, = self.sets()
        before = {p: sha(p) for p in one.rglob("*") if p.is_file()}
        os.utime(self.p4)                                   # a newer time stamp is not a change
        out, calls = self.build()
        self.assertEqual((calls, "reused=yes" in out), ([], True))
        for _ in range(2):                                  # loading the same set again needs no build
            out, calls = self.install()
            self.assertEqual(calls, ["install"])
        self.assertEqual((self.t / "args").read_text().strip().split("\n")[-1],
                         f"ubuntu@local-host enx020000000001 /venv/python /tmp/p4fab-runtime --package {one}/package --server {one}/server/vnp4rs "
                         f"--server-sha256 {sha(one / 'server/vnp4rs')} --server-config {one}/server.yaml --grpc-addr local-host:50051")
        shutil.rmtree(next(self.rt.glob("work-*")))         # the finished set is enough
        self.assertEqual((self.build()[1], self.install()[1]), ([], ["install"]))
        self.assertEqual(before, {p: sha(p) for p in one.rglob("*") if p.is_file()})

    def test_p4_change_and_return(self):
        first = self.p4.read_text()
        self.build()
        one, = self.sets()
        self.replace_keeping_mtime(self.p4, first + "// other\n")
        self.assertIn("p4/main.p4", self.refused())
        self.assertEqual(self.build()[1], STAGES)
        self.assertEqual(len(self.sets()), 2)
        self.assertEqual(self.install()[1], ["install"])
        self.replace_keeping_mtime(self.p4, first)          # back to the first P4: no build at all
        self.assertEqual(self.build()[1], [])
        self.install()
        self.assertIn(str(one), (self.t / "args").read_text().strip().split("\n")[-1])

    def test_what_each_input_rebuilds(self):
        self.build()
        noted = False                                       # the same package ID with other contents
        for path, want in (("rtl/p4fab_global_timebase.sv", STAGES), ("tcl/build_five_port.tcl", STAGES), ("config/platform.mk", STAGES),
                           ("third_party/verilog-ethernet/rtl/x.v", STAGES), ("p4runtime/server/PATCHES.sha256", STAGES[1:]),
                           ("p4runtime/scripts/check_target_config.py", STAGES[2:]), ("runtime/five_port/common_07d5k.sh", STAGES[3:]),
                           ("p4runtime/server/config/server-rc5-nondfx.yaml.example", []), ("README.md", None), ("scripts/install_autoload.sh", None)):
            with self.subTest(path):
                f = self.src / path
                n = len(self.sets())
                if f.exists():
                    self.replace_keeping_mtime(f, f.read_text() + "\n# changed\n")
                else:
                    f.write_text("new\n")
                if want is not None:
                    self.refused()
                out, calls = self.build()
                self.assertEqual(calls, want or [])
                self.assertEqual("higher P4FAB_PACKAGE_REVISION" in out, "common_07d5k" in path or "yaml" in path or noted, out)
                noted = noted or "common_07d5k" in path
                self.assertEqual(len(self.sets()), n + (want is not None))
        (self.src / "rtl/new.sv").write_text("x")           # the Makefile takes every file of rtl/
        self.assertEqual(self.build()[1], STAGES)
        self.assertEqual(self.build("P4FAB_PACKAGE_REVISION=11")[1], STAGES[3:])
        self.refused("P4FAB_PACKAGE_REVISION=12")
        self.assertEqual(self.build("VIVADO_SETTINGS=/other/settings64.sh")[1], STAGES)
        self.assertEqual(self.build("JOBS=3", "TARGET_HOST=else", "SERVER_FETCH=0", "SERVER_UPSTREAM=/clone")[1], [])

    def test_what_each_setting_rebuilds(self):
        """A setting that can change a result never passes with the set of another value, on any way to give it."""
        shutil.copy2(self.bin / "qemu-aarch64", self.bin / "qemu2")
        (self.t / "rust.sh").write_text("")
        (self.t / "sysroot2").mkdir()
        for setting, want in ((f"RUST_ENV={self.t}/rust.sh", STAGES[1:]), ("RUSTUP_TOOLCHAIN=1.90.0-x86_64-unknown-linux-gnu", STAGES[1:]),
                              ("QEMU_AARCH64=qemu2", STAGES[2:]), (f"AARCH64_SYSROOT={self.t}/sysroot2", STAGES[2:]),
                              ("BOOTGEN=/other/bootgen", STAGES[3:]), ("FIVE_PORT_FIT_CONFIGURATION=conf-2", STAGES[3:]),
                              ("P4FAB_SOURCE_COMMIT=" + "3" * 40, STAGES[3:]), ("P4FAB_VERILOG_ETHERNET_COMMIT=" + "4" * 40, STAGES[3:]),
                              ("P4FAB_SOURCE_DATE_EPOCH=5", STAGES[3:])):
            name, value = setting.split("=", 1)
            with self.subTest(name):
                shutil.rmtree(self.rt, ignore_errors=True)
                self.build()
                self.refused(setting)
                self.refused(**{name: value})
                self.assertEqual(self.build(setting)[1], want)
                self.assertEqual((self.build(**{name: value})[1], self.install(setting)[1]), ([], ["install"]))
                self.assertEqual(self.build()[1], [])       # the first set is still there
                package = (self.t / "args").read_text().split("--package ")[-1].split()[0]
                if "COMMIT" in name:
                    self.assertIn(value, (Path(package) / "runtime-manifest").read_text())

    def test_source_date(self):
        """P4FAB_SOURCE_DATE_EPOCH reaches the package from everywhere; the command line wins, then the environment, then local.mk."""
        name = "P4FAB_SOURCE_DATE_EPOCH"
        local = self.src / "config/local.mk"
        def dates(): return sorted(re.search("^source_date_epoch=(.*)", (s / "package/runtime-manifest").read_text(), re.M)[1] for s in self.sets())
        self.build()
        self.assertEqual(dates(), ["of-the-commit"])
        known = ["of-the-commit"]
        for text, env, args, want in ((f"{name} ?= 11\n", {}, [], "11"), (f"{name} ?= 11\n", {name: "22"}, [], "22"), (f"{name} ?= 11\n", {name: "22"}, [f"{name}=33"], "33"),
                                      (f"{name} ?= 44\n", {}, [], "44"), ("", {name: "55"}, [], "55"), ("", {}, [f"{name}=66"], "66"), (f"{name} = 77\n", {name: "22"}, [], "77")):
            with self.subTest(want):
                local.write_text(LOCAL + text)
                self.assertIn(name, self.refused(*args, **env))   # not the finished set of another date
                self.assertEqual(self.build(*args, **env)[1], STAGES[3:])
                known.append(want)
                self.assertEqual(dates(), sorted(known))
                self.assertEqual((self.build(*args, **env)[1], self.install(*args, **env)[1]), ([], ["install"]))
                package = (self.t / "args").read_text().split("--package ")[-1].split()[0]
                self.assertIn(f"source_date_epoch={want}\n", (Path(package) / "runtime-manifest").read_text())
        local.write_text(LOCAL + f"{name} ?=\n")           # empty is the same as not given
        self.assertEqual((self.build()[1], self.build(**{name: ""})[1]), ([], []))
        self.assertIn("source_date_epoch=of-the-commit\n", (Path((self.install(), (self.t / "args").read_text().split("--package ")[-1].split()[0])[1]) / "runtime-manifest").read_text())
        for wrong in ("2027-01-02", "5 # note", "-1"):      # found at once, not after Stage A
            for target in (self.build, self.install):
                out, calls = target(**{name: wrong}, ok=False)
                self.assertEqual((calls, "digits only" in out), ([], True), out)

    def test_commit_of_documents(self):
        """The package names the commit that was built.  A later commit without an input keeps it, unless a commit is given."""
        def git(*a):
            return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@invalid", *a], cwd=self.src, check=True, capture_output=True, text=True).stdout.strip()
        def commit(path):
            f = self.src / path
            f.write_text((f.read_text() if f.exists() else "") + "\n# more\n")
            git("add", "-A"); git("commit", "-qm", path)
            return git("rev-parse", "HEAD")
        del self.env["P4FAB_SOURCE_COMMIT"], self.env["P4FAB_VERILOG_ETHERNET_COMMIT"]
        git("init", "-q")
        first = commit("README.md")
        recorded = lambda s: re.search("^source_commit=(.*)", (s / "package/runtime-manifest").read_text(), re.M)[1]
        self.assertNotIn("NOTE", self.build()[0])
        one, = self.sets()
        second = commit("RUNTIME.md")
        out, calls = self.build()
        self.assertEqual((calls, recorded(one)), ([], first))
        self.assertIn(f"NOTE: built at commit {first}", out)
        self.assertEqual(self.install()[1], ["install"])
        for how in ("argument", "environment", "local.mk"):  # the current commit, but given: the record must name it
            with self.subTest(how):
                shutil.rmtree(self.rt); self.build(P4FAB_SOURCE_COMMIT=first)
                old, = self.sets()
                local = self.src / "config/local.mk"
                if how == "local.mk": local.write_text(LOCAL + f"P4FAB_SOURCE_COMMIT ?= {second}\n")
                a, k = ([f"P4FAB_SOURCE_COMMIT={second}"] if how == "argument" else []), ({"P4FAB_SOURCE_COMMIT": second} if how == "environment" else {})
                self.refused(*a, **k)
                self.assertEqual(self.build(*a, **k)[1], STAGES[3:])
                new, = [s for s in self.sets() if s != old]
                self.assertEqual((recorded(old), recorded(new)), (first, second))
                local.write_text(LOCAL)
        shutil.rmtree(self.rt); self.build()
        third = commit("rtl/p4fab_global_timebase.sv")
        self.assertEqual(self.build()[1], STAGES)
        self.assertIn(third, [recorded(s) for s in self.sets()])

    def test_failure_of_each_stage(self):
        for how in ("fail", "silent"):                      # an exit code, or no PASS line
            for i, step in enumerate(STAGES):
                with self.subTest(f"{how} {step}"):
                    self.p4.write_text(f"// {how} {step}\n")
                    n = len(self.sets())
                    self.ask(how, step)
                    out, calls = self.build(ok=False)
                    self.assertEqual(calls, STAGES[:i + 1])  # nothing after it, no second try
                    self.assertIn(f"stage={step}", out)
                    self.assertEqual(len(self.sets()), n)
                    self.refused()
                    self.ask(how, "")
                    self.assertEqual(self.build()[1], STAGES[i:])   # verified stages are kept

    def test_p4_compiler_messages(self):
        """After a good build: shown in place, and again next to the last line; the old build does not count."""
        good = self.p4.read_text()
        self.build()
        self.p4.write_text(good + "bad\n")
        text = "main.p4(56):syntax error, unexpected }, expecting ;\n        }\n        ^\n"
        (self.t / "p4error").write_text("ERROR: [x] P4 COMPILER ERROR: \n" + text + "\nERROR: [Common 17-39] failed\n" + "trace\n" * 20)
        out, calls = self.build(ok=False)
        self.assertEqual((calls, out.count(text)), (STAGES[:1], 2), out)
        self.assertRegex(out.split(text)[2], r"\A\nP4FAB_RUNTIME_BUILD_FAIL stage=stage-a rc=7 ")
        self.refused()
        (self.t / "p4error").unlink()
        self.assertEqual(self.build()[1], STAGES)
        self.p4.write_text(good)
        self.assertEqual(self.build()[1], [])

    def test_interrupted(self):
        self.build()
        for i, step in enumerate(STAGES):
            for sig in (signal.SIGINT, signal.SIGKILL):
                with self.subTest(f"{step} {sig.name}"):
                    self.p4.write_text(f"// {step} {sig}\n")
                    self.ask("hang", step)
                    (self.t / "hanging").unlink(missing_ok=True)
                    p = subprocess.Popen(self.args("runtime-build"), env=self.env, stdout=subprocess.PIPE,
                                         stderr=subprocess.STDOUT, text=True, start_new_session=True)
                    while not (self.t / "hanging").exists():
                        time.sleep(0.01)
                    if sig == signal.SIGINT and i == 0:
                        self.assertIn("another make", self.build(ok=False)[0])
                    os.killpg(p.pid, sig)
                    self.assertNotIn("RUNTIME_BUILD_PASS", p.communicate()[0])
                    self.ask("hang", "")
                    self.refused()
                    self.assertEqual(self.build()[1], STAGES[i:])

    def test_damaged_or_mixed_set(self):
        first = self.p4.read_text()
        self.p4.write_text("// another program\n")
        self.build()
        other, = self.sets()
        self.p4.write_text(first)
        self.build()
        mine = next(s for s in self.sets() if s != other)

        def sums(d):
            subprocess.run("find . -type f ! -path ./SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > ../s && mv ../s SHA256SUMS", shell=True, cwd=d, check=True)
        def damage(name): return lambda: (mine / name).write_bytes((mine / name).read_bytes() + b"x")
        def mix(*names):                                    # files of the other build, with correct checksums
            def f():
                for n in names:
                    shutil.rmtree(mine / n) if (mine / n).is_dir() else (mine / n).unlink()
                    (shutil.copytree if (other / n).is_dir() else shutil.copy2)(other / n, mine / n)
                sums(mine)
            return f
        cases = [damage(n) for n in ("package/p4fab_kr260.bit.bin", "package/target-config.json", "server/vnp4rs", "server.yaml", "main.p4", "set.env", "SHA256SUMS")]
        cases += [lambda: (mine / "server/vnp4rs").unlink(), lambda: (mine / "package/extra").write_text("x"), lambda: (mine / "set.env").write_text(""),
                  mix("package"), mix("server"), mix("targetconfig"), mix("package", "targetconfig"), mix("server", "targetconfig"), mix("main.p4"),
                  mix("package", "server", "targetconfig", "main.p4"), mix("package", "server", "targetconfig", "main.p4", "inputs.txt", "set.env")]
        for i, make_bad in enumerate(cases):
            with self.subTest(i):
                make_bad()
                self.assertIn("make runtime-build", self.refused())
                out, calls = self.build()                   # assembled again from verified stages
                self.assertEqual((calls, "moved aside" in out), ([], True))
                self.assertEqual(self.install()[1], ["install"])

    def test_damaged_stage_output(self):
        self.build()
        shutil.rmtree(self.sets()[0])
        work = next(self.rt.glob("work-*"))
        for f, want in (("stage-a/software/driver/lib/libvitisnetp4drv.so", STAGES[:1]), ("server/vnp4rs", STAGES[1:2]),
                        ("targetconfig/target-config.json", STAGES[2:]), ("package/runtime-manifest", STAGES[3:]), ("package/p4fab_kr260.bit.bin", STAGES[3:])):
            with self.subTest(f):
                (work / f).write_text("old")
                out, calls = self.build()
                self.assertEqual(calls, want, out)
                shutil.rmtree(self.sets()[0])
        (work / "stage-a/five-port/artifacts/p4fab_five_port.bit").write_text("old")
        (self.t / "salt").write_text("the next Vivado run gives other bytes")
        self.assertEqual(self.build()[1], STAGES)           # nothing made from the earlier bytes is kept

    def test_input_changed_during_the_build(self):
        for step in STAGES:
            self.p4.write_text(f"// {step}\n")
            self.ask("edit", step)
            out, calls = self.build(ok=False)
            self.assertIn("inputs changed during the build", out)
            self.assertEqual((calls, self.sets()), (STAGES[:STAGES.index(step) + 1], []))
            self.ask("edit", "")

    def test_install_settings_and_failure(self):
        self.build()
        self.ask("fail", "install")
        out, calls = self.install(ok=False)
        self.assertEqual(calls, ["install"])                # once, no second load
        self.assertIn("not repeated", out)
        self.ask("fail", "")
        last = lambda: (self.t / "args").read_text().strip().split("\n")[-1]
        self.install(TARGET_HOST="env-host")
        self.assertIn("ubuntu@env-host ", last())
        self.install("TARGET_HOST=cmd-host", "GRPC_ADDR=10.0.0.9:9", TARGET_HOST="env-host")
        self.assertTrue("ubuntu@cmd-host " in last() and last().endswith("--grpc-addr 10.0.0.9:9"), last())
        (self.src / "config/local.mk").unlink()
        self.assertIn("TARGET_HOST TARGET_USER MGMT_IFACE P4RUNTIME_PYTHON", self.refused())

    def test_release_on_the_kr260(self):
        """The real preflight script runs in a directory that stands for the KR260.  Only a free place or the same intact package is installed."""
        self.build()
        package = self.sets()[0] / "package"
        pid = re.search("^package_id=(.*)", (package / "runtime-manifest").read_text(), re.M)[1]
        home = self.t / "kr260"; runtime = home / "p4fab-runtime"; release = runtime / "releases" / pid

        def one(p):
            try:
                return str(p), p.lstat().st_mode, p.lstat().st_mtime_ns, sha(p) if p.is_file() else ""
            except PermissionError:
                return str(p), "unreadable"
        def state(): return sorted(map(one, [home, *home.rglob("*")]), key=str)
        def fresh():
            for p in [home, *home.rglob("*")]:
                if p.is_dir() and not p.is_symlink(): p.chmod(0o755)
            shutil.rmtree(home); home.mkdir()
        def installed():
            fresh(); shutil.copytree(package, release); (release / ".complete").unlink(missing_ok=True); (release / "table_reset").chmod(0o755)
        def sums(): subprocess.run("find . -type f ! -name SHA256SUMS -printf '%P\\n' | sort | xargs sha256sum > ../s && mv ../s SHA256SUMS", shell=True, cwd=release, check=True)
        def other(): (release / "main.p4").write_text("// other\n"); sums()
        def damaged(): (release / "p4fab_kr260.bit.bin").write_text("x")
        def file_missing(): (release / "main.json").unlink()
        def link(p):
            def f(): p.rename(home / "moved"); p.symlink_to(home / "moved")
            return f
        def as_file(p):
            def f(): shutil.rmtree(p); p.write_text("x")
            return f
        def mode(p, m): return lambda: p.chmod(m)

        good = [("nothing there", fresh, "absent"), ("no releases", lambda: (fresh(), runtime.mkdir()), "absent"),
                ("other releases only", lambda: (installed(), release.rename(release.with_name("0" * 64 + "-r10"))), "absent"), ("same", lambda: None, "same")]
        good += [(f"root {m:o}", mode(runtime, m), "same") for m in (0o755, 0o700, 0o775, 0o750)]
        good += [("root 755, other id", lambda: (release.rename(release.with_name("0" * 64 + "-r10")), (runtime / "servers").mkdir(), (runtime / "current").symlink_to("releases/" + "0" * 64 + "-r10")), "absent")]
        def foreign(): (self.t / "foreign").touch()         # on the release of somebody else nothing is looked at
        def no_release(m): return lambda: (shutil.rmtree(release.parent), runtime.chmod(m))
        bad = [("root 777", mode(runtime, 0o777), "writable by everyone"), ("root 757", mode(runtime, 0o757), "writable by everyone"), ("root 1777", mode(runtime, 0o1777), "writable by everyone"),
               ("empty root 777", no_release(0o777), "writable by everyone"), ("root of another user", foreign, "p4fab-runtime is not owned by"),
               ("home of another user", lambda: (self.t / "home").write_text("/usr"), "/usr is not owned by"),
               ("servers is a link", lambda: (runtime / "servers").symlink_to(home), "servers is not a real directory"), ("server-configs is a file", lambda: (runtime / "server-configs").write_text(""), "server-configs is not a real directory"),
               ("server-logs is a dangling link", lambda: (runtime / "server-logs").symlink_to("/none"), "server-logs is not a real directory"), ("current is a directory", lambda: (runtime / "current").mkdir(), "current is not a symbolic link")]
        bad += [("other files", other, "P4FAB_PACKAGE_REVISION ?= 11"), ("no manifest", lambda: (release / "SHA256SUMS").unlink(), "SHA256SUMS is missing"),
               ("empty manifest", lambda: (release / "SHA256SUMS").write_text(""), "SHA256SUMS is empty"), ("no checksum lines", lambda: (release / "SHA256SUMS").write_text("x\n"), "do not match"),
               ("empty directory", lambda: (shutil.rmtree(release), release.mkdir()), "SHA256SUMS is missing"), ("manifest is a link", link(release / "SHA256SUMS"), "SHA256SUMS is missing"),
               ("same manifest, damaged file", damaged, "do not match"), ("same manifest, missing file", file_missing, "do not match"), ("table_reset mode", mode(release / "table_reset", 0o644), "not executable"),
               ("release is a link", link(release), "not a real directory"), ("dangling link", lambda: (shutil.rmtree(release), release.symlink_to("/none")), "not a real directory"), ("release is a file", as_file(release), "not a real directory"),
               ("releases is a link", link(runtime / "releases"), "not a real directory"), ("root is a link", link(runtime), "not a real directory")]
        if os.geteuid():
            bad += [(f"{n} {m:o}", mode(p, m), "cannot be read") for n, p, m in (("manifest", release / "SHA256SUMS", 0), ("release", release, 0), ("releases", release.parent, 0o600),
                                                                             ("releases", release.parent, 0o300), ("home", home, 0))]
            # The rules of target/install_runtime_remote.sh for the runtime root; the same intact release is below it.
            bad += [(f"root {m:o}", mode(runtime, m), "not readable, writable and searchable") for m in (0, 0o555, 0o355, 0o655, 0o577)]
            bad += [("file mode", mode(release / "main.json", 0), "do not match"), ("read-only releases", lambda: (shutil.rmtree(release), release.parent.chmod(0o555)), "not writable")]
        for ok, cases in ((True, good), (False, bad)):
            for name, prepare, text in cases:
                with self.subTest(name):
                    installed(); prepare(); before = state()
                    out, calls = self.install(ok=ok)
                    for x in ("foreign", "home"): (self.t / x).unlink(missing_ok=True)
                    self.assertEqual(calls, ["install"] if ok else [], out)
                    self.assertIn(text, out)
                    if not ok: self.assertIn("Nothing was sent or changed", out)
                    self.assertEqual(state(), before)        # it only reads
                    self.assertEqual((self.t / "ssh").read_text(), f"-- ubuntu@local-host bash -s -- {pid} {sha(package / 'SHA256SUMS')}\n")
        installed()
        (self.t / "noise").write_text("welcome\n")           # a talking .bashrc is no answer and no problem
        self.install()
        for noise in ("P4FAB_RELEASE_CHECK absent\n", "P4FAB_RELEASE_CHECK same\n"):
            (self.t / "noise").write_text(noise)             # two answers are none
            self.assertEqual(self.install(ok=False)[1], [])
        (self.t / "noise").unlink()
        for problem in ("ssh-silent", "ssh-fails"):
            (self.t / problem).touch()
            out, calls = self.install(ok=False)
            self.assertEqual((calls, "Nothing was sent or changed" in out), ([], True))
            (self.t / problem).unlink()
        for wrong in ("MGMT_IFACE=eth0", "TARGET_HOST=a;b", "TARGET_USER=-x"):
            self.assertEqual(self.install(wrong, ok=False)[1], [])
            self.assertFalse((self.t / "ssh").exists())
        fresh()

    def test_missing_tool_is_found_before_vivado(self):
        for args in (["QEMU_AARCH64=/none"], ["AARCH64_SYSROOT=/none"], ["RUST_ENV=/none"], ["SERVER_CONFIG=/none"]):
            self.assertEqual(self.build(*args, ok=False)[1], [])
        (self.bin / "rustc").write_text("#!/bin/sh\necho rustc 1.80.0\n")
        self.assertEqual(self.build(ok=False)[1], [])

    def test_dry_run_jobs_and_options(self):
        (self.t / "calls").write_text("")
        for target in ("runtime-build", "runtime-install"):
            subprocess.run(self.args(target, "-n"), env=self.env, check=True, capture_output=True)
        self.assertEqual(((self.t / "calls").read_text(), self.rt.exists()), ("", False))
        self.build("-j8", "JOBS=5", "SERVER_FETCH=0", "SERVER_UPSTREAM=/u", P4FAB_J10B_WRAPPER_SOURCE="/x")
        text = (self.t / "args").read_text()
        self.assertIn("MAKEFLAGS= ", text)
        self.assertIn(" JOBS=5 check-tools runtime-build-inputs", text)
        self.assertRegex(text, r"1\.90\.0 --driver-root .* --upstream /u LC_ALL=C\n")


class StageB(unittest.TestCase):
    def test_freshness(self):
        """make runtime: another TargetConfig or revision makes the finished package out of date."""
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            pkg, mark = t / "p", t / "b/marker"
            def run(*a):
                subprocess.run([ROOT / "scripts/stage_b_freshness.sh", pkg, mark, *map(str, a)], check=True, capture_output=True)
                return not (pkg / ".complete").exists() or mark.stat().st_mtime > (pkg / ".complete").stat().st_mtime
            (t / "a").write_text("a"); (t / "b2").write_text("b")
            self.assertTrue(run("", ""))
            pkg.mkdir(); (pkg / "target-config.json").write_text("a")
            (pkg / "runtime-manifest").write_text("package_revision=10\nsource_date_epoch=5\n"); (pkg / ".complete").touch()
            for args, want in ((("", ""), False), ((t / "a", "10"), False), ((t / "a", "10", "5"), False), (("", "", ""), False), ((t / "b2", ""), True), ((t / "a", ""), True)):
                time.sleep(0.02)
                self.assertEqual(run(*args), want, args)     # once out of date, it stays so until Stage B has run
            (pkg / ".complete").touch()
            self.assertFalse(run(t / "a", ""))
            time.sleep(0.02)
            self.assertTrue(run("", "11"))
            self.assertTrue(run(t / "gone", ""))
            (pkg / ".complete").touch()
            time.sleep(0.02)
            self.assertTrue(run("", "", "6"))


if __name__ == "__main__":
    # Every test has its own directory, so they can run side by side.
    tests = [x for c in (Workflow, StageB) for x in unittest.defaultTestLoader.loadTestsFromTestCase(c)]
    def one(x):
        r = unittest.TestResult()
        x.run(r)
        return x.id().split(".")[-1], r.errors + r.failures
    with ThreadPoolExecutor(min(8, os.cpu_count() or 1)) as pool:
        results = list(pool.map(one, tests))
    bad = 0
    for name, problems in results:
        for _, text in problems:
            print(f"---- {name}\n{text[-2500:]}")
        bad += bool(problems)
    print(f"RUNTIME_WORKFLOW_TEST_{'FAIL' if bad else 'PASS'} tests={len(tests)} failed={bad}")
    raise SystemExit(bool(bad))
