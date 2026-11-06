#define _XOPEN_SOURCE 700

#include "terminal.h"

#include <errno.h>
#include <fcntl.h>
#include <locale.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

#include "protocol.h"

#define COLOR_TIME   "\033[1;34m"
#define COLOR_LAPTOP "\033[1;36m"
#define COLOR_KV260  "\033[1;35m"
#define COLOR_RESET  "\033[0m"
#define CLEAR_LINE   "\033[2K"

/* The prompt and the line being typed, drawn on the input terminal. */
static struct {
    struct termios saved;  /* settings restored by finish */
    FILE          *output; /* the terminal that stdin reads from */
    int            owned_output;
    char           input[DEMO_LINE_LIMIT];
    size_t         length;
    size_t         cursor;  /* byte offset in input */
    size_t         visible; /* columns drawn, to erase without cursor control */
    int            laptop;
    int            active;    /* stdin is a terminal in raw mode */
    int            suspended; /* prompt hidden until resume */
    int            shown;     /* prompt currently on screen */
} editor;

static int cursor_control(void)
{
    const char *term = getenv("TERM");

    return term && strcmp(term, "dumb") != 0;
}

static int colors_enabled(FILE *stream)
{
    return isatty(fileno(stream)) && !getenv("NO_COLOR") && cursor_control();
}

/* If text starts with a palette tag, prints "(HH:MM:SS)[TAG]" (colored when
 * possible) and returns the tag length; otherwise prints nothing, returns 0. */
static size_t status_prefix(FILE *stream, const char *text)
{
    static const struct {
        const char *tag;
        const char *color;
    } palette[] = {
#define DEMO_TAG(tag, color) {"[" tag "]", "\033[" color "m"},
#include "status_palette.def"
#undef DEMO_TAG
    };
    size_t i;

    for (i = 0; i < sizeof(palette) / sizeof(palette[0]); ++i) {
        size_t    length = strlen(palette[i].tag);
        time_t    now;
        struct tm local;
        char      timestamp[9] = "--:--:--";
        int       colored;

        if (strncmp(text, palette[i].tag, length)) {
            continue;
        }
        now = time(NULL);
        if (now != (time_t)-1 && localtime_r(&now, &local)) {
            strftime(timestamp, sizeof(timestamp), "%H:%M:%S", &local);
        }
        colored = colors_enabled(stream);
        if (colored) {
            fprintf(stream, COLOR_TIME "(%s)" COLOR_RESET "%s", timestamp, palette[i].color);
            fwrite(text, 1, length, stream);
            fputs(COLOR_RESET, stream);
        }
        else {
            fprintf(stream, "(%s)", timestamp);
            fwrite(text, 1, length, stream);
        }
        return length;
    }
    return 0;
}

static void clear_prompt(void)
{
    size_t i;

    if (!editor.shown) {
        return;
    }
    fputc('\r', editor.output);
    if (cursor_control()) {
        fputs(CLEAR_LINE, editor.output);
    }
    else {
        for (i = 0; i < editor.visible; ++i) {
            fputc(' ', editor.output);
        }
        fputc('\r', editor.output);
    }
    fflush(editor.output);
    editor.shown = 0;
}

struct glyph {
    size_t bytes;
    size_t width;
    int    replacement; /* -1 means print the original bytes */
};

/* Decode one UTF-8 character without splitting it at the screen edge. */
static struct glyph input_glyph(size_t offset, size_t end)
{
    const unsigned char *text = (const unsigned char *)editor.input;
    struct glyph         g    = {1, 1, -1};
    unsigned             c    = text[offset];
    unsigned             code;
    size_t               count;
    size_t               i;
    int                  width;

    if (c < 128) {
        if (c < 32 || c == 127) {
            g.replacement = c == '\t' ? ' ' : '?';
        }
        return g;
    }
    if (c >= 0xc2 && c <= 0xdf) {
        count = 2;
        code  = c & 31;
    }
    else if (c >= 0xe0 && c <= 0xef) {
        count = 3;
        code  = c & 15;
    }
    else if (c >= 0xf0 && c <= 0xf4) {
        count = 4;
        code  = c & 7;
    }
    else {
        g.replacement = '?';
        return g;
    }
    if (count > end - offset) {
        g.replacement = '?';
        return g;
    }
    for (i = 1; i < count; ++i) {
        c = text[offset + i];
        if ((c & 0xc0) != 0x80) {
            g.replacement = '?';
            return g;
        }
        code = (code << 6) | (c & 63);
    }
    if ((count == 2 && code < 0x80) || (count == 3 && code < 0x800) || (count == 4 && code < 0x10000) ||
        code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) || (code >= 0x80 && code <= 0x9f)) {
        g.replacement = '?';
        return g;
    }
    width   = wcwidth((wchar_t)code);
    g.bytes = count;
    g.width = width < 0 ? 1 : (size_t)width;
    return g;
}

