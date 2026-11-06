#include "line.h"

#include <string.h>

#define KEY_CTRL_A    1
#define KEY_CTRL_D    4
#define KEY_CTRL_E    5
#define KEY_BACKSPACE 8
#define KEY_CTRL_U    21
#define KEY_ESCAPE    27
#define KEY_DELETE    127

void demo_line_reset(struct demo_line *line)
{
    line->used             = 0;
    line->cursor           = 0;
    line->overflow         = 0;
    line->escape           = 0;
    line->history_position = line->history_count;
}

static size_t previous_character(const struct demo_line *line, size_t offset)
{
    if (offset) {
        do {
            --offset;
        } while (offset && ((unsigned char)line->text[offset] & 0xc0) == 0x80);
    }
    return offset;
}

static size_t next_character(const struct demo_line *line, size_t offset)
{
    if (offset < line->used) {
        do {
            ++offset;
        } while (offset < line->used && ((unsigned char)line->text[offset] & 0xc0) == 0x80);
    }
    return offset;
}

static void erase_range(struct demo_line *line, size_t first, size_t last)
{
    if (line->overflow || first == last) {
        return;
    }
    memmove(line->text + first, line->text + last, line->used - last);
    line->used -= last - first;
    line->cursor = first;
}

/* Save an unfinished line once, before browsing away from it. */
static void history_up(struct demo_line *line)
{
    size_t slot;

    if (!line->history_count || !line->history_position) {
        return;
    }
    if (line->history_position == line->history_count) {
        memcpy(line->draft, line->text, line->used);
        line->draft_used     = line->used;
        line->draft_cursor   = line->cursor;
        line->draft_overflow = line->overflow;
    }
    --line->history_position;
    slot       = (line->history_start + line->history_position) % DEMO_HISTORY_LIMIT;
    line->used = line->history_length[slot];
    memcpy(line->text, line->history[slot], line->used);
    line->cursor   = line->used;
    line->overflow = 0;
}

static void history_down(struct demo_line *line)
{
    size_t slot;

    if (line->history_position == line->history_count) {
        return;
    }
    ++line->history_position;
    if (line->history_position == line->history_count) {
        line->used     = line->draft_used;
        line->cursor   = line->draft_cursor;
        line->overflow = line->draft_overflow;
        memcpy(line->text, line->draft, line->used);
    }
    else {
        slot       = (line->history_start + line->history_position) % DEMO_HISTORY_LIMIT;
        line->used = line->history_length[slot];
        memcpy(line->text, line->history[slot], line->used);
        line->cursor   = line->used;
        line->overflow = 0;
    }
}

static void remember_line(struct demo_line *line)
{
    size_t slot;

    if (!line->used) {
        return;
    }
    if (line->history_count < DEMO_HISTORY_LIMIT) {
        slot = (line->history_start + line->history_count++) % DEMO_HISTORY_LIMIT;
    }
    else {
        slot                = line->history_start;
        line->history_start = (line->history_start + 1) % DEMO_HISTORY_LIMIT;
    }
    memcpy(line->history[slot], line->text, line->used);
    line->history_length[slot] = line->used;
    line->history_position     = line->history_count;
}

/* Handles complete CSI and SS3 keys. Unknown or modified keys are ignored. */
static void escape_key(struct demo_line *line, unsigned char c)
{
    unsigned param = line->escape_parameter;

    if (line->escape_extra) {
        return;
    }
    if (!line->escape_has_parameter || param == 1) {
        switch (c) {
        case 'A':
            history_up(line);
            return;
        case 'B':
            history_down(line);
            return;
        case 'C':
            line->cursor = next_character(line, line->cursor);
            return;
        case 'D':
            line->cursor = previous_character(line, line->cursor);
            return;
        case 'H':
            line->cursor = 0;
            return;
        case 'F':
            line->cursor = line->used;
            return;
        default:
            break;
        }
    }
    if (c == '~' && line->escape_has_parameter) {
        if (param == 1 || param == 7) {
            line->cursor = 0;
        }
        else if (param == 4 || param == 8) {
            line->cursor = line->used;
        }
        else if (param == 3) {
            erase_range(line, line->cursor, next_character(line, line->cursor));
        }
    }
}

/* Return 1 for a byte consumed as part of an escape sequence. A newline
 * cancels an unfinished sequence and is still processed as Enter. */
static int consume_escape(struct demo_line *line, unsigned char c)
{
    if (line->escape == 1) {
        line->escape = 0;
        if (c == '[' || c == 'O') {
            line->escape               = 2;
            line->escape_parameter     = 0;
            line->escape_has_parameter = 0;
            line->escape_extra         = 0;
            return 1;
        }
        return 0;
    }
    if (line->escape != 2) {
        return 0;
    }
    if (c == '\n' || c == '\r') {
        line->escape = 0;
        return 0;
    }
    if (c == KEY_ESCAPE) {
        line->escape = 1;
    }
    else if (c >= 0x40 && c <= 0x7e) {
        escape_key(line, c);
        line->escape = 0;
    }
    else if (c >= '0' && c <= '9' && !line->escape_extra) {
        line->escape_has_parameter = 1;
        if (line->escape_parameter <= 999) {
            line->escape_parameter = line->escape_parameter * 10 + (unsigned)(c - '0');
        }
        else {
            line->escape_extra = 1;
        }
    }
    else {
        line->escape_extra = 1;
    }
    return 1;
}

static enum demo_line_event finish(struct demo_line *line, int interactive)
{
    if (line->overflow) {
        return DEMO_LINE_DISCARDED;
    }
    if (line->used && line->text[line->used - 1] == '\r') {
        --line->used;
    }
    line->text[line->used] = 0;
    if (interactive) {
        remember_line(line);
    }
    return DEMO_LINE_SUBMIT;
}

enum demo_line_event demo_line_feed(struct demo_line *line, unsigned char c, int interactive)
{
    if (interactive) {
        if (consume_escape(line, c)) {
            return DEMO_LINE_NONE;
        }
        switch (c) {
        case KEY_ESCAPE:
            line->escape = 1;
            return DEMO_LINE_NONE;
        case KEY_DELETE:
        case KEY_BACKSPACE:
            erase_range(line, previous_character(line, line->cursor), line->cursor);
            return DEMO_LINE_NONE;
        case KEY_CTRL_A:
            line->cursor = 0;
            return DEMO_LINE_NONE;
        case KEY_CTRL_E:
            line->cursor = line->used;
            return DEMO_LINE_NONE;
        case KEY_CTRL_U:
            demo_line_reset(line);
            return DEMO_LINE_NONE;
        case KEY_CTRL_D:
            return !line->used && !line->overflow ? DEMO_LINE_END : DEMO_LINE_NONE;
        default:
            break;
        }
    }
    if (c == '\n' || (interactive && c == '\r')) {
        return finish(line, interactive);
    }
    if (line->used == DEMO_LINE_LIMIT || c == '\0') {
        line->overflow = 1;
    }
    else if (!line->overflow) {
        memmove(line->text + line->cursor + 1, line->text + line->cursor, line->used - line->cursor);
        line->text[line->cursor++] = (char)c;
        ++line->used;
    }
    return DEMO_LINE_NONE;
}
