#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "../demo/line.h"

static void feed(struct demo_line *line, const char *bytes)
{
    while (*bytes) {
        assert(demo_line_feed(line, (unsigned char)*bytes++, 1) == DEMO_LINE_NONE);
    }
}

static void expect(const struct demo_line *line, const char *text, size_t cursor)
{
    assert(line->used == strlen(text));
    assert(!memcmp(line->text, text, line->used));
    assert(line->cursor == cursor);
}

int main(void)
{
    struct demo_line line = {0};
    char             text[32];
    size_t           i;

    /* Arrows and deletion work at UTF-8 boundaries, including SS3 keys. */
    feed(&line, "A\xc3\xa9\xf0\x9f\x98\x80"
                "Z\033[D\033OD");
    expect(&line,
           "A\xc3\xa9\xf0\x9f\x98\x80"
           "Z",
           3);
    feed(&line, "X\x7f\033[3~");
    expect(&line, "A\xc3\xa9Z", 3);
    feed(&line, "\033[1;5D\033[H\033[C!");
    expect(&line, "A!\xc3\xa9Z", 2);
    feed(&line, "\033[F\x7f");
    expect(&line, "A!\xc3\xa9", 4);
    demo_line_reset(&line);

    /* Wrap the history ring and retain exactly the newest entries. */
    for (i = 0; i < DEMO_HISTORY_LIMIT + 2; ++i) {
        snprintf(text, sizeof(text), "entry-%02zu", i);
        feed(&line, text);
        assert(demo_line_feed(&line, '\n', 1) == DEMO_LINE_SUBMIT);
        demo_line_reset(&line);
    }
    feed(&line, "draft\033[D\033[D");
    expect(&line, "draft", 3);
    for (i = 0; i < DEMO_HISTORY_LIMIT; ++i) {
        feed(&line, "\033[A");
        snprintf(text, sizeof(text), "entry-%02zu", DEMO_HISTORY_LIMIT + 1 - i);
        expect(&line, text, strlen(text));
    }
    feed(&line, "\033[A");
    expect(&line, "entry-02", 8);
    for (i = 0; i < DEMO_HISTORY_LIMIT; ++i) {
        feed(&line, "\033[B");
    }
    expect(&line, "draft", 3);
    feed(&line, "X");
    expect(&line, "draXft", 4);
    assert(demo_line_feed(&line, '\n', 1) == DEMO_LINE_SUBMIT);
    demo_line_reset(&line);
    feed(&line, "\033[A");
    expect(&line, "draXft", 6);

    /* An oversized draft remains discarded even after browsing history. */
    demo_line_reset(&line);
    for (i = 0; i <= DEMO_LINE_LIMIT; ++i) {
        assert(demo_line_feed(&line, 'x', 1) == DEMO_LINE_NONE);
    }
    feed(&line, "\033[A\033[B");
    assert(line.overflow);
    assert(demo_line_feed(&line, '\n', 1) == DEMO_LINE_DISCARDED);
    demo_line_reset(&line);
    feed(&line, "\033[A");
    expect(&line, "draXft", 6);
    puts("PASS line editing and session history");
    return 0;
}
