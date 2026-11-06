#!/usr/bin/env python3
"""Activity console for the demo. Python standard library only.

  console.py serve   listen on loopback and show events from both endpoints
  console.py run     start one endpoint and forward its event pipe to serve

Events are metadata only (names, lengths, counters, results). They never
carry keys, plaintext, ciphertext or file names, and they are a display,
not an authorization or audit source.
"""
import argparse
import datetime
import json
import os
import re
import selectors
import signal
import socket
import subprocess
import sys
import time
import uuid
from collections import deque
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from demo_status import colorize, colors_enabled, status_print  # noqa: E402  (colorize is used by tests)

print = status_print

DEFAULT_SERVER = "127.0.0.1:8765"
MAX_LINE = 2048          # longest accepted event line in bytes
MAX_QUEUE = 65536        # bytes a relay buffers while the console is slow
MAX_CLIENTS = 16
CLIENT_IDLE_SECONDS = 90
RETRY_SECONDS = 2        # relay reconnect interval
MAX_DROPPED = 2**64 - 1

EVENT = re.compile(r"[a-z][a-z0-9_.]{0,63}\Z")
LABEL = re.compile(r"[A-Za-z0-9_-]{1,24}\Z")
RUN_ID = re.compile(r"[0-9a-f]{8}\Z")
DEVICE_COLORS = {"laptop": "1;36", "kv260": "1;35"}


def endpoint(value):
    """argparse type: a loopback HOST:PORT. Remote boards use an SSH tunnel."""
    host, separator, port = value.rpartition(":")
    if separator != ":" or host not in ("127.0.0.1", "localhost") or not port.isdecimal() or not 1 <= int(port) <= 65535:
        raise argparse.ArgumentTypeError("use 127.0.0.1:PORT; remote access uses an SSH tunnel")
    return "127.0.0.1", int(port)


def safe_text(value):
    return "".join(c if 32 <= ord(c) < 127 else "?" for c in value)


def validate(record, require_source=True):
    """Returns a clean copy of an event record, or raises ValueError."""
    if not isinstance(record, dict) or not isinstance(record.get("event"), str) or not EVENT.fullmatch(record["event"]):
        raise ValueError("invalid event")
    if not isinstance(record.get("detail"), str) or len(record["detail"]) > 640:
        raise ValueError("invalid detail")
    for key in ("mono_ms", "dropped"):
        if type(record.get(key)) is not int or not 0 <= record[key] < 2**64:
            raise ValueError("invalid counter")
    clean = {key: record[key] for key in ("event", "detail", "mono_ms", "dropped")}
    clean["detail"] = safe_text(clean["detail"])
    if require_source:
        if not isinstance(record.get("source"), str) or not LABEL.fullmatch(record["source"]):
            raise ValueError("invalid source")
        if not isinstance(record.get("run"), str) or not RUN_ID.fullmatch(record["run"]):
            raise ValueError("invalid run")
        clean.update(source=record["source"], run=record["run"])
    return clean


# --- What the console shows -------------------------------------------------

PROBLEM_WORDS = ("reject", "failed", "error", "timeout")


def problem_event(event):
    return any(word in event for word in PROBLEM_WORDS)


def is_problem(record):
    return bool(record["dropped"]) or problem_event(record["event"])


def routine_heartbeat(record):
    """A successful HEARTBEAT (type 32) record, hidden unless --heartbeats."""
    detail = record["detail"]
    text = record["event"] + " " + detail
    return (not record["dropped"] and bool(re.search(r"(?:^| )type=32(?: |$)", detail)) and
            not any(word in text for word in ("reject", "fail", "error", "timeout", "result=-", "soft_reset")))


def device_label(source, stream):
    label = f"<{source}>"
    color = DEVICE_COLORS.get(source, "2")
    return f"\033[{color}m{label}\033[0m" if colors_enabled(stream) else label


def display(record):
    event = record["event"]
    tag = {"handshake": "HS", "core": "CORE", "aead": "AEAD", "frame": "FRAME",
           "file": "FILE", "demo": "DEMO", "link": "LINK"}.get(event.split(".", 1)[0], "INFO")
    if problem_event(event):
        tag = "REJECT" if "reject" in event else "ERROR"
    device = device_label(record["source"], sys.stdout)
    print(f"[{tag}] {device} {event}: {record['detail']}", flush=True)
    if record["dropped"]:
        print(f"[WARN] {device}: {record['dropped']} events dropped by the endpoint", flush=True)


