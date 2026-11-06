# DEMO: HC-05 chat and file transfer

DEMO is a small chat and file-transfer program for a KV260 and a Linux laptop,
linked over a Bluetooth HC-05 module. The KV260 side encrypts and decrypts
every message with the FPGA ChaCha20-Poly1305 core through UIO. The laptop side
uses OpenSSL for the same algorithm. It calls libcrypto only and does not use
TLS.

```text
laptop --RFCOMM/SPP-- HC-05 --UART 230400 8N1-- CP2102 -- KV260 --UIO-- FPGA core
```

Both sides share a 32-byte pre-shared key (PSK). They authenticate each other
with a four-message handshake, then exchange encrypted records. The byte-level
format is in the [protocol specification](../../docs/interfaces/demo.md).

More pages: [setup and manual run](SETUP.md) and
[tests and hardware status](TESTING.md).

Things to know first:

- There is no reconnect, retransmit or resume. After a fatal error, restart
  both ends.
- Build and deploy both endpoints from the same source. The handshake rejects
  older versions, and the file size limit (1 MiB) is part of the protocol.
- Bluetooth, UART and acknowledgements set the transfer speed, not the FPGA
  core. Do not use this program to measure core performance.

## Requirements

- Laptop: Linux, BlueZ, OpenSSL 1.1.1 or newer, a C99 compiler, `pkg-config`.
- KV260: Linux with the AXI4-Lite design loaded, a CP2102 USB-UART adapter wired
  to the HC-05, a C compiler and the OpenSSL development files.
- Python 3.7+ on both machines (standard library only).
- On NixOS, `demo.sh build` enters a `nix develop` shell by itself when the
  OpenSSL or BlueZ headers are missing.
- Debian or Ubuntu laptop packages:
  `sudo apt-get install build-essential pkg-config libssl-dev libbluetooth-dev bluez`

## Run it on real hardware

Everything goes through one script, `software/demo/demo.sh`, run on the
laptop from the repository root. `demo.sh help` lists every command.

- Setup commands (`build`, `deploy`, ...) run one at a time, only when you
  call them.
- The demo commands (`console`, `board`, `laptop`) never copy keys or pair.
  `board` also deploys the source and loads the bitstream and PL clock on
  every run (see below), so code changes need no extra step.

The board is `debian@192.168.200.6`, or `debian@192.168.2.132` if the first
does not answer on SSH port 22. Set `DEMO_HOST=user@address` to choose. SSH
asks for the password once; the connection stays open for 10 idle minutes.

### Once

```sh
software/demo/demo.sh setup
```

`setup` runs every step in order and skips what is already done. After a
code change you need no command: `laptop` rebuilds its program when the source
is newer, and `board` deploys by itself. `setup` does:

1. build the laptop program;
2. create the laptop key, only if there is none;
3. pair the HC-05, only if it is not paired;
4. copy the source to `~/Asle/demo` on the board;
5. copy the key to the board, only if it has none (a different key there
   stops setup; keys are never replaced);
6. load the CP2102 driver on the board (sudo), only if its port is missing.

Each step also exists alone: `build`, `keygen`, `pair`, `deploy`, `copy-key`,
`cp210x`. To load a bitstream or set the clock by hand (sudo):

```sh
software/demo/demo.sh bitstream my.bit
software/demo/demo.sh clock 200000000
```

### The demo: three kitty splits

Split the window yourself and run one mode in each split:

```sh
software/demo/demo.sh console    # trace console; start it first
software/demo/demo.sh board      # board checks, then the board endpoint
software/demo/demo.sh laptop     # laptop checks, then waits for the board
```

`board` first copies the current source to the board and puts the laptop key
there if the board has none (a different key stops it; keys are never
replaced). Then it loads the bitstream and sets the PL clock to 200 MHz in one `sudo` call, so sudo may
ask for the password. The bitstream is
`vivado/kv260/kv260.runs/impl_1/SOC_top_wrapper.bit`, copied to the board only
when it changed; set `DEMO_BIT` or `DEMO_CLOCK` to change either. Next it
checks that FPGA Manager is `operating`, that the UIO device at `0xa0000000` and the CP2102
port are there, and prints the PL clock. Then it builds on the board and runs
the three RFC tests (encrypt, decrypt, bad tag). Any failure stops it with
the command that fixes it. `laptop` checks its program, key and HC-05 pairing.

Files the laptop sends land in `~/Asle/demo` on the board, next to the
helpers. The board builds its programs into `~/Asle/demo/src`.

Start `board` and `laptop` in any order. Each waits for the other, and the
laptop connects as soon as the board endpoint is up. Both print
`[OK] Session established` when the handshake is done. Ctrl-C in a split
stops that side. Restart both after an error.

See [setup](SETUP.md) for the board checks, pairing and running the program
by hand.

## Chat and file commands

| Command | Action |
|---|---|
| `hello` or `/msg hello` | send one chat line and wait for the receipt |
| `/file /absolute/path/example.dat` | send a file of 0 to 1 MiB |
| `/status` | show backend (`FPGA UIO` or `OpenSSL`), sequence numbers, file state |
| `/tamper harmless text` | send once, then send a copy with a flipped ciphertext bit |
| `/replay harmless text` | send once, then replay the same encrypted frame |
| `/clear` | clear the terminal screen |
| `/help` | list commands |
| `/quit` | close the session cleanly |

Chat is UTF-8, up to 4095 bytes, and is rejected, not cut, above that. `/file`
takes the rest of the line as a literal path (spaces allowed, no shell
expansion). The file name must be 1 to 128 ASCII letters, digits, dots, dashes
or underscores, with no leading dot. Only one file transfer or pending chat is
active at a time. Wait for the receipt before the next command.

