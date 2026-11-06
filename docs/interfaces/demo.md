# DEMO Bluetooth byte-stream protocol v2

The Linux C application in `software/demo/` carries UTF-8 chat and files
between a KV260 (role 0, responder) and a paired HC-05 SPP laptop (role 1,
initiator). KV260 application AEAD uses the existing AXI4-Lite core through
`aead_uio_api.h`; laptop application AEAD and both handshakes use OpenSSL.
The KV260 has no software fallback. Test builds (`DEMO_TESTING`) accept a
connected socket with `--test-fd` and use OpenSSL on both roles; production
builds reject that option. No RTL changes are needed.

This is a PSK demo between provisioned trusted endpoints. Bluetooth pairing
is a transport prerequisite, not the application authentication mechanism.
Key provisioning, rotation and revocation are manual. Anyone holding the PSK
can impersonate either endpoint. There is no forward secrecy: later PSK
compromise exposes captured sessions. This protocol is not a claim of a
standardized or independently audited secure transport.

## Session establishment

The PSK is an unencoded 32-byte random file. Each process checks a regular,
non-symlink file, exactly 32 bytes, owned by its effective UID, owner-readable,
with no group/other permissions. It never prints the PSK or traffic keys.

All handshake headers are eight bytes: ASCII `SLH2`, message type (one byte),
role (one byte), then two zero bytes. Challenges are 32 fresh bytes from
OpenSSL `RAND_bytes`; RNG failure aborts. Lengths below include the header.
The fixed transcript `T` is the 40-byte client hello followed by the 40-byte
server hello (without its MAC), in this order.

| Order | Direction | Type | Body | Total bytes |
|---|---|---|---|---|
| 1 | laptop to KV260 | 1 | client challenge | 40 |
| 2 | KV260 to laptop | 2 | server challenge, server MAC | 72 |
| 3 | laptop to KV260 | 3 | client MAC | 40 |
| 4 | KV260 to laptop | 4 | finished MAC | 40 |

`MAC(K, L) = HMAC-SHA-256(K, ASCII("secure-link-v2 ") || ASCII(L) || T)`.
There are no implicit NULs or separators. Types 2/3 use the PSK and labels
`server`/`client`. Verification uses constant-time comparison. Both sides
validate exact message types, roles and reserved bytes; role labels prevent
reflection.

Derive each 32-byte traffic key with HKDF-SHA-256, IKM=PSK, salt=SHA-256(T),
and info equal to exactly one of these ASCII strings:

- `secure-link-v2 kv260 to laptop` (direction 0)
- `secure-link-v2 laptop to kv260` (direction 1)

Type 4 uses the direction-0 key and label `finished`. KV260 enables
application data after verifying the client MAC and sending finished; laptop
enables it after verifying finished. Stream ordering puts finished before any
KV260 application record. Neither accepts early application records. Any
handshake failure closes the session and clears software key material. The
version marker and key labels separate this incompatible wire format from v1.
Each fixed handshake message has its own complete-operation timeout.

## Application record

No native Verilog word framing crosses Bluetooth. The byte stream contains a
16-byte header, `length` ciphertext bytes and a 16-byte Poly1305 tag. The
entire header, exactly as transmitted, is AEAD AAD. Integers are unsigned,
network byte order. Buffers are fixed, with a 4095-byte payload limit checked
before reading the body. A malformed header terminates the session; the
receiver does not search arbitrary bytes for a new magic value.

| Offset | Bits | Meaning |
|---|---|---|
| 0 | 8 | magic `0x36` |
| 1 | 7 high bits | one-hot message type below; exactly one bit must be set |
| 1 | 1 low bit | direction: sender role 0 or 1 |
| 2 | 4 high bits | reserved; must be zero |
| 2–3 | 12 low bits | ciphertext/plaintext byte length, 0..4095 |
| 4–15 | 96 | directional sequence and ChaCha20-Poly1305 nonce, starting at zero |

The 12 sequence bytes, in network byte order, are passed directly as nonce.
Separate directional keys permit the same numeric sequence in each direction.
Sequence counters never wrap; the all-ones 96-bit value is refused. A successful encryption
consumes its sequence even if writing the frame fails, and that session then
ends. New process runs negotiate new traffic keys from fresh challenges.

