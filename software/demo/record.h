#ifndef DEMO_RECORD_H
#define DEMO_RECORD_H

/* Encrypted application records: encode, decode and the AEAD backends. */

#include "protocol.h"

/* demo_decode results. Neither rejection changes rx_seq or the caller's frame. */
enum demo_decode_result {
    DEMO_DECODE_OK       = 0,
    DEMO_DECODE_FATAL    = -1, /* framing or backend failure: end the session */
    DEMO_DECODE_AUTH     = -2, /* tag check failed */
    DEMO_DECODE_SEQUENCE = -3  /* authentic, but not the next expected sequence */
};

/* Validates a 16-byte header and returns the full record length. */
int demo_header_length(const uint8_t header[DEMO_HEADER], size_t *length);

/* Encrypts one record with the next transmit sequence. The sequence is
 * consumed even if sending the record later fails. */
int demo_encode(struct demo_session *session, uint8_t type, const void *data, size_t length, uint8_t wire[DEMO_WIRE],
                size_t *wire_length);

/* Decrypts and authenticates one complete record (enum demo_decode_result). */
int demo_decode(struct demo_session *session, const uint8_t *wire, size_t length, struct demo_frame *frame);

/* OpenSSL ChaCha20-Poly1305. Returns 0, -1, or -2 for a bad tag. */
int demo_software_crypt(int encrypt, const uint8_t key[DEMO_KEY_BYTES], const uint8_t nonce[DEMO_SEQUENCE_BYTES],
                        const uint8_t *aad, size_t aad_length, const uint8_t *input, size_t length,
                        uint8_t tag[DEMO_TAG_BYTES], uint8_t *output);

/* Wipes keys and counters. */
void demo_session_clear(struct demo_session *session);

#endif
