#ifndef DEMO_HANDSHAKE_H
#define DEMO_HANDSHAKE_H

/* Pre-shared key files and the four-message mutual authentication. */

#include "protocol.h"

/* Creates a new private 32-byte random key file; never replaces a file. */
int demo_psk_create(const char *path);

/* Loads a key: a regular file of exactly 32 bytes, owned by this user,
 * owner-readable and with no group or other access. */
int demo_psk_load(const char *path, uint8_t key[DEMO_KEY_BYTES]);

/* Runs the handshake on fd. The laptop initiates, the KV260 responds.
 * On success the session holds two directional traffic keys. On failure
 * every key and counter in the session is cleared. */
int demo_handshake(int fd, int role, const uint8_t psk[DEMO_KEY_BYTES], struct demo_session *session);

#endif
