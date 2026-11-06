#ifndef DEMO_EVENTS_H
#define DEMO_EVENTS_H

/* Optional metadata for the activity console, one JSON line per event.
 * DEMO_EVENT_FD names a dedicated pipe set up by console.py. A full or
 * broken pipe drops events: monitoring never slows down the session.
 * Events carry no keys, plaintext, ciphertext or file names. */

#include "terminal.h"

int  demo_events_init(void); /* 0 when disabled or ready, -1 on a bad descriptor */
int  demo_events_enabled(void);
void demo_event(const char *event, const char *format, ...) DEMO_PRINTF_FORMAT;
void demo_events_close(void);

#endif
