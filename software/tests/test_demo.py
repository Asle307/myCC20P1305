"""Independent Python peer, real C CLI, fragmented socket streams and safe files.

Requires a C compiler, pkg-config, OpenSSL/BlueZ development files and cryptography.
No radio, PSK fixture, FPGA, RTL simulation or kv260 access is used here.
"""
import fcntl
import hashlib
import hmac
import io
import os
from pathlib import Path
import pty
import re
import select
import shlex
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import tarfile
import termios
import time
import unittest

from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.hashes import SHA256
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

ROOT = Path(__file__).resolve().parents[2]
LIMIT = 1024 * 1024
CHAT, OFFER, CHUNK, ACK, END, HEARTBEAT, CLOSE = (1, 2, 4, 8, 16, 32, 64)


def header(kind, role, sequence, length):
    return bytes((0x36, (kind << 1) | role, length >> 8, length & 0xff)) + sequence.to_bytes(12, "big")


def hs(kind, role):
    return b"SLH2" + bytes((kind, role, 0, 0))


def mac(key, label, transcript):
    return hmac.digest(key, b"secure-link-v2 " + label + transcript, "sha256")


class Endpoint:
    def __init__(self, case, executable, directory, role=0, key=None, timeout=1000, socket_buffer=None,
                 verbose=False):
        self.case = case
        self.root = Path(directory)
        self.root.mkdir()
        self.receive = self.root / "received"
        self.receive.mkdir(mode=0o700)
        self.psk = os.urandom(32) if key is None else key
        self.key_file = self.root / "secret.key"
        self.key_file.write_bytes(self.psk)
        self.key_file.chmod(0o600)
        self.role = role
        self.sock, child = socket.socketpair()
        if socket_buffer is not None:
            for sock in (self.sock, child):
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, socket_buffer)
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, socket_buffer)
        self.sock.settimeout(5)
        self.logfile = tempfile.TemporaryFile()
        self.process = subprocess.Popen(
            [str(executable), "--role", "laptop" if role else "kv260", "--test-fd", str(child.fileno()),
             "--psk", str(self.key_file), "--receive", str(self.receive), "--timeout-ms", str(timeout)] +
            (["--verbose"] if verbose else []),
            pass_fds=(child.fileno(),), stdin=subprocess.PIPE, stdout=self.logfile, stderr=self.logfile)
        child.close()
        self.tx = self.rx = 0
        case.addCleanup(self.cleanup)

    def log(self):
        return os.pread(self.logfile.fileno(), 4 * 1024 * 1024, 0).decode("utf-8", errors="replace")

    def wait(self, text, timeout=5, count=1):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.log().count(text) >= count:
                return
            if self.process.poll() is not None:
                break
            time.sleep(0.005)
        self.case.fail(f"Missing {text!r} (count={count}), exit={self.process.poll()}:\n{self.log()}")

    def command(self, line):
        self.process.stdin.write(line.encode("utf-8") + b"\n")
        self.process.stdin.flush()

    def exact(self, size):
        result = bytearray()
        while len(result) < size:
            block = self.sock.recv(size - len(result))
            if not block:
                raise EOFError(self.log())
            result.extend(block)
        return bytes(result)

    def write(self, data, fragmented=False):
        if fragmented:
            # Odd segment sizes cover both split fields and coalesced boundaries.
            for offset in range(0, len(data), 7):
                self.sock.sendall(data[offset:offset + 7])
        else:
            self.sock.sendall(data)

    def handshake(self, corrupt=None, fragmented=False):
        if self.role == 0:
            client = hs(1, 1) + os.urandom(32)
            self.write(client, fragmented)
            server = self.exact(72)
            self.case.assertEqual(server[:8], hs(2, 0))
            transcript = client + server[:40]
            self.case.assertEqual(server[40:], mac(self.psk, b"server", transcript))
            self.case.assertNotIn("Session established:", self.log())
            auth = hs(3, 1) + mac(self.psk, b"client", transcript)
            if corrupt is True:
                auth = auth[:-1] + bytes((auth[-1] ^ 1,))
            self.write(auth, fragmented)
            if corrupt is True:
                return
        else:
            client = self.exact(40)
            self.case.assertEqual(client[:8], hs(1, 1))
            server = hs(2, 0) + os.urandom(32)
            transcript = client + server
            response = server + mac(self.psk, b"server", transcript)
            if corrupt is True:
                # Alter a challenge but leave its old MAC: transcript binding.
                response = response[:9] + bytes((response[9] ^ 1,)) + response[10:]
            self.write(response, fragmented)
            if corrupt is True:
                return
            auth = self.exact(40)
            self.case.assertEqual(auth, hs(3, 1) + mac(self.psk, b"client", transcript))
            self.case.assertNotIn("Session established:", self.log())
        self.keys = [HKDF(algorithm=SHA256(), length=32, salt=hashlib.sha256(transcript).digest(),
                          info=b"secure-link-v2 " + direction).derive(self.psk)
                     for direction in (b"kv260 to laptop", b"laptop to kv260")]
        if self.role == 0:
            self.case.assertEqual(self.exact(40), hs(4, 0) + mac(self.keys[0], b"finished", transcript))
        else:
            finished = hs(4, 0) + mac(self.keys[0], b"finished", transcript)
            if corrupt == "finished":
                self.write(finished[:-1] + bytes((finished[-1] ^ 1,)))
                return
            self.write(finished, fragmented)
        self.wait("Session established:")

    def make(self, kind, data=b"", sequence=None):
        sequence = self.tx if sequence is None else sequence
        aad = header(kind, 1 - self.role, sequence, len(data))
        nonce = sequence.to_bytes(12, "big")
        return aad + ChaCha20Poly1305(self.keys[1 - self.role]).encrypt(nonce, data, aad)

    def send(self, kind, data=b"", fragmented=False):
        wire = self.make(kind, data)
        self.write(wire, fragmented)
        self.tx += 1
        return wire

    def frame(self, expected=None):
        while True:
            aad = self.exact(16)
            magic, encoded_type, length = struct.unpack("!BBH", aad[:4])
            kind, direction = encoded_type >> 1, encoded_type & 1
            sequence = int.from_bytes(aad[4:16], "big")
            self.case.assertEqual((magic, direction, length & 0xf000), (0x36, self.role, 0))
            self.case.assertLessEqual(length, 4095)
            self.case.assertEqual(sequence, self.rx)
            cipher = self.exact(length + 16)
            data = ChaCha20Poly1305(self.keys[self.role]).decrypt(sequence.to_bytes(12, "big"), cipher, aad)
            self.rx += 1
            if kind == HEARTBEAT:
                self.send(HEARTBEAT)
                continue
            if expected is not None:
                self.case.assertEqual(kind, expected, self.log())
            return kind, data, sequence

    def exit(self, expected=0):
        self.send(CLOSE)
        self.case.assertEqual(self.process.wait(5), expected, self.log())
        self.case.assertNotIn("runtime error", self.log())

    def cleanup(self):
        self.sock.close()
        if self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(3)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(3)
        self.process.stdin.close()
        self.logfile.close()


class DemoTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory()
        cls.build = Path(cls.temporary.name)
        cls.flags = ["cc", "-std=c99", "-O2", "-g", "-Wall", "-Wextra", "-Werror",
                     "-DDEMO_TERMINAL", "-I" + str(ROOT / "software/demo"),
                     "-fsanitize=address,undefined", "-fno-sanitize-recover=all"]
        cls.libs = shlex.split(subprocess.check_output(["pkg-config", "--cflags", "--libs", "openssl", "bluez"], text=True))
        # Every demo module except main.c, so unit tests can link them too.
        cls.sources = sorted(str(path) for path in (ROOT / "software/demo").glob("*.c") if path.name != "main.c")
        cls.sources.append(str(ROOT / "software/aead_uio_api.c"))
        main = str(ROOT / "software/demo/main.c")
        cls.cli = cls.build / "demo"
        cls.test_cli = cls.build / "demo_test"
        for output, extra in ((cls.cli, []), (cls.test_cli, ["-DDEMO_TESTING"])):
            subprocess.run(cls.flags + extra + [main] + cls.sources + cls.libs + ["-o", str(output)], check=True)
        cls.short_write_cli = cls.build / "demo_short_write"
        subprocess.run(cls.flags + ["-DDEMO_TESTING", main] + cls.sources +
                       [str(ROOT / "software/tests/test_short_write.c"), "-Wl,--wrap=write"] +
                       cls.libs + ["-o", str(cls.short_write_cli)], check=True)
        serial_cli = cls.build / "demo_serial"
        crypto_libs = shlex.split(subprocess.check_output(["pkg-config", "--cflags", "--libs", "openssl"], text=True))
        subprocess.run(cls.flags + ["-DDEMO_SERIAL_ONLY", main] + cls.sources + crypto_libs +
                       ["-o", str(serial_cli)], check=True)
        cls.events_unit = cls.build / "test_events"
        subprocess.run(cls.flags + [str(ROOT / "software/tests/test_events.c"),
                                   str(ROOT / "software/demo/events.c"),
                                   "-o", str(cls.events_unit)], check=True)
        cls.line_unit = cls.build / "test_line"
        subprocess.run(cls.flags + [str(ROOT / "software/tests/test_line.c"),
                                   str(ROOT / "software/demo/line.c"),
                                   "-o", str(cls.line_unit)], check=True)
        msg = "☃".encode()
        aad = header(CHAT, 1, 0, len(msg))
        vector = aad + ChaCha20Poly1305(bytes(range(32))).encrypt(bytes(12), msg, aad)
        (cls.build / "protocol_vector.h").write_text("static const uint8_t protocol_vector[] = {" +
                                                     ",".join(map(str, vector)) + "};\n")
        cls.unit = cls.build / "test_demo"
        subprocess.run(cls.flags + ["-I" + str(cls.build), str(ROOT / "software/tests/test_demo.c")] +
                       cls.sources + cls.libs + ["-o", str(cls.unit)], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.serial = 0

    def link(self):
        """Two connected sockets standing in for the Bluetooth link, one end per role."""
        kv260, laptop = socket.socketpair()
        self.addCleanup(kv260.close)
        self.addCleanup(laptop.close)
        return {"kv260": kv260, "laptop": laptop}

    def endpoint(self, **kwargs):
        self.serial += 1
        executable = kwargs.pop("executable", self.test_cli)
        return Endpoint(self, executable, self.root / f"endpoint{self.serial}", **kwargs)

    def test_wire_vector_private_output_nonce_bounds_and_serial(self):
        result = subprocess.run([str(self.unit)], text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS demo", result.stdout)
        result = subprocess.run([str(self.cli), "--test-fd", "3"], capture_output=True)
        self.assertEqual(result.returncode, 2)  # Test backdoor is absent from production.

    def test_nonblocking_event_channel(self):
        result = subprocess.run([str(self.events_unit)], capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS nonblocking metadata events", result.stdout)

    def test_line_editing_and_bounded_history(self):
        result = subprocess.run([str(self.line_unit)], capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS line editing", result.stdout)

    def test_cli_colors_on_pty_and_plain_output_when_redirected(self):
        env = dict(os.environ, TERM="xterm-256color")
        env.pop("NO_COLOR", None)
        redirected = subprocess.run([str(self.cli), "--help"], env=env, capture_output=True)
        self.assertEqual(redirected.returncode, 0)
        self.assertNotIn(b"\x1b[", redirected.stdout)
        for no_color in (False, True):
            master, slave = os.openpty()
            run_env = {**env, **({"NO_COLOR": "1"} if no_color else {})}
            try:
                p = subprocess.Popen([str(self.cli), "--help"], env=run_env, stdin=subprocess.DEVNULL,
                                     stdout=slave, stderr=slave)
                os.close(slave)
                slave = -1
                data = bytearray()
                while True:
                    try: part = os.read(master, 4096)
                    except OSError: break
                    if not part: break
                    data.extend(part)
                self.assertEqual(p.wait(5), 0)
                self.assertEqual(b"\x1b[2m[HELP]\x1b[0m" in data, not no_color)
                if no_color:
                    self.assertRegex(data, rb"\(\d\d:\d\d:\d\d\)\[HELP\]")
                else:
                    self.assertRegex(data, rb"\x1b\[1;34m\(\d\d:\d\d:\d\d\)\x1b\[0m\x1b\[2m\[HELP\]\x1b\[0m")
            finally:
                os.close(master)
                if slave >= 0: os.close(slave)

    def test_interactive_prompt_redraw_lengths_and_terminal_restore(self):
        key = self.root / "terminal.key"
        key.write_bytes(bytes(range(32)))
        key.chmod(0o600)
        kv260_dir, laptop_dir = self.root / "kv260-rx", self.root / "laptop-rx"
        kv260_dir.mkdir(mode=0o700)
        laptop_dir.mkdir(mode=0o700)
        link = self.link()
        kv260_log = tempfile.TemporaryFile()
        kv260 = subprocess.Popen([str(self.test_cli), "--role", "kv260", "--test-fd", str(link["kv260"].fileno()),
                                  "--psk", str(key), "--receive", str(kv260_dir), "--timeout-ms", "10000"],
                                 stdin=subprocess.PIPE, stdout=kv260_log, stderr=kv260_log,
                                 pass_fds=(link["kv260"].fileno(),))
        link["kv260"].close()
        master, slave = os.openpty()
        original_mode = termios.tcgetattr(slave)
        laptop = None

        def kv260_output():
            return os.pread(kv260_log.fileno(), 200000, 0)

        def wait_for(predicate, timeout=8):
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                if predicate(): return
                self.assertIsNone(kv260.poll(), kv260_output())
                if laptop is not None: self.assertIsNone(laptop.poll(), kv260_output())
                time.sleep(.01)
            self.fail("timed out: " + repr(kv260_output()[-500:]))

        def read_until(needle, timeout=8):
            data = bytearray()
            deadline = time.monotonic() + timeout
            while needle not in data and time.monotonic() < deadline:
                if select.select([master], [], [], .1)[0]:
                    data.extend(os.read(master, 65536))
            self.assertIn(needle, data, repr(bytes(data[-500:])))
            return bytes(data)

        try:
            env = dict(os.environ, TERM="xterm-256color", NO_COLOR="1")
            laptop = subprocess.Popen([str(self.test_cli), "--role", "laptop", "--test-fd", str(link["laptop"].fileno()),
                                       "--psk", str(key), "--receive", str(laptop_dir), "--timeout-ms", "10000"],
                                      stdin=slave, stdout=slave, stderr=slave, env=env,
                                      pass_fds=(link["laptop"].fileno(),))
            link["laptop"].close()
            read_until(b"laptop> ")
            wait_for(lambda: b"Session established:" in kv260_output())
            os.write(master, b"half typed")
            read_until(b"laptop> half typed")
            kv260.stdin.write(b"/msg hello\n")
            kv260.stdin.flush()
            displayed = read_until(b"laptop> half typed")
            self.assertIn(b"[CHAT] From kv260: hello", displayed)
            os.write(master, b" tail\n")
            wait_for(lambda: b"[CHAT] From laptop: half typed tail\n" in kv260_output())
            read_until(b"Chat delivered")

            # /clear wipes the screen and scrollback, then redraws the prompt.
            os.write(master, b"/clear\n")
            read_until(b"\x1b[H\x1b[2J\x1b[3Jlaptop> ")

            os.write(master, b"A" * 4095 + b"\n")
            wait_for(lambda: b"[CHAT] From laptop: " + b"A" * 4095 + b"\n" in kv260_output())
            read_until(b"Chat delivered")
            os.write(master, b"B" * 4104 + b"\n")
            read_until(b"Input line discarded")
            self.assertIsNone(re.search(rb"\[CHAT\] From laptop: B+\n", kv260_output()))

            os.write(master, b"discard\x15" + "abé".encode() + b"\x7fZ\n")
            wait_for(lambda: b"[CHAT] From laptop: abZ\n" in kv260_output())
            read_until(b"Chat delivered")
            os.write(master, b"\x04")
            self.assertEqual(laptop.wait(5), 0)
            self.assertEqual(kv260.wait(5), 0)
            self.assertEqual(termios.tcgetattr(slave), original_mode)
        finally:
            for child in (laptop, kv260):
                if child is not None and child.poll() is None:
                    child.terminate()
                    try: child.wait(3)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait(3)
            os.close(master)
            os.close(slave)
            kv260.stdin.close()
            kv260_log.close()

    def test_cursor_and_history_on_both_terminal_roles(self):
        key = self.root / "editing.key"
        key.write_bytes(bytes(range(32)))
        key.chmod(0o600)
        link = self.link()
        masters, children, pending = {}, [], {}
        # The KV260 commonly starts in the POSIX locale; UTF-8 width still matters.
        env = dict(os.environ, TERM="xterm-256color", NO_COLOR="1", LC_ALL="C")

        def launch(role):
            receive = self.root / (role + "-editing")
            receive.mkdir(mode=0o700)
            master, slave = os.openpty()
            fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 24, 0, 0))
            masters[role] = master
            pending[master] = bytearray()
            try:
                child = subprocess.Popen([str(self.test_cli), "--role", role, "--test-fd", str(link[role].fileno()),
                                          "--psk", str(key), "--receive", str(receive), "--timeout-ms", "10000"],
                                         stdin=slave, stdout=slave, stderr=slave, env=env,
                                         pass_fds=(link[role].fileno(),))
            finally:
                os.close(slave)
                link[role].close()
            children.append(child)

        def wait_for(master, needle):
            data = pending[master]
            deadline = time.monotonic() + 8
            while needle not in data and time.monotonic() < deadline:
                if select.select([master], [], [], .1)[0]:
                    data.extend(os.read(master, 65536))
            self.assertIn(needle, data, repr(bytes(data[-800:])))
            end = data.index(needle) + len(needle)
            del data[:end]

        def delivered(sender, peer, expected):
            wait_for(peer, b"[CHAT] From " + role.encode() + b": " + expected)
            wait_for(sender, b"Chat delivered")

        try:
            launch("kv260")
            launch("laptop")
            for role, master in masters.items():
                wait_for(master, (role + "> ").encode())

            for role, other in (("laptop", "kv260"), ("kv260", "laptop")):
                sender, peer = masters[role], masters[other]
                prompt = (role + "> ").encode()
                left = b"\x1b[D"
                up, down = b"\x1b[A", b"\x1b[B"

                os.write(sender, b"Hello wrld" + left * 3 + b"o")
                wait_for(sender, prompt + b"Hello world\x1b[3D")
                # Peer output must redraw the draft and restore the cursor.
                os.write(peer, b"notification\n")
                wait_for(peer, b"Chat delivered")
                wait_for(sender, b"[CHAT] From " + other.encode() + b": notification")
                wait_for(sender, prompt + b"Hello world\x1b[3D")
                os.write(sender, b"\n")
                delivered(sender, peer, b"Hello world")

                os.write(sender, b"draft" + left * 2)
                wait_for(sender, prompt + b"draft\x1b[2D")
                os.write(sender, up)
                wait_for(sender, prompt + b"Hello world")
                os.write(sender, down)
                wait_for(sender, prompt + b"draft\x1b[2D")
                os.write(sender, b"X\n")
                delivered(sender, peer, b"draXft")
                os.write(sender, up)
                wait_for(sender, prompt + b"draXft")
                os.write(sender, up)
                wait_for(sender, prompt + b"Hello world")
                os.write(sender, down)
                wait_for(sender, prompt + b"draXft")

                os.write(sender, b"\x15" + "aé界b".encode() + left * 2 + "ø".encode())
                wait_for(sender, prompt + "aéø界b".encode() + b"\x1b[3D")
                os.write(sender, b"\n")
                delivered(sender, peer, "aéø界b".encode())

                long_line = b"0123456789abcdefghijklmnopqrst"
                os.write(sender, long_line + b"\x01")  # Ctrl-A scrolls back to the start.
                available = 24 - len(prompt) - 1
                wait_for(sender, prompt + long_line[:available - 3] + b"..." +
                         f"\x1b[{available}D".encode())
                os.write(sender, b"\x05" + left + b"!\n")
                delivered(sender, peer, long_line[:-1] + b"!" + long_line[-1:])

            os.write(masters["laptop"], b"/quit\n")
            for child in children:
                self.assertEqual(child.wait(5), 0)
        finally:
            for child in children:
                if child.poll() is None:
                    child.terminate()
                    try: child.wait(3)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait(3)
            for master in masters.values():
                os.close(master)

    def test_cursor_editing_on_dumb_terminal(self):
        key = self.root / "dumb.key"
        key.write_bytes(bytes(range(32)))
        key.chmod(0o600)
        link = self.link()
        peer_dir, laptop_dir = self.root / "dumb-peer", self.root / "dumb-laptop"
        peer_dir.mkdir(mode=0o700)
        laptop_dir.mkdir(mode=0o700)
        peer_log = tempfile.TemporaryFile()
        peer = subprocess.Popen([str(self.test_cli), "--role", "kv260", "--test-fd", str(link["kv260"].fileno()),
                                 "--psk", str(key), "--receive", str(peer_dir), "--timeout-ms", "10000"],
                                stdin=subprocess.PIPE, stdout=peer_log, stderr=peer_log,
                                pass_fds=(link["kv260"].fileno(),))
        link["kv260"].close()
        master, slave = os.openpty()
        laptop = None

        def read_until(needle):
            data = bytearray()
            deadline = time.monotonic() + 8
            while needle not in data and time.monotonic() < deadline:
                if select.select([master], [], [], .1)[0]:
                    data.extend(os.read(master, 65536))
            self.assertIn(needle, data, repr(bytes(data[-500:])))
            self.assertNotIn(b"\x1b", data)

        try:
            laptop = subprocess.Popen([str(self.test_cli), "--role", "laptop", "--test-fd", str(link["laptop"].fileno()),
                                       "--psk", str(key), "--receive", str(laptop_dir), "--timeout-ms", "10000"],
                                      stdin=slave, stdout=slave, stderr=slave,
                                      env=dict(os.environ, TERM="dumb"), pass_fds=(link["laptop"].fileno(),))
            link["laptop"].close()
            read_until(b"laptop> ")
            os.write(master, b"abcd\x1b[D\x1b[D")
            read_until(b"laptop> abcd\rlaptop> ab")
            os.write(master, b"X\n")
            read_until(b"Chat delivered")
            self.assertIn(b"[CHAT] From laptop: abXcd\n", os.pread(peer_log.fileno(), 200000, 0))
            os.write(master, b"\x1b[A")
            read_until(b"laptop> abXcd")
            os.write(master, b"\x15\x04")
            self.assertEqual(laptop.wait(5), 0)
            self.assertEqual(peer.wait(5), 0)
        finally:
            for child in (laptop, peer):
                if child is not None and child.poll() is None:
                    child.terminate()
                    try: child.wait(3)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait(3)
            os.close(master)
            os.close(slave)
            peer.stdin.close()
            peer_log.close()

    def test_both_devices_show_colored_prompts_and_redraw(self):
        key = self.root / "roles.key"
        key.write_bytes(bytes(range(32)))
        key.chmod(0o600)
        link = self.link()
        masters = []
        children = []
        env = dict(os.environ, TERM="xterm-256color")
        env.pop("NO_COLOR", None)

        def launch(role):
            receive = self.root / role
            receive.mkdir(mode=0o700)
            master, slave = os.openpty()
            masters.append(master)
            try:
                child = subprocess.Popen([str(self.test_cli), "--role", role, "--test-fd", str(link[role].fileno()),
                                          "--psk", str(key), "--receive", str(receive),
                                          "--timeout-ms", "10000"],
                                         stdin=slave, stdout=slave, stderr=slave, env=env,
                                         pass_fds=(link[role].fileno(),))
            finally:
                os.close(slave)
                link[role].close()
            children.append(child)
            return master

        def read_until(master, needle):
            data = bytearray()
            deadline = time.monotonic() + 8
            while needle not in data and time.monotonic() < deadline:
                if select.select([master], [], [], .1)[0]:
                    data.extend(os.read(master, 65536))
            self.assertIn(needle, data, repr(bytes(data[-500:])))
            return bytes(data)

        try:
            kv260 = launch("kv260")
            laptop = launch("laptop")
            kv260_prompt = b"\x1b[1;35mkv260> \x1b[0m"
            laptop_prompt = b"\x1b[1;36mlaptop> \x1b[0m"
            read_until(kv260, kv260_prompt)
            read_until(laptop, laptop_prompt)
            os.write(kv260, b"draft")
            read_until(kv260, kv260_prompt + b"draft")
            os.write(laptop, b"/msg hello\n")
            displayed = read_until(kv260, kv260_prompt + b"draft")
            self.assertIn(b"From laptop: hello", displayed)
            os.write(laptop, b"/quit\n")
            for child in children:
                self.assertEqual(child.wait(5), 0)
        finally:
            for child in children:
                if child.poll() is None:
                    child.terminate()
                    try: child.wait(3)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait(3)
            for master in masters:
                os.close(master)

    def test_tty_input_with_redirected_output_restores_after_sigterm(self):
        key = self.root / "redirected.key"
        key.write_bytes(bytes(range(32)))
        key.chmod(0o600)
        kv260_dir, laptop_dir = self.root / "redirect-kv260", self.root / "redirect-laptop"
        kv260_dir.mkdir(mode=0o700)
        laptop_dir.mkdir(mode=0o700)
        link = self.link()
        kv260_log, laptop_log = tempfile.TemporaryFile(), tempfile.TemporaryFile()
        kv260 = subprocess.Popen([str(self.test_cli), "--role", "kv260", "--test-fd", str(link["kv260"].fileno()),
                                  "--psk", str(key), "--receive", str(kv260_dir), "--timeout-ms", "10000"],
                                 stdin=subprocess.PIPE, stdout=kv260_log, stderr=kv260_log,
                                 pass_fds=(link["kv260"].fileno(),))
        link["kv260"].close()
        master, slave = os.openpty()
        original_mode = termios.tcgetattr(slave)
        laptop = None

        def output(file): return os.pread(file.fileno(), 200000, 0)
        def wait_for(predicate):
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline:
                if predicate(): return
                self.assertIsNone(kv260.poll(), output(kv260_log))
                if laptop is not None: self.assertIsNone(laptop.poll(), output(laptop_log))
                time.sleep(.01)
            self.fail("timed out: " + repr(output(laptop_log)[-500:]))

        try:
            laptop = subprocess.Popen([str(self.test_cli), "--role", "laptop", "--test-fd", str(link["laptop"].fileno()),
                                       "--psk", str(key), "--receive", str(laptop_dir), "--timeout-ms", "10000"],
                                      stdin=slave, stdout=laptop_log, stderr=laptop_log,
                                      pass_fds=(link["laptop"].fileno(),))
            link["laptop"].close()
            wait_for(lambda: b"Session established:" in output(laptop_log) and
                     not (termios.tcgetattr(slave)[3] & termios.ICANON))
            self.assertTrue(select.select([master], [], [], 2)[0])
            self.assertIn(b"laptop> ", os.read(master, 4096))
            os.write(master, b"X" * 4104 + b"\n")
            wait_for(lambda: b"Input line discarded" in output(laptop_log))
            self.assertNotIn(b"[CHAT] From laptop: X", output(kv260_log))
            self.assertNotIn(b"\x1b[", output(laptop_log))
            laptop.terminate()
            self.assertEqual(laptop.wait(5), 0)
            self.assertEqual(termios.tcgetattr(slave), original_mode)
        finally:
            for child in (laptop, kv260):
                if child is not None and child.poll() is None:
                    child.terminate()
                    try: child.wait(3)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait(3)
            os.close(master)
            os.close(slave)
            kv260.stdin.close()
            kv260_log.close()
            laptop_log.close()

    def test_relay_connection_notices_redraw_typed_input(self):
        key = self.root / "relay-pty.key"
        key.write_bytes(bytes(range(32)))
        key.chmod(0o600)
        kv260_dir, laptop_dir = self.root / "relay-kv260", self.root / "relay-laptop"
        kv260_dir.mkdir(mode=0o700)
        laptop_dir.mkdir(mode=0o700)
        link = self.link()
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        address = f"127.0.0.1:{port}"
        console = ROOT / "software/demo/console.py"
        kv260_log, server_log, second_log = (tempfile.TemporaryFile() for _ in range(3))
        server = subprocess.Popen([sys.executable, str(console), "serve", "--listen", address],
                                  stdout=server_log, stderr=server_log)
        second = kv260 = relay = None
        master, slave = os.openpty()
        original_mode = termios.tcgetattr(slave)

        def output(file): return os.pread(file.fileno(), 200000, 0)
        def wait_for(predicate, timeout=8):
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                if predicate(): return
                time.sleep(.01)
            self.fail("timed out; kv260=" + repr(output(kv260_log)[-500:]))
        def read_until_after(first, second_marker=None, timeout=8):
            data = bytearray()
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                start = data.find(first)
                if start >= 0 and (second_marker is None or second_marker in data[start:]): return bytes(data)
                if select.select([master], [], [], .1)[0]: data.extend(os.read(master, 65536))
            self.fail("PTY timeout: " + repr(bytes(data[-700:])))

        try:
            wait_for(lambda: b"Console listening" in output(server_log))
            kv260 = subprocess.Popen([str(self.test_cli), "--role", "kv260", "--test-fd", str(link["kv260"].fileno()),
                                      "--psk", str(key), "--receive", str(kv260_dir), "--timeout-ms", "10000"],
                                     stdin=subprocess.PIPE, stdout=kv260_log, stderr=kv260_log,
                                     pass_fds=(link["kv260"].fileno(),))
            link["kv260"].close()
            env = dict(os.environ, TERM="xterm-256color", NO_COLOR="1")
            relay = subprocess.Popen([sys.executable, str(console), "run", "--name", "laptop", "--server", address,
                                      "--", str(self.test_cli), "--role", "laptop", "--test-fd", str(link["laptop"].fileno()),
                                      "--psk", str(key), "--receive", str(laptop_dir), "--timeout-ms", "10000"],
                                     stdin=slave, stdout=slave, stderr=slave, env=env,
                                     pass_fds=(link["laptop"].fileno(),))
            link["laptop"].close()
            read_until_after(b"\r\nlaptop> ")
            os.write(master, b"draft")
            read_until_after(b"laptop> draft")
            server.terminate()
            server.wait(5)
            kv260.stdin.write(b"/msg hello\n")
            kv260.stdin.flush()
            read_until_after(b"[WARN] Console disconnected", b"laptop> draft")
            second = subprocess.Popen([sys.executable, str(console), "serve", "--listen", address],
                                      stdout=second_log, stderr=second_log)
            wait_for(lambda: b"Console listening" in output(second_log))
            read_until_after(b"[INFO] Console connected", b"laptop> draft")
            os.write(master, b" tail\n")
            wait_for(lambda: b"[CHAT] From laptop: draft tail\n" in output(kv260_log))
            read_until_after(b"Chat delivered")
            os.write(master, b"\x04")
            self.assertEqual(relay.wait(5), 0)
            self.assertEqual(kv260.wait(5), 0)
            self.assertEqual(termios.tcgetattr(slave), original_mode)
        finally:
            for child in (relay, kv260, second, server):
                if child is not None and child.poll() is None:
                    child.terminate()
                    try: child.wait(5)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait(3)
            os.close(master)
            os.close(slave)
            if kv260 is not None: kv260.stdin.close()
            kv260_log.close()
            server_log.close()
            second_log.close()

    def test_job_control_restores_terminal_and_preserves_input(self):
        key = self.root / "job-control.key"
        key.write_bytes(bytes(range(32)))
        key.chmod(0o600)
        kv260_dir, laptop_dir = self.root / "job-kv260", self.root / "job-laptop"
        kv260_dir.mkdir(mode=0o700)
        laptop_dir.mkdir(mode=0o700)
        link = self.link()
        kv260_log = tempfile.TemporaryFile()
        kv260 = subprocess.Popen([str(self.test_cli), "--role", "kv260", "--test-fd", str(link["kv260"].fileno()),
                                  "--psk", str(key), "--receive", str(kv260_dir), "--timeout-ms", "10000"],
                                 stdin=subprocess.PIPE, stdout=kv260_log, stderr=kv260_log,
                                 pass_fds=(link["kv260"].fileno(),))
        link["kv260"].close()
        shell_pid = None
        master = None

        def kv260_output(): return os.pread(kv260_log.fileno(), 100000, 0)
        def wait_for(predicate):
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline:
                if predicate(): return
                self.assertIsNone(kv260.poll(), kv260_output())
                time.sleep(.01)
            self.fail("timed out: " + repr(kv260_output()[-500:]))
        def read_until(needle):
            data = bytearray()
            deadline = time.monotonic() + 8
            while needle not in data and time.monotonic() < deadline:
                if select.select([master], [], [], .1)[0]: data.extend(os.read(master, 65536))
            self.assertIn(needle, data, repr(bytes(data[-500:])))
            return bytes(data)

        try:
            laptop_fd = link["laptop"].fileno()
            shell_pid, master = pty.fork()
            if shell_pid == 0:
                os.set_inheritable(link["laptop"].fileno(), True)
                env = dict(os.environ, TERM="xterm-256color", NO_COLOR="1", PS1="DEMO_SHELL> ",
                           PROMPT_COMMAND="", HISTFILE="/dev/null")
                os.execvpe("bash", ["bash", "--noprofile", "--norc", "-i"], env)
            read_until(b"DEMO_SHELL> ")
            original_flags = termios.tcgetattr(master)[3] & (termios.ICANON | termios.ECHO)
            link["laptop"].close()
            command = [str(self.test_cli), "--role", "laptop", "--test-fd", str(laptop_fd),
                       "--psk", str(key), "--receive", str(laptop_dir), "--timeout-ms", "10000"]
            os.write(master, (" ".join(shlex.quote(part) for part in command) + "\n").encode())
            read_until(b"\r\nlaptop> ")
            os.write(master, b"draft")
            read_until(b"laptop> draft")
            os.write(master, b"\x1a")
            read_until(b"DEMO_SHELL> ")
            self.assertEqual(termios.tcgetattr(master)[3] & (termios.ICANON | termios.ECHO), original_flags)
            os.write(master, b"fg\n")
            read_until(b"laptop> draft")
            os.write(master, b" message\n")
            wait_for(lambda: b"[CHAT] From laptop: draft message\n" in kv260_output())
            read_until(b"Chat delivered")
            os.write(master, b"\x04")
            read_until(b"DEMO_SHELL> ")
            self.assertEqual(kv260.wait(5), 0)
            os.write(master, b"exit\n")
            os.waitpid(shell_pid, 0)
            shell_pid = None
        finally:
            if master is not None:
                if shell_pid is not None:
                    try:
                        foreground = os.tcgetpgrp(master)
                        if foreground > 0 and foreground != os.getpgrp(): os.killpg(foreground, signal.SIGKILL)
                    except (OSError, ProcessLookupError): pass
                    try: os.kill(shell_pid, signal.SIGKILL)
                    except ProcessLookupError: pass
                    os.waitpid(shell_pid, 0)
                os.close(master)
            if kv260.poll() is None:
                kv260.terminate()
                kv260.wait(5)
            kv260.stdin.close()
            kv260_log.close()

    def test_psk_generation_and_permissions(self):
        first, second = self.root / "first.key", self.root / "second.key"
        def run(*args):
            return subprocess.run([str(self.cli), *map(str, args)], capture_output=True)
        self.assertEqual(run("--keygen", first).returncode, 0)
        self.assertEqual(run("--keygen", second).returncode, 0)
        self.assertEqual(len(first.read_bytes()), 32)
        self.assertEqual(first.stat().st_mode & 0o777, 0o600)
        self.assertNotEqual(first.read_bytes(), second.read_bytes())
        self.assertEqual(run("--keygen", first).returncode, 1)
        self.assertEqual(run("--check-key", first).returncode, 0)
        self.assertEqual(run("--check-key=" + str(first)).returncode, 0)
        restricted = self.root / "restricted.psk"
        result = subprocess.run([str(self.cli), "--keygen", str(restricted)], capture_output=True,
                                preexec_fn=lambda: os.umask(0o777))
        self.assertEqual(result.returncode, 1)
        self.assertFalse(restricted.exists())
        result = subprocess.run([str(self.cli), "--keygen", str(restricted)], capture_output=True,
                                preexec_fn=lambda: os.umask(0o200))
        self.assertEqual(result.returncode, 0)
        self.assertEqual(restricted.stat().st_mode & 0o777, 0o400)
        self.assertEqual(run("--check-key", restricted).returncode, 0)
        first.chmod(0o640)
        self.assertEqual(run("--check-key", first).returncode, 1)
        first.chmod(0o600)
        for size in (0, 31, 33):
            first.write_bytes(os.urandom(size))
            self.assertEqual(run("--check-key", first).returncode, 1)
        alias = self.root / "alias"
        alias.symlink_to(second)
        self.assertEqual(run("--check-key", alias).returncode, 1)
        self.assertEqual(run("--keygen", alias).returncode, 1)

    def test_handshake_both_roles_fresh_keys_and_fragmentation(self):
        psk, keys = os.urandom(32), []
        for role in (0, 1, 0):
            e = self.endpoint(role=role, key=psk)
            e.handshake(fragmented=True)
            box = [line for line in e.log().splitlines() if line[:1] in "╔║╚"]
            self.assertEqual(len(box), 4, e.log())
            self.assertEqual({len(line) for line in box}, {44})  # the same width on every terminal
            self.assertIn("DEMO", box[1])
            self.assertIn("ChaCha20-Poly1305", box[2])
            self.assertIn("[OK] Session established:", e.log())
            self.assertNotIn(e.psk.hex(), e.log())
            self.assertNotEqual(e.keys[0], e.keys[1])
            keys.append(tuple(e.keys))
            e.send(CHAT, "Xin chào bradah ☃".encode(), fragmented=True)
            self.assertEqual(e.frame(ACK)[1], b"\0")
            e.command("/msg hello laptop")
            kind, data, seq = e.frame(CHAT)
            self.assertEqual(data, b"hello laptop")
            e.send(ACK, b"\0")
            e.wait("Chat delivered")
            e.exit()
        self.assertEqual(len(set(keys)), 3)

    def test_handshake_modified_transcript_wrong_psk_and_timeout(self):
        for role in (0, 1):
            e = self.endpoint(role=role, timeout=200)
            e.handshake(corrupt=True)
            self.assertEqual(e.process.wait(3), 1, e.log())
            self.assertNotIn("Session established:", e.log())
        for role, stage in ((1, "finished"),):
            e = self.endpoint(role=role, timeout=200)
            e.handshake(corrupt=stage)
            self.assertEqual(e.process.wait(3), 1, e.log())
            self.assertNotIn("Session established:", e.log())
        e = self.endpoint(timeout=200)
        e.psk = os.urandom(32)  # Independent peer has the wrong PSK.
        client = hs(1, 1) + os.urandom(32)
        e.write(client)
        server = e.exact(72)
        e.write(hs(3, 1) + mac(e.psk, b"client", client + server[:40]))
        self.assertEqual(e.process.wait(3), 1, e.log())
        self.assertNotIn("Session established:", e.log())
        stalled = self.endpoint(timeout=200)
        stalled.write(b"SLH")
        self.assertEqual(stalled.process.wait(3), 1, stalled.log())
        early = self.endpoint(timeout=200)
        early.write(header(CHAT, 1, 0, 1) + b"x" + bytes(16))
        self.assertEqual(early.process.wait(3), 1)
        self.assertNotIn("From ", early.log())

    def test_old_handshake_is_rejected_before_aead(self):
        e = self.endpoint(timeout=200)
        e.write(b"SLH1" + bytes((1, 1, 0, 0)) + os.urandom(32))
        self.assertEqual(e.process.wait(3), 1, e.log())
        self.assertNotIn("Session established:", e.log())
        client = self.endpoint(role=1, timeout=200)
        client.exact(40)
        client.write(b"SLH1" + bytes((2, 0, 0, 0)) + os.urandom(64))
        self.assertEqual(client.process.wait(3), 1, client.log())
        self.assertNotIn("Session established:", client.log())

    def test_chat_length_boundary_and_single_byte_ack(self):
        e = self.endpoint()
        e.handshake()
        e.command("/msg " + "A" * 4095)
        _, data, _ = e.frame(CHAT)
        self.assertEqual(data, b"A" * 4095)
        e.send(ACK, b"\0")
        e.wait("Chat delivered")
        e.command("/msg " + "B" * 4096)
        e.wait("Chat requires 1..4095 bytes")
        e.command("/msg after boundary")
        self.assertEqual(e.frame(CHAT)[1], b"after boundary")
        e.send(ACK, b"\0")
        e.wait("Chat delivered", count=2)
        e.exit()

    def test_chat_utf8_byte_limit(self):
        e = self.endpoint()
        e.handshake()
        valid = "x" * 4092 + "ế"  # 4095 UTF-8 bytes.
        e.command("/msg " + valid)
        self.assertEqual(e.frame(CHAT)[1], valid.encode())
        e.send(ACK, b"\0")
        e.wait("Chat delivered")
        e.command("/msg " + "x" * 4093 + "ế")
        e.wait("Chat requires 1..4095 bytes")
        e.exit()

    def test_invalid_ack_is_fatal_without_false_delivery(self):
        for payload in (b"", b"\1", b"\2", b"\0\0"):
            with self.subTest(payload=payload):
                e = self.endpoint()
                e.handshake()
                e.command("/msg waiting")
                e.frame(CHAT)
                e.send(ACK, payload)
                self.assertEqual(e.process.wait(3), 1, e.log())
                self.assertNotIn("Chat delivered", e.log())

    def test_invalid_file_ack_cannot_report_file_delivered(self):
        for stage in ("offer", "chunk", "end"):
            with self.subTest(stage=stage):
                e = self.endpoint()
                e.handshake()
                source = self.root / (stage + ".dat")
                source.write_bytes(b"abc")
                e.command("/file " + str(source))
                e.frame(OFFER)
                if stage != "offer":
                    e.send(ACK, b"\0")
                    e.frame(CHUNK)
                if stage == "end":
                    e.send(ACK, b"\0")
                    e.frame(END)
                e.send(ACK, b"\2" if stage == "offer" else b"\1")
                self.assertEqual(e.process.wait(3), 1, e.log())
                self.assertNotIn("File delivered", e.log())

    def test_incoming_file_offer_is_refused_while_chat_ack_is_pending(self):
        e = self.endpoint()
        e.handshake()
        e.command("/msg waiting")
        e.frame(CHAT)
        e.send(OFFER, (3).to_bytes(8, "big") + b"other.txt")
        self.assertEqual(e.frame(ACK)[1], b"\1")
        self.assertFalse(list(e.receive.iterdir()))
        e.send(ACK, b"\0")
        e.wait("Chat delivered")
        e.exit()

    def test_heartbeat_is_not_echoed(self):
        e = self.endpoint()
        e.handshake()
        e.send(HEARTBEAT)
        self.assertFalse(select.select([e.sock], [], [], 0.2)[0])
        e.send(CHAT, b"alive")
        self.assertEqual(e.frame(ACK)[1], b"\0")
        e.exit()

    def test_cipher_tag_aad_sequence_and_replay_rejections(self):
        e = self.endpoint()
        e.handshake()
        wire = e.send(CHAT, b"once-only")
        e.frame(ACK)
        bad = []
        for offset in (16, len(wire) - 1, 15):
            changed = bytearray(wire)
            changed[offset] ^= 1
            bad.append(bytes(changed))
        changed = bytearray(wire)
        changed[1] = (OFFER << 1) | 1  # Well-formed AAD, invalid authentication.
        bad.append(bytes(changed))
        bad.extend((wire, e.make(CHAT, b"future", sequence=e.tx + 1)))
        for i, frame in enumerate(bad, 1):
            e.write(frame, fragmented=True)
            e.wait("REJECTED:", count=i)
        self.assertEqual(e.log().count("[AUTH] REJECTED:"), 4)
        self.assertIn("[REPLAY] REJECTED:", e.log())
        self.assertIn("[ORDER] REJECTED:", e.log())
        self.assertEqual(e.log().count("From laptop: once-only"), 1)
        self.assertNotIn("From laptop: future", e.log())
        e.send(CHAT, b"still-synchronized")
        e.frame(ACK)
        e.wait("From laptop: still-synchronized")
        e.exit()

    def test_verbose_trace_has_status_labels_and_no_keys(self):
        e = self.endpoint(verbose=True)
        e.handshake()
        e.send(CHAT, b"trace demo")
        e.frame(ACK)
        e.wait("[TRACE] tag=")
        log = e.log()
        for label in ("[TRACE] RX result=", "[TRACE] nonce=", "[TRACE] AAD=",
                      "[TRACE] ciphertext=", "[TRACE] tag="):
            self.assertIn(label, log)
        for key in (e.psk, *e.keys):
            self.assertNotIn(key.hex(), log)
        e.exit()

    def test_demo_commands_wait_for_authenticated_receipt(self):
        e = self.endpoint()
        e.handshake()
        for command in ("/tamper harmless", "/replay harmless"):
            e.command(command)
            kind, data, seq = e.frame(CHAT)
            e.send(ACK, b"\0")
            aad = e.exact(16)
            length = int.from_bytes(aad[2:4], "big")
            cipher = e.exact(length + 16)
            self.assertEqual(int.from_bytes(aad[4:16], "big"), seq)
            if command.startswith("/tamper"):
                with self.assertRaises(Exception):
                    ChaCha20Poly1305(e.keys[e.role]).decrypt(seq.to_bytes(12, "big"), cipher, aad)
            else:
                self.assertEqual(ChaCha20Poly1305(e.keys[e.role]).decrypt(
                    seq.to_bytes(12, "big"), cipher, aad), data)
        e.command("/msg next nonce")
        _, _, seq = e.frame(CHAT)
        self.assertEqual(seq, 2)
        e.send(ACK, b"\0")
        e.wait("Chat delivered", count=3)
        e.exit()

    def test_partial_stdin_utf8_controls_and_oversized_lines(self):
        e = self.endpoint()
        e.handshake()
        e.process.stdin.write(b"/msg par")
        e.process.stdin.flush()
        e.send(CHAT, b"while stdin is incomplete")
        e.frame(ACK)
        e.process.stdin.write(b"tial\n")
        e.process.stdin.flush()
        _, data, seq = e.frame(CHAT)
        self.assertEqual(data, b"partial")
        e.send(ACK, b"\0")
        e.wait("Chat delivered")
        e.process.stdin.write(b"\xff\n/msg nul\0x\n" + b"x" * 5000 + b"\n\r\n\n")
        e.process.stdin.flush()
        e.wait("Input line discarded", count=2)
        e.wait("Chat requires")
        e.command("/msg after discarded input")
        _, data, seq = e.frame(CHAT)
        self.assertEqual(data, b"after discarded input")
        e.send(ACK, b"\0")
        e.wait("Chat delivered", count=2)
        e.exit()

    def test_malformed_oversized_headers_and_partial_timeout(self):
        for index, value in ((0, ord("X")), (1, 0), (1, 7), (1, 2), (2, 0x10), (2, 0x80), (3, 0)):
            with self.subTest(index=index):
                e = self.endpoint(timeout=200)
                e.handshake()
                bad = bytearray(header(CHAT, 1, 0, 1))
                bad[index] = value
                e.write(bad)
                # Wrong direction is checked after a complete bounded frame.
                if index == 1 and value == 2:
                    e.write(bytes(17))
                self.assertEqual(e.process.wait(3), 1, e.log())
                self.assertNotIn("From ", e.log())
        e = self.endpoint(timeout=200)
        e.handshake()
        e.write(header(CHAT, 1, 0, 100) + b"partial")
        self.assertEqual(e.process.wait(3), 1, e.log())
        self.assertIn("timeout", e.log())

    def upload(self, e, name, data):
        e.send(OFFER, len(data).to_bytes(8, "big") + name.encode())
        e.frame(ACK)
        self.assertFalse((e.receive / name).exists())
        temporary = list(e.receive.glob(".demo-*"))
        self.assertEqual(len(temporary), 1)
        self.assertEqual(temporary[0].stat().st_mode & 0o777, 0o600)
        for offset in range(0, len(data), 4095):
            chunk = data[offset:offset + 4095]
            e.send(CHUNK, chunk)
            self.assertEqual(e.frame(ACK)[1], b"\0")
        self.assertFalse((e.receive / name).exists())
        e.send(END, len(data).to_bytes(8, "big"))
        self.assertEqual(e.frame(ACK)[1], b"\0")
        self.assertEqual((e.receive / name).read_bytes(), data)
        self.assertFalse(list(e.receive.glob(".demo-*")))

    def download(self, e, path, data):
        path.write_bytes(data)
        e.command(f"/file {path}")
        _, offer, _ = e.frame(OFFER)
        self.assertEqual(offer, len(data).to_bytes(8, "big") + path.name.encode())
        e.send(ACK, b"\0")
        got = bytearray()
        while len(got) < len(data):
            _, chunk, _ = e.frame(CHUNK)
            got.extend(chunk)
            e.send(ACK, b"\0")
        self.assertEqual(got, data)
        self.assertEqual(e.frame(END)[1], len(data).to_bytes(8, "big"))
        e.send(ACK, b"\0")
        e.wait(f"File delivered: {path.name}")

    def test_files_both_directions_empty_multichunk_and_one_mib(self):
        e = self.endpoint()
        e.handshake()
        for i, size in enumerate((0, 4095, 4096, 4099, LIMIT)):
            data = (bytes(range(256)) * ((size + 255) // 256))[:size]
            self.upload(e, f"in{i}.dat", data)
            self.download(e, self.root / f"out{i}.dat", data)
        self.assertIn("[FILE] Receiving in4.dat:", e.log())
        self.assertLessEqual(e.log().count("[FILE] Receiving in4.dat:"), 22)
        self.assertLessEqual(e.log().count("[FILE] Sent out4.dat:"), 22)
        e.exit()

    def test_compressed_file_transfer_and_extracted_contents(self):
        e = self.endpoint()
        e.handshake()
        files = {
            "readme.txt": "Gói nén thử nghiệm — UTF-8 ✓\n".encode(),
            "nested/dữ liệu.txt": "Tên tệp có dấu và khoảng trắng.\n".encode(),
            "nested/binary.dat": bytes(range(256)) * 257 + b"odd",
            "empty.dat": b"",
        }
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
            for name, data in files.items():
                info = tarfile.TarInfo(name)
                info.size = len(data)
                info.mode = 0o600
                archive.addfile(info, io.BytesIO(data))
        compressed = buffer.getvalue()
        self.upload(e, "bundle.tar.gz", compressed)
        received = e.receive / "bundle.tar.gz"
        self.assertEqual(hashlib.sha256(received.read_bytes()).digest(), hashlib.sha256(compressed).digest())
        extracted = self.root / "extracted"
        extracted.mkdir()
        with tarfile.open(received, "r:gz") as archive:
            self.assertEqual(set(archive.getnames()), set(files))
            for member in archive.getmembers():
                self.assertTrue(member.isfile())
                self.assertIn(member.name, files)  # Only our known synthetic names may be extracted.
                destination = extracted / member.name
                destination.parent.mkdir(parents=True, exist_ok=True)
                with archive.extractfile(member) as source:
                    destination.write_bytes(source.read())
        for name, data in files.items():
            self.assertEqual(hashlib.sha256((extracted / name).read_bytes()).digest(), hashlib.sha256(data).digest())
        # Return the exact accepted archive through the opposite direction.
        self.download(e, self.root / "returned.tar.gz", received.read_bytes())
        e.exit()

    def test_unsafe_names_duplicates_size_limits_and_offer_collision(self):
        e = self.endpoint()
        e.handshake()
        for name in (b"../escape", b"/absolute", b"a/b", b"a\\b", b".hidden", b"nul\0x", b"x" * 129,
                     "tiếng".encode()):
            # Names over the metadata length bound are malformed, covered separately.
            if len(name) > 128:
                continue
            e.send(OFFER, bytes(8) + name)
            self.assertEqual(e.frame(ACK)[1], b"\1")
        e.send(OFFER, (LIMIT + 1).to_bytes(8, "big") + b"oversize")
        self.assertEqual(e.frame(ACK)[1], b"\1")
        e.wait("Refused oversized file")
        (e.receive / "exists").write_bytes(b"original")
        e.send(OFFER, bytes(8) + b"exists")
        self.assertEqual(e.frame(ACK)[1], b"\1")
        self.assertEqual((e.receive / "exists").read_bytes(), b"original")
        (e.receive / "symlink").symlink_to(self.root / "outside")
        e.send(OFFER, bytes(8) + b"symlink")
        self.assertEqual(e.frame(ACK)[1], b"\1")
        source = self.root / "source"
        source.write_bytes(b"123")
        e.command(f"/file {source}")
        e.frame(OFFER)
        e.send(OFFER, bytes(8) + b"concurrent")
        self.assertEqual(e.frame(ACK)[1], b"\1")
        e.send(ACK, b"\1")
        e.wait("Peer refused file")
        e.send(CHAT, b"usable after refusal")
        e.frame(ACK)
        big = self.root / "big"
        with big.open("wb") as f:
            f.truncate(LIMIT + 1)
        e.command(f"/file {big}")
        e.wait(f"File too large: {LIMIT + 1} bytes exceeds the {LIMIT}-byte (1 MiB) limit.")
        e.exit()

    def test_incomplete_disconnect_bad_tag_replay_and_publish_collision(self):
        for fault in ("disconnect", "bad-tag", "replay", "short-end", "collision", "close", "signal"):
            with self.subTest(fault=fault):
                e = self.endpoint()
                e.handshake()
                e.send(OFFER, (8).to_bytes(8, "big") + b"unfinished")
                e.frame(ACK)
                chunk = e.send(CHUNK, b"1234")
                e.frame(ACK)
                if fault == "disconnect":
                    e.sock.close()
                elif fault == "close":
                    e.send(CLOSE)
                elif fault == "signal":
                    e.process.terminate()
                elif fault == "bad-tag":
                    bad = bytearray(e.make(CHUNK, b"5678"))
                    bad[-1] ^= 1
                    e.write(bad)
                elif fault == "replay":
                    e.write(chunk)
                elif fault == "short-end":
                    e.send(END, (8).to_bytes(8, "big"))
                else:
                    e.send(CHUNK, b"5678")
                    e.frame(ACK)
                    (e.receive / "unfinished").write_bytes(b"existing-racer")
                    e.send(END, (8).to_bytes(8, "big"))
                self.assertEqual(e.process.wait(5), 0 if fault in ("close", "signal") else 1, e.log())
                self.assertFalse(list(e.receive.glob(".demo-*")))
                if fault == "collision":
                    self.assertEqual((e.receive / "unfinished").read_bytes(), b"existing-racer")
                else:
                    self.assertFalse((e.receive / "unfinished").exists())
                self.assertNotIn("File received:", e.log())

    def test_file_progress_timeout_even_with_authenticated_heartbeats(self):
        e = self.endpoint(timeout=1000)
        e.handshake()
        e.send(OFFER, (4).to_bytes(8, "big") + b"stalled")
        e.frame(ACK)
        e.sock.settimeout(7)
        # frame() answers each HEARTBEAT for this test peer. An otherwise live peer
        # must not keep an incomplete file alive indefinitely.
        with self.assertRaises(EOFError):
            e.frame()
        self.assertEqual(e.process.wait(3), 1, e.log())
        self.assertIn("Session timeout", e.log())
        self.assertFalse(list(e.receive.iterdir()))

    def test_send_timeout_when_peer_stops_reading(self):
        e = self.endpoint(timeout=200, socket_buffer=512, executable=self.short_write_cli)
        e.handshake()
        e.command("/msg " + "A" * 4091)
        self.assertEqual(e.process.wait(4), 1, e.log())
        self.assertIn("Session timeout (send", e.log())

    def test_simultaneous_large_chats_with_small_socket_buffers(self):
        e = self.endpoint(timeout=1000, socket_buffer=512, executable=self.short_write_cli)
        directory = self.root / "laptop_received"
        directory.mkdir(mode=0o700)
        log = tempfile.TemporaryFile()
        self.addCleanup(log.close)
        p = subprocess.Popen([str(self.short_write_cli), "--role", "laptop", "--test-fd", str(e.sock.fileno()),
                              "--psk", str(e.key_file), "--receive", str(directory), "--timeout-ms", "1000"],
                             pass_fds=(e.sock.fileno(),), stdin=subprocess.PIPE, stdout=log, stderr=log)
        def cleanup():
            if p.poll() is None:
                p.terminate()
                p.wait(5)
            p.stdin.close()
        self.addCleanup(cleanup)
        e.sock.close()
        e.wait("Session established:")
        deadline = time.monotonic() + 5
        while b"Session established:" not in os.pread(log.fileno(), 100000, 0):
            self.assertLess(time.monotonic(), deadline)
            time.sleep(0.005)
        e.command("/msg " + "A" * 4091)
        p.stdin.write(b"/msg " + b"B" * 4091 + b"\n")
        p.stdin.flush()
        e.wait("Chat delivered", timeout=4)
        deadline = time.monotonic() + 4
        while b"Chat delivered" not in os.pread(log.fileno(), 100000, 0):
            self.assertIsNone(p.poll(), os.pread(log.fileno(), 100000, 0).decode(errors="replace"))
            self.assertLess(time.monotonic(), deadline)
            time.sleep(0.005)
        p.stdin.write(b"/quit\n")
        p.stdin.flush()
        self.assertEqual(p.wait(5), 0)
        self.assertEqual(e.process.wait(5), 0, e.log())

    def test_live_console_relays_two_real_clis_without_secrets(self):
        console = ROOT / "software/demo/console.py"
        events = self.root / "events.jsonl"
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        server_address = f"127.0.0.1:{port}"
        logs, processes = [], []
        def launch(command, pass_fds=()):
            log = tempfile.TemporaryFile()
            logs.append(log)
            process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=log, stderr=log, pass_fds=pass_fds)
            processes.append(process)
            return process, log
        def content(log):
            return os.pread(log.fileno(), 1000000, 0).decode(errors="replace")
        def wait_for(log, text, count=1):
            deadline = time.monotonic() + 7
            while time.monotonic() < deadline:
                if content(log).count(text) >= count:
                    return
                time.sleep(0.01)
            self.fail(content(log))
        def cleanup():
            for process in reversed(processes):
                if process.poll() is None:
                    process.terminate()
                    try: process.wait(4)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait(3)
                process.stdin.close()
            for log in logs: log.close()
        self.addCleanup(cleanup)
        server, server_log = launch([sys.executable, str(console), "serve", "--listen", server_address,
                                     "--save", str(events), "--explain"])
        wait_for(server_log, "Console listening")
        key = self.root / "console.key"
        key.write_bytes(os.urandom(32))
        key.chmod(0o600)
        link = self.link()
        received = {}
        def launch_role(role):
            received[role] = self.root / f"{role}-received"
            received[role].mkdir(mode=0o700)
            fd = link[role].fileno()
            started = launch([sys.executable, str(console), "run", "--name", role, "--server", server_address,
                              "--", str(self.test_cli), "--role", role, "--test-fd", str(fd), "--psk", str(key),
                              "--receive", str(received[role]), "--timeout-ms", "5000"], pass_fds=(fd,))
            link[role].close()
            return started
        kv260, kv260_log = launch_role("kv260")
        laptop, laptop_log = launch_role("laptop")
        wait_for(kv260_log, "Session established:")
        wait_for(laptop_log, "Session established:")
        laptop.stdin.write(b"/tamper private-demo-text\n")
        laptop.stdin.flush()
        wait_for(kv260_log, "[AUTH] REJECTED:")
        laptop.stdin.write(b"/replay second-private-demo-text\n")
        laptop.stdin.flush()
        wait_for(kv260_log, "[REPLAY] REJECTED:")
        for sender, log, name, target in ((laptop, laptop_log, "laptop.dat", "kv260"),
                                           (kv260, kv260_log, "kv260.dat", "laptop")):
            source = self.root / name
            source.write_bytes(os.urandom(9001))
            sender.stdin.write(f"/file {source}\n".encode())
            sender.stdin.flush()
            wait_for(log, f"File delivered: {name}")
            self.assertEqual((received[target] / name).read_bytes(), source.read_bytes())
        kv260.stdin.write(b"/msg reverse chat\n")
        kv260.stdin.flush()
        wait_for(laptop_log, "From kv260: reverse chat")
        wait_for(kv260_log, "Chat delivered")
        wait_for(server_log, "frame.auth_rejected")
        wait_for(server_log, "frame.sequence_rejected")
        wait_for(server_log, "file.published")
        collected = events.read_text()
        self.assertIn('"source": "kv260"', collected)
        self.assertIn('"source": "laptop"', collected)
        self.assertIn("[MODEL] Algorithm guide, NOT measured RTL states", content(server_log))
        self.assertNotIn("[CORE]", content(server_log))
        for secret in ("private-demo-text", "second-private-demo-text", "reverse chat", "laptop.dat", "kv260.dat",
                       key.read_bytes().hex()):
            self.assertNotIn(secret, collected)
        # The diagnostic server can stop without affecting the data session.
        server.terminate()
        server.wait(3)
        laptop.stdin.write(b"/msg after-console-stopped\n")
        laptop.stdin.flush()
        wait_for(kv260_log, "From laptop: after-console-stopped")
        wait_for(laptop_log, "Chat delivered", count=3)
        restarted_events = self.root / "events-restarted.jsonl"
        _, restarted_log = launch([sys.executable, str(console), "serve", "--listen", server_address,
                                    "--save", str(restarted_events)])
        wait_for(restarted_log, "Console listening")
        wait_for(kv260_log, "metadata forwarding resumed")
        wait_for(laptop_log, "metadata forwarding resumed")
        laptop.stdin.write(b"/msg after-console-restart\n")
        laptop.stdin.flush()
        wait_for(kv260_log, "From laptop: after-console-restart")
        wait_for(restarted_log, "chat.delivered")
        self.assertEqual(content(kv260_log).count("Session established:"), 1)
        self.assertEqual(content(laptop_log).count("Session established:"), 1)
        self.assertNotIn("\x1b[", restarted_events.read_text())
        laptop.stdin.write(b"/quit\n")
        laptop.stdin.flush()
        self.assertEqual(laptop.wait(7), 0, content(laptop_log))
        self.assertEqual(kv260.wait(7), 0, content(kv260_log))
        self.assertNotIn("runtime error", content(kv260_log) + content(laptop_log))

    def test_two_real_clis_bidirectional_chat_files_and_demos(self):
        # Endpoint's Python peer is replaced by a second real C process.
        e = self.endpoint(timeout=2000)
        laptop_dir = self.root / "laptop_received"
        laptop_dir.mkdir(mode=0o700)
        log = tempfile.TemporaryFile()
        self.addCleanup(log.close)
        p = subprocess.Popen([str(self.test_cli), "--role", "laptop", "--test-fd", str(e.sock.fileno()),
                              "--psk", str(e.key_file), "--receive", str(laptop_dir), "--timeout-ms", "2000"],
                             pass_fds=(e.sock.fileno(),), stdin=subprocess.PIPE, stdout=log, stderr=log)
        def cleanup():
            if p.poll() is None:
                p.terminate()
                p.wait(5)
            p.stdin.close()
        self.addCleanup(cleanup)
        e.sock.close()
        def laptop_command(text):
            p.stdin.write(text.encode() + b"\n")
            p.stdin.flush()
        def wait_laptop(text):
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                content = os.pread(log.fileno(), 1000000, 0).decode(errors="replace")
                if text in content:
                    return
                time.sleep(0.005)
            self.fail(content)
        e.wait("Session established:")
        wait_laptop("Session established:")
        e.command("/msg from KV260 role")
        wait_laptop("From kv260: from KV260 role")
        e.wait("Chat delivered")
        laptop_command("/msg from laptop role")
        e.wait("From laptop: from laptop role")
        wait_laptop("Chat delivered")
        e.command("/tamper test mutation")
        wait_laptop("REJECTED:")
        e.wait("[DEMO] tamper")
        laptop_command("/replay test replay")
        e.wait("REJECTED:")
        first, second = self.root / "from_kv.dat", self.root / "from_laptop.dat"
        first.write_bytes(os.urandom(9001))
        second.write_bytes(os.urandom(5003))
        e.command(f"/file {first}")
        e.wait("File delivered: from_kv.dat")
        self.assertEqual((laptop_dir / first.name).read_bytes(), first.read_bytes())
        laptop_command(f"/file {second}")
        wait_laptop("File delivered: from_laptop.dat")
        self.assertEqual((e.receive / second.name).read_bytes(), second.read_bytes())
        laptop_command("/quit")
        self.assertEqual(p.wait(5), 0)
        self.assertEqual(e.process.wait(5), 0, e.log())