The prompt is `laptop> ` or `kv260> `. Incoming messages appear above the line
you are typing. Left and Right move the cursor; Up and Down browse the last 32
nonempty lines and restore an unfinished line when you return to it. History is
kept in memory for the current session only. Backspace and Delete remove a
UTF-8 character, Home/End or Ctrl-A/Ctrl-E move to the start/end, Ctrl-U clears
the line, and Ctrl-D on an empty line closes the session.

To show the security checks, run `/tamper` and `/replay` while no file is
active. The sender only prints `[DEMO]`, so watch the other endpoint: a changed
ciphertext prints `[AUTH] REJECTED` there, and a valid old frame prints
`[REPLAY] REJECTED`. Send a normal chat afterwards to show the session still
works. On the KV260 a bad tag soft-resets that one core operation, and the
session continues without releasing any plaintext.

## Sending files

- The maximum size is 1 MiB (1,048,576 bytes). The sender refuses a larger file
  with `File too large: N bytes exceeds the 1048576-byte (1 MiB) limit.` A
  receiver refuses an offer above the limit with `Refused oversized file`.
- At 230400 baud the raw limit is about 23 KB/s, so 1 MiB takes at least 45
  seconds, and acknowledgements add more. For a live demo use a file of about
  100 to 250 KiB, and give it a short path, because a long path is clipped in
  the prompt.
- The receive directory must exist, belong to you, and not be writable by group
  or others. Existing destination names are refused, never overwritten.
- Data goes to a hidden mode-0600 temporary file first, and the final name
  appears only after the authenticated total matches. Errors, disconnects,
  Ctrl-C and `SIGTERM` remove the temporary file. A kill or power loss can leave
  a hidden `.demo-*` file. Stop all clients, then delete it.
- Authenticated heartbeats detect a dead link within 30 seconds, which is also
  the deadline for file progress and chat receipts.

## Reading the log

Status lines look like `(14:03:25)[OK] ...`. The time is blue and the tags are
colored when the terminal supports it. `NO_COLOR`, `TERM=dumb` and redirected
output give plain text. To force color when `NO_COLOR` is set, start with
`env -u NO_COLOR`.

| Tag | Meaning |
|---|---|
| `[OK]`, `[RESULT]` | success |
| `[INFO]`, `[STATUS]`, `[LINK]`, `[FRAME]` | setup and link status |
| `[CHAT]`, `[FILE]` | peer text and file progress |
| `[HS]` | handshake |
| `[AEAD]`, `[CORE]` | cipher operation and FPGA call phases |
| `[AUTH]`, `[REPLAY]`, `[ORDER]` | bad tag, old sequence, future sequence |
| `[REJECT]` | a file refusal |
| `[WAIT]`, `[WARN]`, `[ERROR]` | busy, warning, error |
| `[DEMO]`, `[MODEL]` | demo action, algorithm explanation |
| `[BUILD]`, `[CLEANUP]`, `[HELP]` | launcher steps and usage text |
| `[TRACE]` | only with verbose mode |

The trace console shows metadata from both ends, for example:

```text
(14:03:25)[HS] <kv260> handshake.peer_authenticated: initiator transcript MAC accepted
(14:03:25)[AEAD] <kv260> aead.begin: mode=decrypt backend=FPGA_UIO seq=...07 type=1 aad_bytes=16 payload_bytes=5
(14:03:25)[CORE] <kv260> core.phase: seq=...07 type=1 phase=start_issued ... observation=UIO
(14:03:25)[FRAME] <kv260> frame.accepted: seq=...07 expected=...07 type=1 bytes=5 result=0
```

- A `[CORE]` phase is what the host software saw while using the UIO interface,
  not an internal core state. The interface exposes no round, accumulator or
  cycle counter, so none is shown. `*_queued` means the last word of a section
  was submitted, not that the pipeline finished it.
- `[MODEL]` lines explain the algorithm (ChaCha20 block 0 makes the Poly1305
  key, later blocks make the keystream, Poly1305 covers AAD and ciphertext).
  They are explanations, not measurements. Each endpoint prints them once.
- During a file transfer the console shows the first CHUNK and ACK in full,
  then hides the routine events and prints one line with the hidden count.
  Progress lines (every 5%) stay visible, and errors are never hidden.
- Elapsed times include polling, MMIO and scheduling. They are not core cycles.
- The laptop backend is `OpenSSL`, so `[CORE]` lines come only from the KV260.

Monitoring sends only event names, lengths, counters and results. It never
sends keys, plaintext, file names or file contents. A full pipe or a stopped
console drops events and never slows the data path. The console listens on
loopback only. Treat it as a display, not as an audit log. To save events to a
file, see [Save the console events](SETUP.md#save-the-console-events).

## Troubleshooting

| Symptom | What to check |
|---|---|
| `Invalid PSK file` | exactly 32 raw bytes, same key on both ends, right owner, mode 0600 or 0400, no symlink |
| `Receive directory` error | exists, owned by you, not group/world writable, last component not a symlink |
| UART missing after reboot | `cp210x` and `usbserial` modules, USB enumeration, cable |
| `Device or resource busy` | another program holds the serial port or the UIO lock |
| RFCOMM refused or no route | HC-05 power, pairing, MAC, channel, range, another connection |
| Handshake timeout | start the KV260 first; HC-05 baud and wiring; longer `--timeout-ms` |
| Handshake authentication fails | same PSK and same source version on both ends; restart both |
| UIO mapping fails | device index, base address, permissions, matching AXI4-Lite design |
| File refused | transfer already active, unsafe name, over 1 MiB, or name already exists |
| Invalid frame or auth errors | line noise, version mismatch, or a deliberate demo action; an active file transfer aborts |
| Publish or IO error | free space, permissions, hard-link support; the temporary file is deleted |
