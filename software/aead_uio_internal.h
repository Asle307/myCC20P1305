#ifndef AEAD_UIO_INTERNAL_H
#define AEAD_UIO_INTERNAL_H

/* Diagnostic-only internals shared by aead_uio.c and the register-model
 * tests. Applications use aead_uio_api.h. Register map:
 * docs/interfaces/aead_axi4l.md. */

#include <stdbool.h>
#include <stdio.h>

#include "aead_uio_api.h"

enum {
    /* Register offsets */
    CONTROL     = 0x00,
    STATUS      = 0x04,
    KEY0        = 0x08, /* eight key words */
    NONCE0      = 0x28, /* three nonce words */
    INPUT_DATA  = 0x34,
    STREAM_CTRL = 0x38, /* write: PUSH/POP control */
    OUTPUT_META = 0x38, /* read: output word metadata */
    OUTPUT_DATA = 0x3c,

    /* CONTROL bits */
    START      = 1u << 0,
    ENCRYPT    = 1u << 1,
    SOFT_RESET = 1u << 3,

    /* STATUS bits */
    READY        = 1u << 0, /* START_READY */
    BUSY         = 1u << 1,
    DONE         = 1u << 2,
    AUTH_OK      = 1u << 3,
    INPUT_FREE   = 1u << 4,
    OUTPUT_VALID = 1u << 5,
    ERROR        = 1u << 6,

    /* Stream word control and metadata; bits 2..0 hold the valid byte count. */
    IS_AAD     = 1u << 8, /* input word */
    IS_TAG     = 1u << 8, /* output word */
    LAST       = 1u << 9,
    PUSH       = 1u << 16,
    POP        = 1u << 17,
    META_VALID = 1u << 16
};

/* One AEAD operation with its expected output, as used by the diagnostics. */
struct test_case {
    const char    *name;
    const uint8_t *key;
    const uint8_t *nonce;
    const uint8_t *aad;
    const uint8_t *input;
    const uint8_t *expected; /* expected payload output; NULL when captured */
    const uint8_t *tag;      /* expected tag (encrypt) or received tag (decrypt) */
    size_t         aad_bytes;
    size_t         payload_bytes;
    bool           encrypt;
    bool           auth_ok;
};

struct options {
    const char *device;
    const char *test;
    unsigned    timeout_ms;
    bool        pause; /* wait for Enter before START, to arm an ILA */
};

uint64_t aead_uio_nanoseconds(void);
int      aead_uio_fpga_operating(FILE *state);
size_t   aead_uio_words(size_t count);
size_t   aead_uio_section_words(size_t count);

/* Returns 0 when the operation matched the fixture (or was captured), 1 otherwise. */
int aead_uio_transfer_case(const struct io *bus, const struct test_case *test, const struct options *options,
                           uint8_t *capture, uint8_t *capture_tag, bool quiet);
int aead_uio_run_case(const struct io *bus, const struct test_case *test, const struct options *options);

#endif