static size_t input_width(size_t start, size_t end)
{
    size_t width = 0;

    while (start < end) {
        struct glyph g = input_glyph(start, end);
        width += g.width;
        start += g.bytes;
    }
    return width;
}

static size_t input_fit(size_t start, size_t limit, size_t *width)
{
    *width = 0;
    while (start < editor.length) {
        struct glyph g = input_glyph(start, editor.length);
        if (g.width > limit - *width) {
            break;
        }
        *width += g.width;
        start += g.bytes;
    }
    return start;
}

static void print_input(size_t start, size_t end)
{
    while (start < end) {
        struct glyph g = input_glyph(start, end);
        if (g.replacement >= 0) {
            fputc(g.replacement, editor.output);
        }
        else {
            fwrite(editor.input + start, 1, g.bytes, editor.output);
        }
        start += g.bytes;
    }
}

/* Scroll a long line around the cursor without splitting UTF-8 characters. */
static void draw_prompt(void)
{
    const char    *prompt  = editor.laptop ? "laptop> " : "kv260> ";
    size_t         prefix  = strlen(prompt);
    size_t         columns = 80;
    size_t         available;
    size_t         start = 0;
    size_t         end;
    size_t         before;
    size_t         body_width;
    size_t         left  = 0;
    size_t         right = 0;
    size_t         remaining;
    struct winsize size;

    if (!editor.active || editor.suspended) {
        return;
    }
    if (!ioctl(fileno(editor.output), TIOCGWINSZ, &size) && size.ws_col) {
        columns = size.ws_col;
    }
    available = columns > prefix ? columns - prefix - 1 : 0;
    before    = input_width(0, editor.cursor);
    if (input_width(0, editor.length) > available) {
        size_t target = available >= 7 ? available - 6 : (available >= 4 ? available - 3 : available);
        while (start < editor.cursor && before > target) {
            struct glyph g = input_glyph(start, editor.cursor);
            before -= g.width;
            start += g.bytes;
        }
    }
    left = start && available >= 4 ? 3 : 0;
    end  = input_fit(start, available - left, &body_width);
    if (end < editor.length && available - left >= 3 && before <= available - left - 3) {
        right = 3;
        end   = input_fit(start, available - left - right, &body_width);
    }
    if (colors_enabled(editor.output)) {
        fprintf(editor.output, "%s%s" COLOR_RESET, editor.laptop ? COLOR_LAPTOP : COLOR_KV260, prompt);
    }
    else {
        fputs(prompt, editor.output);
    }
    if (left) {
        fputs("...", editor.output);
    }
    print_input(start, end);
    if (right) {
        fputs("...", editor.output);
    }
    remaining = input_width(editor.cursor, end) + right;
    if (remaining && cursor_control()) {
        fprintf(editor.output, "\033[%zuD", remaining);
    }
    else if (remaining) {
        fputc('\r', editor.output);
        fputs(prompt, editor.output);
        if (left) {
            fputs("...", editor.output);
        }
        print_input(start, editor.cursor);
    }
    editor.visible = prefix + left + body_width + right;
    editor.shown   = 1;
    fflush(editor.output);
}

/* Hides the prompt if stream writes to the prompt's terminal.
 * Returns whether the prompt must be drawn again afterwards. */
static int before_output(FILE *stream)
{
    struct stat stream_stat;
    struct stat tty_stat;
    int         redraw;

    redraw = editor.active && !editor.suspended && editor.shown && isatty(fileno(stream)) &&
             !fstat(fileno(stream), &stream_stat) && !fstat(fileno(editor.output), &tty_stat) &&
             stream_stat.st_rdev == tty_stat.st_rdev;
    if (redraw) {
        clear_prompt();
    }
    return redraw;
}

static void after_output(FILE *stream, int redraw)
{
    if (redraw) {
        fflush(stream);
        draw_prompt();
    }
}

int demo_terminal_printf(FILE *stream, const char *format, ...)
{
    int     redraw = before_output(stream);
    int     result;
    va_list args;

    format += status_prefix(stream, format);
    va_start(args, format);
    result = vfprintf(stream, format, args);
    va_end(args);
    after_output(stream, redraw);
    return result;
}

