"""Console security and backpressure tests; no radio, kv260 or third-party Python packages."""
import importlib.util
import io
import json
import os
import contextlib
from pathlib import Path
import select
import socket
import subprocess
import sys
import tempfile
import time
import types
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
CONSOLE = ROOT / "software/demo/console.py"
spec = importlib.util.spec_from_file_location("demo_console", CONSOLE)
console = importlib.util.module_from_spec(spec)
spec.loader.exec_module(console)


class ConsoleTests(unittest.TestCase):
    def test_colors_only_on_capable_terminals_and_no_color_override(self):
        class Terminal(io.StringIO):
            def isatty(self): return True
        with mock.patch.dict(os.environ, {"TERM": "xterm-256color"}, clear=True):
            self.assertRegex(console.colorize("[ERROR] failure", Terminal()),
                             r"^\x1b\[1;34m\(\d\d:\d\d:\d\d\)\x1b\[0m\x1b\[1;31m\[ERROR\]\x1b\[0m failure$")
            self.assertIn("\033[1;35m[CORE]\033[0m", console.colorize("[CORE] phase", Terminal()))
            self.assertEqual(console.colorize("[peer]", io.StringIO()), "[peer]")
            self.assertRegex(console.colorize("[ERROR] failure", io.StringIO()),
                             r"^\(\d\d:\d\d:\d\d\)\[ERROR\] failure$")
        for variables in ({"TERM": "dumb"}, {"TERM": "xterm", "NO_COLOR": ""}):
            with mock.patch.dict(os.environ, variables, clear=True):
                self.assertRegex(console.colorize("[ERROR] failure", Terminal()),
                                 r"^\(\d\d:\d\d:\d\d\)\[ERROR\] failure$")
                self.assertEqual(console.colorize("[peer]", Terminal()), "[peer]")

    def test_routine_heartbeats_are_hidden_but_failures_remain_visible(self):
        record = dict(event="frame.accepted", detail="seq=3 type=32 bytes=0 result=0", dropped=0)
        self.assertTrue(console.routine_heartbeat(record))
        for event, detail in (("frame.auth_rejected", "type=32 result=-2"),
                              ("aead.end", "type=32 result=-2"),
                              ("core.phase", "type=32 phase=auth_rejected"),
                              ("frame.accepted", "type=1 result=0"),
                              ("frame.accepted", "type=111 result=0")):
            self.assertFalse(console.routine_heartbeat({**record, "event": event, "detail": detail}))
        self.assertFalse(console.routine_heartbeat({**record, "dropped": 2}))

    def test_model_guide_prints_once_per_run_and_file_chunks_are_summarized(self):
        def record(event, detail, source="kv260", run="aaaaaaaa", dropped=0):
            return dict(event=event, detail=detail, dropped=dropped, source=source, run=run, mono_ms=0)
        view = console.View(explain=True)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            for _ in range(3):
                view.show(record("aead.begin", "mode=encrypt seq=0 type=1"))
            view.show(record("aead.begin", "mode=encrypt seq=0 type=1", run="bbbbbbbb"))
            view.show(record("file.progress", "phase=Offering bytes=0 total=99999 percent=0"))
            for i in range(30):
                view.show(record("frame.encoded", f"seq={i} type=4 bytes=4127"))
                view.show(record("link.sent", "type=8 wire_bytes=33"))
            view.show(record("frame.auth_rejected", "seq=9 type=4 result=-2"))
            view.show(record("frame.encoded", "seq=40 type=16 bytes=40"))
            view.show(record("file.complete", "bytes=99999 peer_confirmed=1"))
        text = out.getvalue()
        self.assertEqual(text.count("[MODEL] Algorithm guide"), 2)  # once per run, not per record
        self.assertEqual(text.count("frame.encoded"), console.BULK_SHOWN // 2 + 1)
        self.assertIn("50 routine CHUNK and ACK events hidden", text)
        self.assertIn("frame.auth_rejected", text)  # failures are never hidden
        self.assertLess(text.index("routine CHUNK"), text.index("file.complete"))
        after = io.StringIO()
        with contextlib.redirect_stdout(after):
            view.show(record("frame.encoded", "seq=41 type=4 bytes=4127"))
        self.assertIn("frame.encoded", after.getvalue())  # nothing is hidden outside a transfer

    def test_loopback_only_and_record_validation(self):
        for value in ("0.0.0.0:8765", "192.168.2.1:8765", "127.0.0.1:0", "localhost:no"):
            with self.assertRaises(Exception):
                console.endpoint(value)
        self.assertEqual(console.endpoint("localhost:8765"), ("127.0.0.1", 8765))
        record = dict(event="core.phase", detail="hello\x1b[31m\n", mono_ms=1, dropped=0,
                      source="kv260", run="12345678", key="should never be forwarded")
        cleaned = console.validate(record)
        self.assertNotIn("key", cleaned)
        self.assertNotIn("\x1b", cleaned["detail"])
        self.assertNotIn("\n", cleaned["detail"])
        for field, value in (("source", "x\nspoof"), ("detail", "x" * 641), ("mono_ms", True),
                             ("dropped", -1), ("run", "bad"), ("event", "x\nevil")):
            bad = {**record, field: value}
            with self.assertRaises(ValueError):
                console.validate(bad)

    def test_console_accepts_fragmented_record_and_survives_bad_clients(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "events.jsonl"
            output = tempfile.TemporaryFile()
            with socket.socket() as reservation:
                reservation.bind(("127.0.0.1", 0))
                port = reservation.getsockname()[1]
            p = subprocess.Popen([sys.executable, str(CONSOLE), "serve", "--listen", f"127.0.0.1:{port}",
                                  "--save", str(log)], stdout=output, stderr=output)
            try:
                deadline = time.monotonic() + 5
                while b"Console listening" not in os.pread(output.fileno(), 100000, 0):
                    self.assertIsNone(p.poll())
                    self.assertLess(time.monotonic(), deadline)
                    time.sleep(0.01)
                for bad in (b"x" * 3000, b"{bad json}\n", b'"not a record"\n'):
                    with socket.create_connection(("127.0.0.1", port)) as client:
                        client.sendall(bad)
                packet = json.dumps(dict(event="frame.accepted", detail="bytes=5", mono_ms=3, dropped=0,
                                         source="kv260", run="12345678")).encode() + b"\n"
                with socket.create_connection(("127.0.0.1", port)) as client:
                    for part in (packet[:5], packet[5:17], packet[17:]):
                        client.sendall(part)
                    deadline = time.monotonic() + 5
                    while not log.read_text():
                        self.assertLess(time.monotonic(), deadline)
                        time.sleep(0.01)
                self.assertEqual(json.loads(log.read_text())["event"], "frame.accepted")
                self.assertEqual(log.stat().st_mode & 0o777, 0o600)
                second = subprocess.run([sys.executable, str(CONSOLE), "serve", "--listen", "127.0.0.1:1",
                                         "--save", str(log)], capture_output=True, timeout=5)
                self.assertNotEqual(second.returncode, 0)  # Never overwrite existing saved log.
                self.assertIsNone(p.poll())
            finally:
                p.terminate()
                p.wait(3)
                output.close()

    def test_server_highlights_time_on_pty_and_keeps_json_plain(self):
        with tempfile.TemporaryDirectory() as directory, socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
            reservation.close()
            path = Path(directory) / "events.jsonl"
            master, slave = os.openpty()
            env = dict(os.environ, TERM="xterm-256color")
            env.pop("NO_COLOR", None)
            process = subprocess.Popen([sys.executable, str(CONSOLE), "serve", "--listen", f"127.0.0.1:{port}",
                                        "--save", str(path)], stdin=subprocess.DEVNULL,
                                       stdout=slave, stderr=slave, env=env)
            os.close(slave)
            try:
                def read_until(needle):
                    data = bytearray()
                    deadline = time.monotonic() + 5
                    while needle not in data and time.monotonic() < deadline:
                        if select.select([master], [], [], .1)[0]: data.extend(os.read(master, 4096))
                    self.assertIn(needle, data)
                    return bytes(data)
                read_until(b"Console listening")
                record = dict(event="frame.accepted", detail="bytes=5", mono_ms=3, dropped=0,
                              source="kv260", run="12345678")
                with socket.create_connection(("127.0.0.1", port)) as client:
                    client.sendall(json.dumps(record).encode() + b"\n")
                    displayed = read_until(b"frame.accepted")
                    client.sendall(json.dumps({**record, "source": "laptop"}).encode() + b"\n")
                    laptop_display = read_until(b"frame.accepted")
                self.assertRegex(displayed, rb"\x1b\[1;34m\(\d\d:\d\d:\d\d\)\x1b\[0m\x1b\[36m\[FRAME\]\x1b\[0m")
                self.assertIn(b"\x1b[1;35m<kv260>\x1b[0m", displayed)
                self.assertIn(b"\x1b[1;36m<laptop>\x1b[0m", laptop_display)
                self.assertNotIn(b"12345678", displayed + laptop_display)
                deadline = time.monotonic() + 5
                while not path.read_text():
                    self.assertLess(time.monotonic(), deadline)
                    time.sleep(.01)
                self.assertNotIn("\x1b", path.read_text())
            finally:
                process.terminate()
                process.wait(5)
                os.close(master)

    def test_missing_console_does_not_stop_child(self):
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        result = subprocess.run([sys.executable, str(CONSOLE), "run", "--name", "laptop", "--server",
                                 f"127.0.0.1:{port}", "--", sys.executable, "-c", "print('child worked')"],
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("child worked", result.stdout)
        self.assertIn("Console unavailable", result.stderr)

    def test_relay_preserves_endpoint_losses_across_reconnect(self):
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        child = ("import json,os,time\n"
                 "fd=int(os.environ['DEMO_EVENT_FD'])\n"
                 "def emit(name, lost):\n"
                 " os.write(fd,(json.dumps(dict(event=name,detail='test',mono_ms=0,dropped=lost))+'\\n').encode())\n"
                 "emit('test.before',7)\n"
                 "time.sleep(3)\n"
                 "emit('test.after',0)\n"
                 "time.sleep(.3)\n")
        with tempfile.TemporaryFile() as log:
            process = subprocess.Popen([sys.executable, str(CONSOLE), "run", "--name", "test", "--server",
                                        f"127.0.0.1:{port}", "--", sys.executable, "-c", child],
                                       stdout=log, stderr=log)
            try:
                deadline = time.monotonic() + 5
                while b"Console unavailable" not in os.pread(log.fileno(), 10000, 0):
                    self.assertIsNone(process.poll())
                    self.assertLess(time.monotonic(), deadline)
                    time.sleep(.01)
                with socket.socket() as listener:
                    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                    listener.bind(("127.0.0.1", port))
                    listener.listen(1)
                    listener.settimeout(7)
                    connection, _ = listener.accept()
                    with connection:
                        connection.settimeout(7)
                        packet = bytearray()
                        while b"\n" not in packet:
                            chunk = connection.recv(4096)
                            self.assertTrue(chunk)
                            packet.extend(chunk)
                record = json.loads(packet.split(b"\n", 1)[0])
                self.assertEqual(record["event"], "test.after")
                self.assertEqual(record["dropped"], 8)
                self.assertEqual(process.wait(5), 0)
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait(5)

    def test_relay_forwards_a_burst_without_falling_behind(self):
        child = ("import json,os,time\n"
                 "fd=int(os.environ['DEMO_EVENT_FD'])\n"
                 "for i in range(200):\n"
                 " os.write(fd,(json.dumps(dict(event='test.burst',detail=str(i),mono_ms=0,dropped=0))+'\\n').encode())\n"
                 " time.sleep(.001)\n"
                 "time.sleep(2)\n")
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen(1)
            listener.settimeout(5)
            process = subprocess.Popen([sys.executable, str(CONSOLE), "run", "--name", "test", "--server",
                                        f"127.0.0.1:{listener.getsockname()[1]}", "--", sys.executable, "-c", child],
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                connection, _ = listener.accept()
                started = time.monotonic()
                received = bytearray()
                with connection:
                    connection.settimeout(5)
                    while received.count(b"\n") < 200:
                        chunk = connection.recv(65536)
                        self.assertTrue(chunk)
                        received.extend(chunk)
                # The relay used to send one record per 50 ms select timeout (about 10 s for 200).
                self.assertLess(time.monotonic() - started, 1.5)
            finally:
                process.terminate()
                process.wait(5)

    def test_relay_counts_unsent_record_and_its_prior_losses(self):
        class Connection:
            def __init__(self, fail=False):
                self.fail = fail
                self.data = bytearray()
            def setblocking(self, _value): pass
            def close(self): pass
            def send(self, data):
                if self.fail: raise BrokenPipeError()
                self.data.extend(data)
                return len(data)

        first, second = Connection(fail=True), Connection()
        child = ("import json,os,time\n"
                 "fd=int(os.environ['DEMO_EVENT_FD'])\n"
                 "def emit(name, lost):\n"
                 " os.write(fd,(json.dumps(dict(event=name,detail='test',mono_ms=0,dropped=lost))+'\\n').encode())\n"
                 "emit('test.before',7)\n"
                 "time.sleep(2.5)\n"
                 "emit('test.after',0)\n"
                 "time.sleep(.2)\n")
        with mock.patch.object(console.socket, "create_connection", side_effect=[first, second]):
            self.assertEqual(console.relay([sys.executable, "-c", child], "test", ("127.0.0.1", 1)), 0)
        record = json.loads(bytes(second.data).split(b"\n", 1)[0])
        self.assertEqual(record["event"], "test.after")
        self.assertEqual(record["dropped"], 8)

    def test_relay_warns_if_losses_cannot_be_reported_before_exit(self):
        child = ("import json,os\n"
                 "fd=int(os.environ['DEMO_EVENT_FD'])\n"
                 "record=dict(event='test.last',detail='test',mono_ms=0,dropped=7)\n"
                 "os.write(fd,(json.dumps(record)+'\\n').encode())\n")
        errors = io.StringIO()
        with mock.patch.object(console.socket, "create_connection", side_effect=OSError()), \
             contextlib.redirect_stderr(errors):
            self.assertEqual(console.relay([sys.executable, "-c", child], "test", ("127.0.0.1", 1)), 0)
        self.assertIn("8 diagnostic events could not be reported", errors.getvalue())


if __name__ == "__main__":
    unittest.main()
