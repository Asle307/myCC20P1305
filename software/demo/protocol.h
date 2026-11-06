#ifndef DEMO_PROTOCOL_H
#define DEMO_PROTOCOL_H

/* Wire constants and types shared by every part of the demo.
 * The byte-level format is specified in docs/interfaces/demo.md. */

#include <stddef.h>
#include <stdint.h>

#include "../aead_uio_api.h"

/* Record layout: 16-byte header (also the AAD), payload, 16-byte tag. */
#define DEMO_HEADER       16
#define DEMO_TAG_BYTES    16
#define DEMO_CHUNK        4095
#define DEMO_WIRE         (DEMO_HEADER + DEMO_CHUNK + DEMO_TAG_BYTES)
#define DEMO_RECORD_MAGIC 0x36

#define DEMO_CHAT_LIMIT DEMO_CHUNK
#define DEMO_LINE_LIMIT (DEMO_CHAT_LIMIT + 8)
#define DEMO_FILE_LIMIT (1u * 1024u * 1024u)

#define DEMO_KEY_BYTES      32
#define DEMO_SEQUENCE_BYTES 12
#define DEMO_SEQUENCE_TEXT  (2 * DEMO_SEQUENCE_BYTES + 1)

/* Seven one-hot type bits occupy header byte 1, bits 7..1. */
enum demo_type {
    DEMO_CHAT       = 1,
    DEMO_OFFER      = 2,
    DEMO_CHUNK_DATA = 4,
    DEMO_ACK        = 8,
    DEMO_END        = 16,
    DEMO_HEARTBEAT  = 32,
    DEMO_CLOSE      = 64
};

#define DEMO_ACK_OK      0u
#define DEMO_ACK_REFUSED 1u

/* Role 0 is the KV260 (responder), role 1 the laptop (initiator). */
enum demo_role { DEMO_ROLE_KV260 = 0, DEMO_ROLE_LAPTOP = 1 };

struct demo_session {
    uint8_t          tx_key[DEMO_KEY_BYTES];
    uint8_t          rx_key[DEMO_KEY_BYTES];
    uint8_t          tx_seq[DEMO_SEQUENCE_BYTES];
    uint8_t          rx_seq[DEMO_SEQUENCE_BYTES];
    int              role;
    int              established;
    int              verbose;
    const struct io *hardware; /* FPGA bus on the KV260; NULL means OpenSSL. */
    unsigned         timeout_ms;
};

/* One authenticated, decrypted record. */
struct demo_frame {
    uint8_t type;
    uint8_t sequence[DEMO_SEQUENCE_BYTES];
    size_t  length;
    uint8_t data[DEMO_CHUNK];
};

/* Monotonic milliseconds. */
uint64_t demo_now(void);

void     demo_put64(uint8_t *out, uint64_t value);
uint64_t demo_get64(const uint8_t *in);

/* Sequence numbers are 96-bit big-endian counters that never wrap. */
int  demo_sequence_exhausted(const uint8_t sequence[DEMO_SEQUENCE_BYTES]);
int  demo_sequence_increment(uint8_t sequence[DEMO_SEQUENCE_BYTES]);
void demo_sequence_text(const uint8_t sequence[DEMO_SEQUENCE_BYTES], char text[DEMO_SEQUENCE_TEXT]);

int demo_nonblocking(int fd);

/* Read or write exactly length bytes. The deadline covers the whole
 * operation, including partial transfers and EINTR. */
int demo_io(int fd, void *buffer, size_t length, int writing, unsigned timeout_ms);

#endif
