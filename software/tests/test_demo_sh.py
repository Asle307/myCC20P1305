"""demo.sh with a fake ssh that runs board commands in a temporary home."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
DEMO = ROOT / "software/demo"
FAKE_SSH = """#!/usr/bin/env bash
args=()
while (($#)); do
  case $1 in
    -O) exit 0 ;;
    -N) exit 0 ;;
    -o|-R) shift 2 ;;
    -t|-f) shift ;;
    *) args+=("$1"); shift ;;
  esac
done
cd "$FAKE_HOME" && exec bash -c "${args[*]:1}"
"""
FAKE_BLUETOOTHCTL = """#!/bin/sh
printf 'Paired: yes\\nUUID: Serial Port (00001101-0000-1000-8000-00805f9b34fb)\\n'
"""
# Stands in for the laptop program: accepts any 32-byte key, records the run.
FAKE_BINARY = """#!/bin/sh
case $1 in
  --check-key) [ "$(wc -c <"$2")" -eq 32 ] ;;
  --keygen) head -c 32 /dev/urandom >"$2" ;;
  *) echo "endpoint $*" ;;
esac
"""


@unittest.skipUnless(shutil.which("bash") and shutil.which("sha256sum") and shutil.which("tar"), "needs bash tools")
class DemoScriptTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        # A private copy of the repository layout so build/ and artifacts/ stay untouched.
        self.repo = self.tmp / "repo"
        shutil.copytree(ROOT / "software", self.repo / "software",
                        ignore=shutil.ignore_patterns("tests", "__pycache__"))
        self.home = self.tmp / "home"
        self.bin = self.tmp / "bin"
        for path in (self.home, self.bin, self.tmp / "run"):
            path.mkdir()
        for name, text in (("ssh", FAKE_SSH), ("bluetoothctl", FAKE_BLUETOOTHCTL)):
            (self.bin / name).write_text(text)
            (self.bin / name).chmod(0o755)
        binary = self.repo / "build/host/demo"
        binary.parent.mkdir(parents=True)
        binary.write_text(FAKE_BINARY)
        binary.chmod(0o755)
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", FAKE_HOME=str(self.home),
                        XDG_RUNTIME_DIR=str(self.tmp / "run"), DEMO_HOST="fake@board", NO_COLOR="1", DEMO_NO_PROBE="1")
        self.board = self.home / "Asle/demo"

    def run_script(self, *args, check=True):
        result = subprocess.run([str(self.repo / "software/demo" / args[0]), *args[1:]], env=self.env,
                                stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        if check:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def test_deploy_keys_and_mismatch_checks(self):
        self.run_script("demo.sh", "keygen")
        refused = self.run_script("demo.sh", "keygen", check=False)
        self.assertNotEqual(refused.returncode, 0)
        self.assertIn("already exists", refused.stderr)
        self.run_script("demo.sh", "deploy")
        for helper in ("demo.sh", "status_palette.def", "console.py", "demo_status.py"):
            self.assertTrue((self.board / helper).is_file(), helper)
        for code in ("src/aead_uio_api.h", "src/aead_uio.c", "src/demo/main.c", "src/demo/status_palette.def"):
            self.assertTrue((self.board / code).is_file(), code)
        self.assertFalse((self.board / "src/demo.sh").exists())
        self.run_script("demo.sh", "copy-key")
        self.assertEqual(oct((self.board / "link.psk").stat().st_mode & 0o777), "0o600")
        self.assertIn("same key", self.run_script("demo.sh", "copy-key").stdout)
        # The board split deploys by itself and checks the key, then stops at the FPGA check.
        result = self.run_script("demo.sh", "board", check=False)
        self.assertIn("Source copied", result.stdout)
        self.assertIn("Board has the same key", result.stdout)
        self.assertNotEqual(result.returncode, 0)
        # The board split puts the key on a board that has none.
        (self.board / "link.psk").unlink()
        self.run_script("demo.sh", "board", check=False)
        laptop_key = (self.repo / "artifacts/secure-chat/link.psk").read_bytes()
        self.assertEqual((self.board / "link.psk").read_bytes(), laptop_key)
        # A different board key is never replaced and stops the board pane.
        (self.board / "link.psk").write_bytes(os.urandom(32))
        self.assertIn("different key", self.run_script("demo.sh", "copy-key", check=False).stderr)
        self.assertIn("different key", self.run_script("demo.sh", "board", check=False).stderr)
        # Changed or deleted board source is restored by the next board run.
        main = self.board / "src/demo/main.c"
        original = main.read_bytes()
        main.write_text("// changed\n")
        (self.board / "src/demo/line.c").unlink()
        self.run_script("demo.sh", "board", check=False)
        self.assertEqual(main.read_bytes(), original)
        self.assertTrue((self.board / "src/demo/line.c").is_file())

    def test_setup_runs_every_step_and_is_safe_to_repeat(self):
        for name, text in (("pkg-config", "#!/bin/sh\nexit 0\n"),
                           # Stands in for the compiler: copies the fake program to the -o path.
                           ("cc", f'#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\ncp {self.repo}/build/host/demo "$2.new" && mv "$2.new" "$2"\n'),
                           ("sudo", "#!/bin/sh\nexit 0\n")):
            (self.bin / name).write_text(text)
            (self.bin / name).chmod(0o755)
        first = self.run_script("demo.sh", "setup", check=False)
        for step in ("Step 1/6", "Built", "Key created", "already paired", "Source copied", "Key copied", "Step 6/6"):
            self.assertIn(step, first.stdout, first.stdout + first.stderr)
        self.assertTrue((self.board / "demo.sh").is_file())
        self.assertTrue((self.board / "link.psk").is_file())
        second = self.run_script("demo.sh", "setup", check=False)
        self.assertIn("Using the existing key", second.stdout)
        self.assertIn("same key", second.stdout)
        # A different key on the board stops setup and is never replaced.
        (self.board / "link.psk").write_bytes(os.urandom(32))
        before = (self.board / "link.psk").read_bytes()
        third = self.run_script("demo.sh", "setup", check=False)
        self.assertNotEqual(third.returncode, 0)
        self.assertIn("different key", third.stderr)
        self.assertEqual((self.board / "link.psk").read_bytes(), before)

    @unittest.skipUnless(shutil.which("cc"), "needs a C compiler")
    def test_board_build_ignores_stale_files_from_older_deploys(self):
        self.run_script("demo.sh", "deploy")
        src = self.board / "src"
        # Files an older deploy left in src/ must never shadow the current headers.
        for name in ("terminal.h", "protocol.h", "events.h", "transfer.h", "transport.h"):
            (src / name).write_text('#error "stale header from an older deploy"\n')
        build = self.tmp / "board-build"
        build.mkdir()
        sources = sorted(str(path) for path in (src / "demo").glob("*.c"))
        result = subprocess.run(["cc", "-std=c99", "-Wall", "-Wextra", "-Werror", "-DDEMO_SERIAL_ONLY",
                                 "-DDEMO_TERMINAL", f"-I{src / 'demo'}", *sources, str(src / "aead_uio_api.c"),
                                 "-lcrypto", "-o", str(build / "demo_kv260")], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_board_loads_bitstream_and_clock_in_one_sudo_call(self):
        log = self.tmp / "sudo.log"
        (self.bin / "sudo").write_text(f'#!/bin/sh\nprintf "CALL %s\\n" "$*" >>{log}\n')
        (self.bin / "sudo").chmod(0o755)
        bitstream = self.tmp / "design.bit"
        bitstream.write_bytes(b"bitstream")
        self.env.update(DEMO_BIT=str(bitstream), DEMO_CLOCK="100000000")
        self.run_script("demo.sh", "keygen")
        self.run_script("demo.sh", "deploy")
        self.run_script("demo.sh", "copy-key")
        result = self.run_script("demo.sh", "board", check=False)
        self.assertNotEqual(result.returncode, 0)  # no real FPGA Manager here
        self.assertEqual((self.board / "bit/demo-design.bit").read_bytes(), b"bitstream")
        calls = log.read_text().split("CALL ")[1:]
        self.assertEqual(len(calls), 1, calls)
        for part in ("demo-design.bit /lib/firmware/", "fpga0/firmware", "echo 100000000 >", "fclk0/set_rate"):
            self.assertIn(part, calls[0])

    def test_laptop_waits_for_board_then_connects(self):
        self.run_script("demo.sh", "keygen")
        laptop_marker = self.tmp / "run" / f"demo-{os.getuid()}" / "laptop"
        process = subprocess.Popen([str(self.repo / "software/demo/demo.sh"), "laptop"], env=self.env,
                                   stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   text=True)
        try:
            deadline = time.monotonic() + 10
            while not laptop_marker.exists():
                self.assertLess(time.monotonic(), deadline)
                time.sleep(0.1)
            time.sleep(2)
            self.assertIsNone(process.poll(), "laptop must wait while no board endpoint runs")
            (laptop_marker.parent / "board").write_text("fake@board\n")
            (self.board / ".run").mkdir(parents=True)
            holder = subprocess.Popen(["sleep", "30"])
            self.addCleanup(lambda: (holder.kill(), holder.wait()))
            (self.board / ".run/ready").write_text(f"{holder.pid}\n")
            output, _ = process.communicate(timeout=20)
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
        self.assertEqual(process.returncode, 0, output)
        self.assertIn("Waiting for the board", output)
        self.assertIn("endpoint --role laptop", output)
        self.assertFalse(laptop_marker.exists(), "the laptop marker is removed on exit")

    def test_a_second_copy_of_the_same_split_is_refused(self):
        import fcntl
        run = self.tmp / "run" / f"demo-{os.getuid()}"
        run.mkdir(mode=0o700)
        for split in ("board", "laptop"):
            with open(run / f"{split}.lock", "w") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)  # another copy holds it
                result = self.run_script("demo.sh", split, check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(f"Another 'demo.sh {split}' is already running", result.stderr)

    def test_laptop_rebuilds_only_when_the_build_is_stale(self):
        for name, text in (("pkg-config", "#!/bin/sh\nexit 0\n"),
                           ("cc", f'#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\ncp {self.repo}/build/host/demo "$2.new" && mv "$2.new" "$2"\n')):
            (self.bin / name).write_text(text)
            (self.bin / name).chmod(0o755)
        binary = self.repo / "build/host/demo"
        source = self.repo / "software/demo/protocol.c"
        # No laptop key, so the command stops right after the (re)build decision.
        os.utime(source, (time.time() + 60, time.time() + 60))
        stale = self.run_script("demo.sh", "laptop", check=False)
        self.assertIn("Building laptop program", stale.stdout)
        self.assertIn("Bad laptop key", stale.stderr)
        os.utime(binary, (time.time() + 120, time.time() + 120))
        fresh = self.run_script("demo.sh", "laptop", check=False)
        self.assertNotIn("Building laptop program", fresh.stdout)
        self.assertIn("Bad laptop key", fresh.stderr)


if __name__ == "__main__":
    unittest.main()
