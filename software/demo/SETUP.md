# DEMO setup and manual run

This page covers what sits behind the [operator guide](README.md): building,
the key, the board layout and checks, Bluetooth pairing, running the
endpoints by hand, and how the source is organized.

## Build

`software/demo/demo.sh build` builds the laptop program into
`build/host/demo`. The board builds its own program on every
`demo.sh board`, because a laptop binary does not run on AArch64.

The same builds by hand, from the repository root:

```sh
# Laptop (needs OpenSSL and BlueZ headers)
mkdir -p build/host
cc -std=c99 -O2 -Wall -Wextra -Werror -DDEMO_TERMINAL -Isoftware/demo \
    software/demo/*.c software/aead_uio_api.c \
    $(pkg-config --cflags --libs libcrypto bluez) -o build/host/demo

# KV260, in ~/Asle/demo (no Bluetooth code, so no BlueZ needed)
cc -std=c99 -O2 -Wall -Wextra -Werror -DDEMO_SERIAL_ONLY -DDEMO_TERMINAL -Isrc/demo \
    src/demo/*.c src/aead_uio_api.c -lcrypto -o src/demo_kv260
cc -std=c99 -O2 -Wall -Wextra -Werror src/aead_uio.c src/aead_uio_api.c -o src/aead_uio
```

The serial-only build cannot be used as the laptop endpoint. If the board
lacks `cc` or the OpenSSL headers, check with `command -v cc`,
`openssl version` and `ls /usr/include/openssl/evp.h` before installing
anything. A manual NixOS shell for the laptop:

```sh
nix develop --impure --expr 'with import <nixpkgs> {}; mkShell { packages = [ gcc pkg-config openssl bluez ]; }'
```

## Create and copy the PSK

Create one key and put the same file on both machines. Never generate a
separate key on each side.

```sh
software/demo/demo.sh keygen      # refuses to overwrite an existing key
software/demo/demo.sh deploy
software/demo/demo.sh copy-key    # SSH copy; never replaces a key on the board
```

Or by hand: `build/host/demo --keygen PATH`, then `--check-key PATH`. A valid key
is a regular, non-symlink file of exactly 32 raw bytes, owned by you, with mode
0600 or 0400. Hex or base64 text does not qualify. `*.psk` is git-ignored. The
program never prints the key. It does not rotate or revoke keys; that is manual.
If UIO access needs another user, give that user the key and receive directory
instead of loosening their permissions.

## Board layout

`demo.sh deploy` copies helpers to `~/Asle/demo` and code to
`~/Asle/demo/src`. Keys and received files are never touched.

```text
~/Asle/demo/
  demo.sh console.py demo_status.py status_palette.def             helpers
  link.psk                                                         the key
  <received files>                                                 files from the laptop
  .run/ready                                                       PID while an endpoint runs
  bit/                                                             bitstreams copied by demo.sh
  src/aead_uio*.c|h, src/demo_kv260, src/aead_uio                  API code and built programs
  src/demo/                                                        demo source
```

## Check the board before a session

`demo.sh board` runs these checks itself. To look by hand after a reboot
(device names and drivers can change), these commands only read state:

```sh
lsmod | grep -E 'cp210x|usbserial'
ls -l /dev/serial/by-id/
cat /sys/class/fpga_manager/fpga0/state       # must be: operating
cat /sys/class/uio/uio12/maps/map0/addr       # base 0xa0000000
cat /sys/bus/platform/devices/fclk0/set_rate  # PL clock in Hz
ls -l /dev/uio12
```

- `operating` alone does not prove the right bitstream or an enabled PL clock.
  The RFC tests do: run `src/aead_uio --device /dev/uio12 --timeout-ms 5000`
  and require encrypt, decrypt and bad-tag PASS.
- Run one UIO client at a time. Do not load a bitstream during a session.
- A stalled MMIO access cannot be interrupted by a software timeout. If the
  RFC test hangs, stop retrying and restore the FPGA and clock first.
