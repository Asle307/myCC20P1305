# DEMO tests and hardware status

This page records what has been tested for the [operator guide](README.md).

## Tests

The tests need the [fixture environment](../../script/requirements.txt) and the
full OpenSSL and BlueZ development packages:

```sh
.venv/bin/python -m unittest discover -s software/tests -v
```

C code is built with `-Wall -Wextra -Werror` plus AddressSanitizer and
UBSan. The suite covers:

- the wire format against Python `cryptography` vectors, and a separate Python
  peer against each C role;
- two real CLI processes connected by a socket pair (a test-only build option,
  `--test-fd`, that the production build rejects), including the prompt, line
  editing, history, job control and terminal restore on a pseudo-terminal, and a
  pseudo-terminal check of 230400 8N1 and exclusive access;
- handshake and record faults, replay and ordering, fragmented input;
- files of 0 bytes, several chunk sizes and exactly 1 MiB in both directions,
  unsafe, existing and symlink destinations, oversize, simultaneous offers,
  disconnects and progress timeouts;
- the UIO model (a bad tag leaves output unchanged, and trace callbacks add no
  extra STATUS reads), the console and its event relay (bursts, reconnects,
  no secrets in events), and `demo.sh` with a fake `ssh`, `sudo`
  and `bluetoothctl`.

These are software and model results. They are not FPGA or radio acceptance.

## Hardware status

Observed on the lab KV260 on 2026-11-02 over the HC-05 at 230400 baud. These
runs used the earlier v1 wire format, so they do not establish v2 acceptance.
The board must be rebuilt for the 1 MiB limit.

With the PL clock at 100 MHz (read back as 99999999 Hz) and the bitstream with
SHA-256 `0d70db01...b0716`:

- RFC encrypt, decrypt and bad-tag checks passed.
- ASCII chat and `/tamper` and `/replay` rejection passed in both directions.
- 629-byte and 9232-byte archives went from laptop to KV260 and back with
  matching SHA-256, and a zero-byte file passed both ways.
- A 128 KiB file arrived with a matching SHA-256.
- The board refused a file name that already existed.

With the PL clock at 200 MHz (read back as 199999998 Hz):

- RFC encrypt, decrypt and bad-tag checks passed.
- `/status` reported `FPGA UIO` on the KV260 and `OpenSSL` on the laptop.
- Chat passed in both directions, `/tamper` and `/replay` were rejected, and the
  session stayed usable.
- A 629-byte archive went from laptop to KV260 and back with matching SHA-256.
- Files of 1 MiB and 10 MiB (above the current limit) went from laptop to KV260
  with matching SHA-256.
- A transfer interrupted at about 200 KiB left neither the destination nor a
  temporary file after the progress timeout, and a fresh session worked after a
  restart.
- Event relays on both ends and the SSH trace tunnel connected.

Not recorded on the real link: multibyte UTF-8 chat, idle disconnect, and a
wrong-PSK failure.

Not yet measured: how the console behaves during a file transfer on the real
link. On sockets it keeps up with no lag, but the board adds `[CORE]` events.
