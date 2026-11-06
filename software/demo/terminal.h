#ifndef DEMO_TERMINAL_H
#define DEMO_TERMINAL_H

/* Terminal output and the input prompt.
 *
 * Status lines start with a tag such as "[OK]"; the tag gets a local
 * timestamp and, on a color terminal, its palette color. When stdin is a
 * terminal, the prompt ("laptop> " or "kv260> ") and the line being typed
 * are kept at the bottom: other output is printed above it. */

#include <stddef.h>
#include <stdio.h>

#if defined(__GNUC__)
#define DEMO_PRINTF_FORMAT __attribute__((format(printf, 2, 3)))
#else
#define DEMO_PRINTF_FORMAT
#endif

int  demo_terminal_printf(FILE *stream, const char *format, ...) DEMO_PRINTF_FORMAT;
void demo_terminal_puts(const char *text); /* one or more lines to stdout */

/* Prompt and line editing. start returns 1 when interactive, 0 when stdin is
 * not a terminal, -1 on error; finish restores the terminal settings. */
void demo_terminal_set_role(int laptop);
int  demo_terminal_start(void);
void demo_terminal_finish(void);
int  demo_terminal_active(void);

/* Redraws the line with the cursor at the given UTF-8 byte offset. */
void demo_terminal_update(const char *text, size_t length, size_t cursor);
/* Ends the shown line (Enter) and hides the prompt until resume. */
void demo_terminal_submit(void);
void demo_terminal_resume(const char *text, size_t length, size_t cursor);

/* Clears the screen and scrollback of the prompt's terminal, then shows the
 * prompt again. Does nothing when output is not a terminal. */
void demo_terminal_clear(void);

/* Hides the prompt around work that may print directly, such as an FPGA
 * call. begin returns whether end must show the prompt again. */
int  demo_terminal_external_begin(void);
void demo_terminal_external_end(int resume);

#endif