- The CP2102 TX/RX go to the HC-05 RX/TX with a common ground. The HC-05
  data-mode baud must be 230400 (its AT-mode baud may differ; set it with the
  module's AT procedure). `--baud` accepts the standard rates from 9600 to
  921600.
- The user needs serial access (usually the `dialout` group), and nothing else
  (a terminal program, ModemManager) may hold the port.

## Pair the HC-05 on the laptop

`software/demo/demo.sh pair` powers Bluetooth on, scans and pairs. By hand,
with `bluetoothctl`:

```text
power on
agent on
default-agent
scan on
pair AA:BB:CC:DD:EE:FF
info AA:BB:CC:DD:EE:FF
scan off
```

Check `Paired: yes` and the Serial Port UUID `00001101-0000-1000-8000-00805f9b34fb`.
The program opens an RFCOMM socket itself, so do not run `rfcomm bind` or
another serial terminal at the same time. The default channel is 1; pass
`--channel N` if the module differs.

If the laptop reports `Host is down` while the HC-05 LED blinks fast, it has
lost track of the module. A classic Bluetooth scan fixes it:
`bluetoothctl --timeout 6 scan bredr`. `demo.sh laptop` does this by itself,
up to three times.

## Settings

| Variable | Used by | Default |
|---|---|---|
| `DEMO_HOST` | `demo.sh` | first of `debian@192.168.200.6`, `debian@192.168.2.132` that answers on port 22 |
| `DEMO_HC05` | `demo.sh` | `00:25:11:02:85:B9` |
| `DEMO_BIT` | `demo.sh board` | `vivado/kv260/kv260.runs/impl_1/SOC_top_wrapper.bit` |
| `DEMO_CLOCK` | `demo.sh board` | `200000000` (Hz) |
| `DEMO_UIO`, `DEMO_SERIAL` | `demo.sh board-check`/`board-run` run by hand on the board | the UIO device at `0xa0000000`, the only CP2102 port |

The laptop key is `artifacts/secure-chat/link.psk` and files arrive in
`artifacts/secure-chat/received`. On the board the key is
`~/Asle/demo/link.psk`.

## Run the endpoints by hand

On the board, the same steps `demo.sh board` runs over SSH:

```sh
cd ~/Asle/demo
./demo.sh board-check   # FPGA, UIO, clock, serial port, key, build, RFC tests
./demo.sh board-run     # board endpoint; received files go to ~/Asle/demo
```

Or call the programs directly. Start the KV260 first, then the laptop within
the handshake deadline (`--timeout-ms`, default 15000, up to 60000). Keep
stdin open.

```sh
# KV260, in ~/Asle/demo
src/demo_kv260 --role kv260 --serial /dev/serial/by-id/<cp2102> --baud 230400 \
    --uio /dev/uio12 --psk link.psk --receive . --timeout-ms 60000

# laptop, in the repository root
build/host/demo --role laptop --bluetooth AA:BB:CC:DD:EE:FF --channel 1 \
    --psk artifacts/secure-chat/link.psk \
    --receive artifacts/secure-chat/received --timeout-ms 60000
```

`--verbose` prints nonces, AAD, ciphertext and tags, so use harmless data.

## Save the console events

To save events to a new private file (it refuses existing paths and symlinks):

```sh
python3 software/demo/console.py serve --explain --save artifacts/events.jsonl
```

`--listen 127.0.0.1:PORT` changes the port. Heartbeats are hidden on screen
unless you pass `--heartbeats`. The saved file always includes them, and it
also keeps the CHUNK and ACK events that the screen hides.

## Source layout

| File | Responsibility |
|---|---|
| `main.c` | command line, opening the link, handshake, cleanup |
| `app.c` | the session: send queue, chat, commands, received records, event loop |
| `line.c` | the input line editor (Backspace, Ctrl-U, Ctrl-D, escape sequences) |
| `handshake.c` | PSK files and the four-message mutual authentication |
| `record.c` | record encoding and decoding, OpenSSL or FPGA AEAD, verbose trace |
| `transfer.c` | file offer, chunks, end, and atomic publication |
| `transport.c` | CP2102 serial port and RFCOMM connection |
| `terminal.c` | status lines and the prompt that stays below them |
| `events.c` | metadata events for the activity console |
| `protocol.c` | wire constants, sequence numbers, timed I/O |
| `../aead_uio_api.c` | the FPGA core over AXI4-Lite through UIO |
| `console.py` | activity console server and the relay that wraps each endpoint |
| `demo.sh` | the only script: setup and demo commands on the laptop, `board-check` and `board-run` on the KV260 |

C code follows `software/.clang-format`. Format with
`clang-format -i software/*.[ch] software/demo/*.[ch]`.