Decrypt into private memory, verify the tag, then require exactly the next
receive sequence before exposing a frame. Failed authentication, replay or
out-of-order sequence leaves the caller's plaintext and receive counter
unchanged. At idle, such records are reported and discarded; more than eight
consecutive rejections closes the session. The CLI displays `[AUTH]` for tag
failure, `[REPLAY]` for an authenticated earlier sequence and `[ORDER]` for an
authenticated future sequence. These are local diagnostic results; the wire
format and failure behavior are unchanged. Any rejection while transferring
a file aborts the session and removes its temporary file. Hardware/backend
failures are fatal. Invalid direction, unsupported version/type, reserved
bits, an invalid type or invalid authenticated application state is fatal.

| One-hot Type value | Name | Plaintext body |
|---|---|---|
| `0x01` | CHAT | 1..4095 UTF-8 bytes, without terminal control characters except tab |
| `0x02` | OFFER | u64 big-endian total size, followed by 1..128 filename bytes |
| `0x04` | CHUNK | 1..4095 file bytes |
| `0x08` | ACK | one status byte: `00` accepted/success or `01` refused OFFER |
| `0x10` | END | u64 big-endian final total size |
| `0x20` | HEARTBEAT | empty |
| `0x40` | CLOSE | empty |

For example, a laptop CHAT of five bytes at sequence zero has the header
`36 03 00 05 00 00 00 00 00 00 00 00 00 00 00 00`. This is followed by five
ciphertext bytes and a 16-byte tag, for 37 bytes total. A maximum-size frame is
4127 bytes. A CHAT always uses one frame and is not fragmented.

All of these, including acknowledgements and close, use AEAD. A sender waits
for one ACK after each CHAT, OFFER, CHUNK or END before issuing another such
operation. The sender's pending state identifies the acknowledged operation;
ACK and HEARTBEAT require no ACK. A concurrent OFFER while a local CHAT awaits
its ACK is refused, preserving the unambiguous one-byte ACK interpretation.
No message is automatically resent. `/tamper`
and `/replay` first send a normal CHAT, wait for its authenticated ACK,
then deliberately inject a modified copy or exact replay of that accepted
wire frame. Tamper flips the first ciphertext byte and leaves the original
tag. The demo does not perform another encryption with a used nonce, does
not advance either sequence for the injected copy, and does not deliver the
replayed text twice. These injections are explicit demo actions.

## File state and publication

Maximum total size is 1 MiB (1,048,576 bytes), including zero-byte files.
The sender snapshots a regular non-symlink file's size and rejects a size
change/truncation while reading. In-place content edits of unchanged size
are outside the snapshot guarantee; avoid modifying an outgoing file.
Only one file transfer can be active across the link. A busy endpoint refuses
incoming offers; simultaneous offers are both refused without deadlock.

| Current state | Event | Action / next state |
|---|---|---|
| IDLE | local file | OFFER / TX_OFFER |
| IDLE | safe OFFER, destination absent | create private temp, ACK success / RX |
| TX_OFFER | ACK success | first CHUNK / TX_ACK; or END / TX_COMPLETE if empty |
| TX_OFFER | ACK refused | close source / IDLE |
| TX_ACK | ACK success | next CHUNK / TX_ACK; or END / TX_COMPLETE |
| TX_COMPLETE | ACK success | close source, report delivery / IDLE |
| RX | CHUNK within declared size | write authenticated bytes to temp, ACK / RX |
| RX | END matching declared and received size | publish, ACK success / IDLE |
| any | protocol, IO, progress timeout or disconnect | close session, delete temp |

Filenames use ASCII letters, digits, dot, dash and underscore, cannot start
with a dot and cannot contain separators, NULs or path traversal. The receive
directory must already exist, belong to the invoking user and have no group
or world write access; its final path component cannot be a symlink. The
process pins it with an open directory FD. Existing destinations, including
symlinks, are refused. Random hidden temporary names are created relative to
that FD with O_EXCL/O_NOFOLLOW and mode 0600.