MODEL_GUIDE = (
    "[MODEL] Algorithm guide, NOT measured RTL states:",
    "[MODEL] 1. ChaCha20 counter 0 -> Poly1305 one-time key; clamp r. Values are not logged.",
    "[MODEL] 2. ChaCha20 counters 1..N -> keystream XOR; 20 rounds per block (10 column/diagonal pairs).",
    "[MODEL] 3. Poly1305 authenticates pad16(AAD), pad16(ciphertext), LE64 byte lengths -> 16-byte tag.",
    "[MODEL] 4. Decrypt: verify tag and next frame sequence before delivering plaintext.",
)
ROUTINE_GROUPS = ("aead", "frame", "link", "core")
BULK_TYPE = re.compile(r"(?:^| )type=(?:4|8)(?: |$)")  # CHUNK or ACK
BULK_SHOWN = 10  # about one CHUNK and its ACK in full; the rest of a transfer is summarized
TRANSFER_START = re.compile(r"phase=(?:Offering|Receiving) bytes=0 ")
TRANSFER_END = ("file.complete", "file.published", "file.refused", "session.end", "session.failed",
                "link.disconnected", "handshake.failed")


class View:
    """Chooses what reaches the screen. The --save log always keeps every record.

    The [MODEL] guide prints once per endpoint run. During a file transfer
    only the first CHUNK/ACK events are shown in full; the rest are counted
    and summarized when the transfer ends. Problems are never hidden.
    """

    def __init__(self, explain=False):
        self.explain = explain
        self.guided = set()
        self.transfers = {}  # (source, run) -> [events shown in full, events hidden]

    def show(self, record):
        key = (record["source"], record["run"])
        event, detail = record["event"], record["detail"]
        if event == "file.progress" and TRANSFER_START.search(detail):
            self.finish(record, key)
            self.transfers[key] = [0, 0]
        elif event in TRANSFER_END:
            self.finish(record, key)
        elif self.routine_transfer_event(record, key):
            counts = self.transfers[key]
            if counts[0] >= BULK_SHOWN:
                counts[1] += 1
                return
            counts[0] += 1
        display(record)
        if self.explain and event == "aead.begin" and key not in self.guided:
            self.guided.add(key)
            for line in MODEL_GUIDE:
                print(line, flush=True)

    def routine_transfer_event(self, record, key):
        return (key in self.transfers and not is_problem(record) and
                record["event"].split(".", 1)[0] in ROUTINE_GROUPS and bool(BULK_TYPE.search(record["detail"])))

    def finish(self, record, key):
        counts = self.transfers.pop(key, None)
        if counts and counts[1]:
            device = device_label(record["source"], sys.stdout)
            print(f"[FILE] {device} {counts[1]} routine CHUNK and ACK events hidden "
                  "(AEAD, FRAME, LINK, CORE). Progress lines still show every 5%.", flush=True)


# --- serve ------------------------------------------------------------------

