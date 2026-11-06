#ifndef DEMO_TRANSFER_H
#define DEMO_TRANSFER_H

/* File transfer: OFFER, CHUNK... END, with one ACK per record.
 * Received data goes to a private temporary file that is published under
 * its real name only after an authenticated END confirms the size. */

#include "protocol.h"

#define DEMO_NAME_LIMIT 128

/* Encrypts and queues one record (implemented by the application). */
typedef int (*demo_send_fn)(void *context, uint8_t type, const void *data, size_t length);

enum demo_transfer_state {
    DEMO_IDLE,
    DEMO_TX_OFFER,    /* offer sent, waiting for its ACK */
    DEMO_TX_ACK,      /* chunk sent, waiting for its ACK */
    DEMO_TX_COMPLETE, /* END sent, waiting for its ACK */
    DEMO_RX           /* receiving into the temporary file */
};

struct demo_transfer {
    enum demo_transfer_state state;
    int                      directory; /* pinned receive directory */
    int                      file;      /* source or temporary file */
    char                     name[DEMO_NAME_LIMIT + 1];
    char                     temporary[64];
    uint64_t                 size;
    uint64_t                 count;      /* bytes sent or received so far */
    uint64_t                 progressed; /* time of the last progress */
    unsigned                 last_percent;
    demo_send_fn             send;
    void                    *context;
};

/* 1..128 ASCII letters, digits, dot, dash or underscore; no leading dot. */
int demo_safe_name(const uint8_t *name, size_t length);

/* Opens and checks the receive directory: owned by this user, not group
 * or world writable, and not a symlink. */
int  demo_transfer_init(struct demo_transfer *t, const char *directory, demo_send_fn send, void *context);
void demo_transfer_clear(struct demo_transfer *t);

/* Offers a local file. Returns 1 on a local refusal (the session stays
 * usable), -1 on a fatal error, 0 when the offer was sent. */
int demo_transfer_offer(struct demo_transfer *t, const char *path);

/* Handles an OFFER, CHUNK, END or file ACK record. Returns -1 on a fatal error. */
int demo_transfer_handle(struct demo_transfer *t, const struct demo_frame *frame);

#endif