Only authenticated chunks enter the temporary file. END must authenticate and
confirm both advertised and received totals. The receiver fsyncs and closes
the temp, then publishes it with `linkat` and unlinks the temporary name;
link creation atomically refuses any destination that appeared meanwhile.
It fsyncs the directory before sending the END acknowledgement. This requires a filesystem
supporting same-directory hard links (e.g. ext4); failure aborts. A lost final ACK
may leave a fully authenticated published file at the receiver while the
sender reports failure; it is never overwritten or resumed. No partial file
is published. Graceful exit, SIGINT/SIGTERM, IO and protocol errors remove
temporary files. SIGKILL, power loss or process crashes can leave hidden 0600
files; after stopping all clients the owner may remove those manually.

## Stream and failure handling

The nonblocking UI loop accumulates header/body fragments and can receive
while stdin is incomplete or output is waiting to be written. Outgoing frames
use a bounded queue of eight; a full queue or a send deadline ends the session.
It handles coalesced records by reading each bounded record in turn. Writes and
handshake reads handle short operations,
EINTR, EAGAIN, EOF and a monotonic complete-operation deadline. Default is
15 seconds (`--timeout-ms 100..60000`). The hardware API uses that timeout
independently per core operation and interleaves input feeding/output draining.
A started failed core operation is soft-reset. Preexisting busy/error is not
reset. Before opening UIO, the API requires the FPGA Manager `fpga0` state
`operating`; this does not establish the correct bitstream, clock or AXI bus
health. Software deadlines cannot interrupt a stalled individual MMIO access.
FPGA reset does not promise hardware key-register zeroization.

Each side sends HEARTBEAT every five seconds without replying to received
HEARTBEATs. An authenticated-receive timeout of 30 seconds detects an idle
UART whose Bluetooth connection disappeared without a serial EOF. Pending chat receipts and file progress also have 30-second deadlines;
heartbeats do not extend those deadlines. Partial frames use the configurable
frame timeout. There is no reconnect, application retransmission or partial
file resume. Restart both endpoints after a fatal error.

See the [operator guide](../../software/demo/README.md) for how to run the demo,
the [setup page](../../software/demo/SETUP.md) for provisioning and Bluetooth
and driver checks, and the [test page](../../software/demo/TESTING.md) for the
hardware status.

## Optional activity console

A launcher can pass a dedicated inherited pipe using `DEMO_EVENT_FD`. The C CLI
validates that it is a writable pipe and emits bounded JSONL metadata records
with nonblocking writes; the ordinary diagnostic host does not depend on this
logger. Fields are `event`, `detail`, `mono_ms` (host monotonic time) and
`dropped`. The Python relay adds `source` and `run` and forwards them over a
bounded nonblocking loopback TCP connection. The console stamps receipt UTC
time; monotonic clocks from different hosts must not be directly compared.
Monitoring is best effort and does not change authentication, sequence checks,
wire records, output publication or hardware register traffic. No keys,
plaintext, ciphertext dumps, intermediate cryptographic states, filenames or
file contents are included by the emitter. Local verbose dumps are separate.

`aead_uio_crypt_traced` optionally reports configuration, START issuance, input
section submission, private output staging, final DONE/READY, rejection and
soft-reset issuance at section boundaries. It reuses the existing polling
snapshots and performs no extra MMIO reads. Notifications are software
observations, not inner ChaCha20/Poly1305 pipeline events. The `[MODEL]`
algorithm guide is explicitly explanatory. Exact internal RTL transitions
and FPGA cycle measurements remain outside this interface.

The console accepts bounded records only on loopback, sanitizes terminal
controls and can create a new mode-0600 JSONL log. Other local processes can
inject diagnostic events; this channel is not an authorization or attestation
source. Remote kv260 telemetry is carried over an authenticated SSH reverse
tunnel, while application data continues over Bluetooth. See the
[operator guide](../../software/demo/README.md) for the three-terminal setup.

Status lines show the local time as `(HH:MM:SS)[TAG]`. The console, launchers
and endpoint share one tag palette. The relay reconnects its loopback log
connection after a collector restart without touching the application
transport or the sequence and key state. Dropped diagnostics are not replayed.