void demo_terminal_puts(const char *text)
{
    const char *cursor = text;
    int         redraw = before_output(stdout);

    do {
        const char *end    = strchr(cursor, '\n');
        size_t      length = end ? (size_t)(end - cursor) : strlen(cursor);
        size_t      prefix = status_prefix(stdout, cursor);

        fwrite(cursor + prefix, 1, length - prefix, stdout);
        fputc('\n', stdout);
        if (!end) {
            break;
        }
        cursor = end + 1;
    } while (*cursor);
    after_output(stdout, redraw);
}

void demo_terminal_set_role(int laptop)
{
    editor.laptop = laptop;
}

/* Opens the terminal that stdin reads from when stdout goes elsewhere. */
static FILE *open_input_terminal(void)
{
    const char *name = ttyname(STDIN_FILENO);
    int         fd   = name ? open(name, O_WRONLY | O_NOCTTY | O_CLOEXEC) : -1;
    FILE       *output;

    if (fd < 0) {
        return NULL;
    }
    output = fdopen(fd, "w");
    if (!output) {
        close(fd);
    }
    return output;
}

int demo_terminal_start(void)
{
    struct termios mode;
    struct stat    input_stat;
    struct stat    output_stat;
    FILE          *output = stdout;
    int            owned  = 0;

    if (!isatty(STDIN_FILENO)) {
        return 0;
    }
    /* The board can start in the POSIX locale even when the terminal is UTF-8. */
    if (!setlocale(LC_CTYPE, "") || MB_CUR_MAX == 1) {
        setlocale(LC_CTYPE, "C.UTF-8");
    }
    if (tcgetattr(STDIN_FILENO, &editor.saved)) {
        return -1;
    }
    if (!isatty(STDOUT_FILENO) || fstat(STDIN_FILENO, &input_stat) || fstat(STDOUT_FILENO, &output_stat) ||
        input_stat.st_rdev != output_stat.st_rdev) {
        output = open_input_terminal();
        if (!output) {
            return -1;
        }
        owned = 1;
    }
    /* No line buffering or echo: the editor reads and draws every key. */
    mode = editor.saved;
    mode.c_lflag &= (tcflag_t) ~(ICANON | ECHO);
    mode.c_cc[VMIN]  = 1;
    mode.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSANOW, &mode)) {
        if (owned) {
            fclose(output);
        }
        return -1;
    }
    editor.active       = 1;
    editor.output       = output;
    editor.owned_output = owned;
    editor.suspended    = 1;
    return 1;
}

int demo_terminal_active(void)
{
    return editor.active;
}

void demo_terminal_update(const char *text, size_t length, size_t cursor)
{
    if (!editor.active) {
        return;
    }
    if (length > sizeof(editor.input)) {
        length = sizeof(editor.input);
    }
    clear_prompt();
    memcpy(editor.input, text, length);
    editor.length = length;
    editor.cursor = cursor < length ? cursor : length;
    draw_prompt();
}

void demo_terminal_submit(void)
{
    if (!editor.active) {
        return;
    }
    if (editor.shown) {
        fputc('\n', editor.output);
        fflush(editor.output);
    }
    editor.shown     = 0;
    editor.suspended = 1;
}

void demo_terminal_resume(const char *text, size_t length, size_t cursor)
{
    if (!editor.active) {
        return;
    }
    editor.suspended = 0;
    demo_terminal_update(text, length, cursor);
}

void demo_terminal_clear(void)
{
    FILE *out = editor.active ? editor.output : stdout;

    if (!isatty(fileno(out)) || !cursor_control()) {
        return;
    }
    if (editor.active) {
        clear_prompt();
    }
    fputs("\033[H\033[2J\033[3J", out);
    fflush(out);
    if (editor.active) {
        draw_prompt();
    }
}

int demo_terminal_external_begin(void)
{
    if (!editor.active || editor.suspended || !editor.shown) {
        return 0;
    }
    clear_prompt();
    editor.suspended = 1;
    return 1;
}

void demo_terminal_external_end(int resume)
{
    if (!resume || !editor.active) {
        return;
    }
    editor.suspended = 0;
    draw_prompt();
}

void demo_terminal_finish(void)
{
    int result;

    if (!editor.active) {
        return;
    }
    clear_prompt();
    do {
        result = tcsetattr(STDIN_FILENO, TCSANOW, &editor.saved);
    } while (result && errno == EINTR);
    if (editor.owned_output) {
        fclose(editor.output);
    }
    editor.output = NULL;
    editor.active = 0;
}
