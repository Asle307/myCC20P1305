#define _POSIX_C_SOURCE 200809L

#include "events.h"

#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static int           event_fd = -1;
static unsigned long dropped; /* events lost since the last one written */

/* DEMO_EVENT_FD must name an inherited, writable pipe (descriptor 3 or above). */
int demo_events_init(void)
{
    const char *value = getenv("DEMO_EVENT_FD");
    char       *end;
    long        fd;
    struct stat st;
    int         flags;

    if (!value || !value[0]) {
        return 0;
    }
    errno = 0;
    fd    = strtol(value, &end, 10);
    if (errno || *end || fd < 3 || fd > INT_MAX || strspn(value, "0123456789") != strlen(value) ||
        fstat((int)fd, &st) || !S_ISFIFO(st.st_mode)) {
        return -1;
    }
    flags = fcntl((int)fd, F_GETFL);
    if (flags < 0 || (flags & O_ACCMODE) == O_RDONLY || fcntl((int)fd, F_SETFL, flags | O_NONBLOCK) ||
        fcntl((int)fd, F_SETFD, FD_CLOEXEC)) {
        return -1;
    }
    event_fd = (int)fd;
    return 0;
}

int demo_events_enabled(void)
{
    return event_fd >= 0;
}

/* JSON string escaping; anything outside printable ASCII becomes '?'. */
static void escape(const char *input, char *output, size_t size)
{
    const unsigned char *p    = (const unsigned char *)input;
    size_t               used = 0;

    for (; *p && used + 2 < size; ++p) {
        if (*p == '"' || *p == '\\') {
            output[used++] = '\\';
            output[used++] = (char)*p;
        }
        else {
            output[used++] = *p >= 32 && *p < 127 ? (char)*p : '?';
        }
    }
    output[used] = 0;
}

void demo_event(const char *event, const char *format, ...)
{
    char            detail[320];
    char            safe_detail[640];
    char            safe_event[96];
    char            line[1024];
    struct timespec now;
    uint64_t        ms;
    va_list         args;
    int             n;
    ssize_t         written;

    if (event_fd < 0) {
        return;
    }
    va_start(args, format);
    vsnprintf(detail, sizeof(detail), format, args);
    va_end(args);
    escape(detail, safe_detail, sizeof(safe_detail));
    escape(event, safe_event, sizeof(safe_event));
    if (clock_gettime(CLOCK_MONOTONIC, &now)) {
        return;
    }
    ms = (uint64_t)now.tv_sec * 1000 + (uint64_t)now.tv_nsec / 1000000;
    n  = snprintf(line, sizeof(line), "{\"event\":\"%s\",\"detail\":\"%s\",\"mono_ms\":%" PRIu64 ",\"dropped\":%lu}\n",
                  safe_event, safe_detail, ms, dropped);
    if (n <= 0 || (size_t)n >= sizeof(line)) {
        ++dropped;
        return;
    }
    /* Linux PIPE_BUF >= 4096, so a record of at most 1024 bytes is written
     * atomically. SIGPIPE is ignored, so a closed console cannot stop the
     * session: the channel is closed and the session goes on. */
    written = write(event_fd, line, (size_t)n);
    if (written == n) {
        dropped = 0;
    }
    else if (written < 0 && (errno == EPIPE || errno == EBADF)) {
        demo_events_close();
    }
    else {
        ++dropped;
    }
}

void demo_events_close(void)
{
    if (event_fd >= 0) {
        close(event_fd);
    }
    event_fd = -1;
    dropped  = 0;
}
