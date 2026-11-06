#ifndef DEMO_APP_H
#define DEMO_APP_H

/* The application on top of an authenticated session: chat, commands,
 * file transfer, heartbeats and the event loop over the link and stdin. */

#include "protocol.h"
#include "transfer.h"

#define DEMO_SEND_QUEUE 8

/* A record waiting to be written to the link. */
struct demo_pending_send {
    uint8_t  wire[DEMO_WIRE];
    size_t   length;
    size_t   offset;
    uint64_t queued_at;
};

/* Reassembles one record from the non-blocking link: header first, then body. */
struct demo_decoder {
    uint8_t  wire[DEMO_WIRE];
    size_t   used;
    size_t   target;
    uint64_t started;
};

enum demo_injection { DEMO_INJECT_NONE, DEMO_INJECT_TAMPER, DEMO_INJECT_REPLAY };

struct demo_app {
    int                  fd;
    int                  closing;
    struct demo_session  session;
    struct demo_transfer transfer;
    struct demo_decoder  decoder;

    /* The chat waiting for its receipt; kept for /tamper and /replay. */
    int                 chat_pending;
    enum demo_injection injection;
    uint8_t             chat_wire[DEMO_WIRE];
    size_t              chat_length;
    uint8_t             chat_sequence[DEMO_SEQUENCE_BYTES];
    uint64_t            chat_started;

    uint64_t last_rx;
    uint64_t last_heartbeat;
    unsigned rejections;

    struct demo_pending_send sends[DEMO_SEND_QUEUE];
    unsigned                 send_head;
    unsigned                 send_count;
};

/* Sets every descriptor to -1. Call before anything else. */
void demo_app_init(struct demo_app *app);

/* Encrypts and queues one record. Matches demo_send_fn for the transfer. */
int demo_app_send(void *app, uint8_t type, const void *data, size_t length);

/* SIGINT and SIGTERM end the event loop cleanly. */
void demo_app_stop_on_signals(void);

/* Runs the interactive session. Returns 0 on a clean end, -1 on error. */
int demo_app_run(struct demo_app *app);

/* Wipes the stored chat record. */
void demo_app_clear(struct demo_app *app);

#endif
