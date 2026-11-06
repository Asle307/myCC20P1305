#ifndef DEMO_LINE_H
#define DEMO_LINE_H

/* Input line editor. Fed one byte at a time from stdin.
 *
 * Interactive mode supports cursor movement and a bounded, session-only
 * history. Otherwise only '\n' ends a line, and a final '\r' is dropped.
 * A line that is too long or contains NUL is discarded. */

#include <stddef.h>

#include "protocol.h"

#define DEMO_HISTORY_LIMIT 32

struct demo_line {
    char     text[DEMO_LINE_LIMIT + 1];
    size_t   used;
    size_t   cursor;   /* byte offset at a UTF-8 character boundary */
    int      overflow; /* the line is too long or contains NUL */
    int      escape;   /* 0, 1 after ESC, 2 inside a CSI or SS3 sequence */
    unsigned escape_parameter;
    int      escape_has_parameter;
    int      escape_extra;

    /* Oldest entry first in a ring. The draft is restored after Down. */
    char   history[DEMO_HISTORY_LIMIT][DEMO_LINE_LIMIT + 1];
    size_t history_length[DEMO_HISTORY_LIMIT];
    size_t history_start;
    size_t history_count;
    size_t history_position;
    char   draft[DEMO_LINE_LIMIT + 1];
    size_t draft_used;
    size_t draft_cursor;
    int    draft_overflow;
};

enum demo_line_event {
    DEMO_LINE_NONE,      /* keep reading */
    DEMO_LINE_SUBMIT,    /* text holds a complete NUL-terminated line */
    DEMO_LINE_DISCARDED, /* a line ended but was too long or contained NUL */
    DEMO_LINE_END        /* Ctrl-D on an empty line */
};

enum demo_line_event demo_line_feed(struct demo_line *line, unsigned char c, int interactive);

/* Starts a new empty line; call after handling SUBMIT or DISCARDED. */
void demo_line_reset(struct demo_line *line);

#endif
