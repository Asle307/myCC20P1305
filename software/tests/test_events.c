#define _POSIX_C_SOURCE 200809L
#include "../demo/events.h"
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(void)
{
    int descriptors[2], file_fd;
    char value[32], buffer[8192];
    ssize_t n;
    unsigned i;
    signal(SIGPIPE, SIG_IGN);
    assert(setenv("DEMO_EVENT_FD", "1", 1) == 0 && demo_events_init() == -1);
    assert(!demo_events_enabled());
    file_fd = open("/dev/null", O_WRONLY);
    assert(file_fd >= 0);
    snprintf(value, sizeof(value), "%d", file_fd);
    assert(setenv("DEMO_EVENT_FD", value, 1) == 0 && demo_events_init() == -1);
    close(file_fd);
    assert(pipe(descriptors) == 0);
    snprintf(value, sizeof(value), "%d", descriptors[1]);
    assert(setenv("DEMO_EVENT_FD", value, 1) == 0 && demo_events_init() == 0);
    assert(demo_events_enabled());
    demo_event("test.escape", "quote=\" slash=\\ newline=\n");
    n = read(descriptors[0], buffer, sizeof(buffer) - 1);
    assert(n > 0);
    buffer[n] = 0;
    assert(strstr(buffer, "quote=\\\"") && strstr(buffer, "newline=?"));
    /* A stalled reader must never stall event emission. */
    for (i = 0; i < 10000; ++i) demo_event("test.full", "record=%u", i);
    assert(fcntl(descriptors[0], F_SETFL, O_NONBLOCK) == 0);
    while (read(descriptors[0], buffer, sizeof(buffer)) > 0) { }
    demo_event("test.resumed", "reader resumed");
    n = read(descriptors[0], buffer, sizeof(buffer) - 1);
    assert(n > 0);
    buffer[n] = 0;
    assert(strstr(buffer, "test.resumed") && !strstr(buffer, "\"dropped\":0"));
    close(descriptors[0]);
    demo_event("test.broken", "reader closed");
    assert(!demo_events_enabled());
    demo_events_close();
    puts("PASS nonblocking metadata events, escaping, dropped records and broken pipe");
    return 0;
}