def open_log(path):
    """A new private JSONL file; an existing path or a symlink is refused."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    return os.fdopen(fd, "w", encoding="utf-8")


class Server:
    """Accepts relays on loopback and shows their records."""

    def __init__(self, address, save, explain, heartbeats):
        self.address = address
        self.heartbeats = heartbeats
        self.view = View(explain)
        self.selector = selectors.DefaultSelector()
        self.listener = socket.socket()
        self.clients = {}  # socket -> [unparsed bytes, last activity]
        self.output = None
        self.save = save

    def start(self):
        self.listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.listener.bind(self.address)
        self.listener.listen(MAX_CLIENTS)
        self.listener.setblocking(False)
        if self.save:
            self.output = open_log(self.save)
        self.selector.register(self.listener, selectors.EVENT_READ)
        print("╔══════════════════════════════════════════╗\n"
              "║                   DEMO                   ║\n"
              "║            ChaCha20-Poly1305             ║\n"
              "╚══════════════════════════════════════════╝", flush=True)
        print(f"[OK] Console listening on {self.address[0]}:{self.address[1]}", flush=True)
        print("[INFO] CORE = UIO observations. MODEL = algorithm explanation, not internal FPGA probes.", flush=True)
        print("[INFO] No keys, plaintext, filenames or ciphertext are sent by the event channel.", flush=True)

    def accept(self):
        connection, _ = self.listener.accept()
        if len(self.clients) >= MAX_CLIENTS:
            connection.close()
            return
        connection.setblocking(False)
        self.clients[connection] = [bytearray(), time.monotonic()]
        self.selector.register(connection, selectors.EVENT_READ)

    def drop(self, client):
        self.selector.unregister(client)
        self.clients.pop(client)
        client.close()

    def handle(self, record):
        record["received_utc"] = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds")
        if self.heartbeats or not routine_heartbeat(record):
            self.view.show(record)
        if self.output:
            self.output.write(json.dumps(record, ensure_ascii=True) + "\n")
            self.output.flush()

    def receive(self, client):
        """Reads from one relay. A bad or oversized record disconnects it."""
        buffer = self.clients[client][0]
        try:
            block = client.recv(4096)
            if not block:
                raise EOFError
            buffer.extend(block)
            self.clients[client][1] = time.monotonic()
            while b"\n" in buffer:
                raw, _, rest = buffer.partition(b"\n")
                buffer[:] = rest
                if len(raw) > MAX_LINE:
                    raise ValueError("event too large")
                self.handle(validate(json.loads(raw)))
            if len(buffer) > MAX_LINE:
                raise ValueError("event too large")
        except (OSError, EOFError, ValueError, UnicodeError, RecursionError):
            self.drop(client)

    def run(self):
        while True:
            for key, _ in self.selector.select(1):
                if key.fileobj is self.listener:
                    self.accept()
                else:
                    self.receive(key.fileobj)
            for client, (_, active) in list(self.clients.items()):
                if time.monotonic() - active > CLIENT_IDLE_SECONDS:
                    self.drop(client)

    def close(self):
        for client in self.clients:
            client.close()
        self.listener.close()
        self.selector.close()
        if self.output:
            self.output.close()


def serve(address, save=None, explain=False, heartbeats=False):
    server = Server(address, save, explain, heartbeats)
    try:
        server.start()
        server.run()
    except KeyboardInterrupt:
        print("\n[INFO] Console stopped.", flush=True)
        return 0
    finally:
        server.close()


# --- run (relay) ------------------------------------------------------------

class Relay:
    """Runs one endpoint and forwards its event pipe to the console.

    The endpoint keeps the terminal; only the dedicated pipe is read here.
    The console may be absent or restart: records are dropped meanwhile and
    the loss count travels with the next record that gets through.
    """

    def __init__(self, source, address):
        self.source = source
        self.address = address
        self.run_id = uuid.uuid4().hex[:8]
        self.connection = None
        self.retry_at = time.monotonic() + RETRY_SECONDS
        # Each queued record carries (packet, bytes already sent, losses it
        # reports). If the connection breaks mid-record, those losses survive.
        self.pending = deque()
        self.pending_bytes = 0
        self.dropped = 0
        self.buffer = bytearray()
        self.child = None

    def notice(self, message):
        """Prints a relay message without corrupting the endpoint's prompt line."""
        if self.child is None or self.child.poll() is not None or not sys.stderr.isatty():
            print(message, file=sys.stderr, flush=True)
            return
        if os.environ.get("TERM", "dumb") == "dumb":
            try:
                width = os.get_terminal_size(sys.stderr.fileno()).columns
            except OSError:
                width = 80
            if width < 10:
                width = 80
            clear = "\r" + " " * max(1, width - 1) + "\r"
        else:
            clear = "\r\033[2K"
        print(clear + message, file=sys.stderr, flush=True)
        # Ask the endpoint to redraw its prompt; harmless for other programs.
        try:
            os.kill(self.child.pid, signal.SIGWINCH)
        except OSError:
            pass

    def connect(self, timeout):
        connection = None
        try:
            connection = socket.create_connection(self.address, timeout=timeout)
            connection.setblocking(False)
        except OSError:
            if connection:
                connection.close()
            return False
        self.connection = connection
        return True

    def reconnect_if_due(self):
        if self.connection is None and time.monotonic() >= self.retry_at:
            self.retry_at = time.monotonic() + RETRY_SECONDS
            if self.connect(0.1):
                self.notice("[INFO] Console connected; metadata forwarding resumed.")

    def disconnect(self):
        self.connection.close()
        self.connection = None
        self.dropped = min(MAX_DROPPED, self.dropped + sum(item[2] for item in self.pending))
        self.pending.clear()
        self.pending_bytes = 0
        self.retry_at = time.monotonic() + RETRY_SECONDS
        self.notice("[WARN] Console disconnected; endpoint continues.")

    def send_one(self):
        """Sends from the oldest queued record. Raises BlockingIOError when full."""
        packet, offset, losses = self.pending[0]
        count = self.connection.send(packet[offset:])
        if count == 0:
            raise ConnectionError("console disconnected")
        self.pending_bytes -= count
        offset += count
        if offset == len(packet):
            self.pending.popleft()
        else:
            self.pending[0] = (packet, offset, losses)

    def send_pending(self):
        # Send everything the socket accepts now. One record per loop would
        # cap the relay near 20 events/s (the select timeout) and lag the console.
        while self.connection and self.pending:
            try:
                self.send_one()
            except BlockingIOError:
                return
            except OSError:
                self.disconnect()

    def queue(self, raw):
        if len(raw) > MAX_LINE:
            self.dropped += 1
            return
        try:
            record = validate(json.loads(raw), require_source=False)
        except (ValueError, UnicodeError, RecursionError):
            self.dropped += 1
            return
        record.update(source=self.source, run=self.run_id)
        record["dropped"] = min(MAX_DROPPED, record["dropped"] + self.dropped)
        packet = (json.dumps(record, ensure_ascii=True) + "\n").encode()
        if self.connection and self.pending_bytes + len(packet) <= MAX_QUEUE:
            self.pending.append((packet, 0, 1 + record["dropped"]))
            self.pending_bytes += len(packet)
            self.dropped = 0
        else:
            self.dropped = min(MAX_DROPPED, record["dropped"] + 1)

    def read_events(self, read_fd):
        """Returns False once the endpoint has closed its end of the pipe."""
        try:
            block = os.read(read_fd, 4096)
        except BlockingIOError:
            return True
        if not block:
            return False
        self.buffer.extend(block)
        while b"\n" in self.buffer:
            raw, _, rest = self.buffer.partition(b"\n")
            self.buffer[:] = rest
            self.queue(raw)
        if len(self.buffer) > MAX_LINE:
            # The endpoint writes lines of at most 1024 bytes; a bad writer
            # must not grow this buffer without limit.
            self.buffer.clear()
            self.dropped += 1
        return True

    def final_flush(self):
        """A short bounded flush for the last records; never waits on the console."""
        deadline = time.monotonic() + 0.2
        while self.connection and self.pending and time.monotonic() < deadline:
            try:
                self.send_one()
            except BlockingIOError:
                time.sleep(0.01)
            except OSError:
                break
        remaining = min(MAX_DROPPED, self.dropped + sum(item[2] for item in self.pending))
        if remaining:
            print(f"[WARN] {remaining} diagnostic events could not be reported before exit.",
                  file=sys.stderr, flush=True)

    def run(self, command):
        read_fd, write_fd = os.pipe2(os.O_CLOEXEC)
        os.set_blocking(read_fd, False)
        os.set_blocking(write_fd, False)
        env = os.environ.copy()
        env["DEMO_EVENT_FD"] = str(write_fd)
        selector = selectors.DefaultSelector()

        def stop(_signum, _frame):
            raise KeyboardInterrupt
        previous_term = signal.signal(signal.SIGTERM, stop)
        try:
            if not self.connect(0.5):
                print("[WARN] Console unavailable; endpoint continues without remote monitoring.",
                      file=sys.stderr, flush=True)
            # Transparent wrapper: the endpoint inherits what this relay
            # inherited, plus the event pipe. Python's own descriptors are
            # non-inheritable (PEP 446), so nothing else leaks.
            os.set_inheritable(write_fd, True)
            self.child = subprocess.Popen(command, env=env, close_fds=False)
            os.close(write_fd)
            write_fd = -1
            selector.register(read_fd, selectors.EVENT_READ)
            pipe_open = True
            while pipe_open or self.child.poll() is None:
                self.reconnect_if_due()
                self.send_pending()
                for _ in selector.select(0.05):
                    if not self.read_events(read_fd):
                        selector.unregister(read_fd)
                        pipe_open = False
            self.final_flush()
            code = self.child.returncode
            return code if code >= 0 else 128 - code
        except KeyboardInterrupt:
            return 130
        finally:
            signal.signal(signal.SIGTERM, previous_term)
            if self.child and self.child.poll() is None:
                self.child.terminate()
                try:
                    self.child.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    self.child.kill()
                    print("[WARN] Endpoint did not exit promptly; inspect its state before restarting.",
                          file=sys.stderr)
            if self.connection:
                self.connection.close()
            selector.close()
            os.close(read_fd)
            if write_fd >= 0:
                os.close(write_fd)


def relay(command, source, address):
    if not LABEL.fullmatch(source):
        raise ValueError("source must contain 1..24 letters, digits, dash or underscore")
    return Relay(source, address).run(command)


# --- Command line -----------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="action", required=True)
    server = commands.add_parser("serve", help="run the console server")
    server.add_argument("--listen", type=endpoint, default=endpoint(DEFAULT_SERVER))
    server.add_argument("--save", help="create a new private JSONL log (never overwrite)")
    server.add_argument("--explain", action="store_true", help="include a clearly labeled algorithm guide")
    server.add_argument("--heartbeats", action="store_true", help="also display routine HEARTBEAT records")
    run = commands.add_parser("run", help="run one endpoint and relay its event pipe")
    run.add_argument("--name", required=True)
    run.add_argument("--server", type=endpoint, default=endpoint(DEFAULT_SERVER))
    run.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    try:
        if args.action == "serve":
            return serve(args.listen, args.save, args.explain, args.heartbeats)
        command = args.command[1:] if args.command[:1] == ["--"] else args.command
        if not command:
            parser.error("run requires -- COMMAND ...")
        return relay(command, args.name, args.server)
    except (OSError, ValueError) as error:
        print(f"[ERROR] {safe_text(str(error))}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
