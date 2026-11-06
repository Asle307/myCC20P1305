#define _POSIX_C_SOURCE 200809L

#include "protocol.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <time.h>
#include <unistd.h>

uint64_t demo_now(void)
{
    struct timespec now;

    if (clock_gettime(CLOCK_MONOTONIC, &now)) {
        return 0;
    }
    return (uint64_t)now.tv_sec * 1000 + (uint64_t)now.tv_nsec / 1000000;
}

void demo_put64(uint8_t *out, uint64_t value)
{
    unsigned i;

    for (i = 0; i < 8; ++i) {
        out[7 - i] = (uint8_t)(value >> (i * 8));
    }
}

uint64_t demo_get64(const uint8_t *in)
{
    uint64_t value = 0;
    unsigned i;

    for (i = 0; i < 8; ++i) {
        value = (value << 8) | in[i];
    }
    return value;
}

int demo_sequence_exhausted(const uint8_t sequence[DEMO_SEQUENCE_BYTES])
{
    size_t i;

    for (i = 0; i < DEMO_SEQUENCE_BYTES; ++i) {
        if (sequence[i] != 0xff) {
            return 0;
        }
    }
    return 1;
}

int demo_sequence_increment(uint8_t sequence[DEMO_SEQUENCE_BYTES])
{
    size_t i = DEMO_SEQUENCE_BYTES;

    if (demo_sequence_exhausted(sequence)) {
        return -1;
    }
    /* Big-endian add with carry, starting at the last byte. */
    while (i && ++sequence[--i] == 0) {
    }
    return 0;
}

void demo_sequence_text(const uint8_t sequence[DEMO_SEQUENCE_BYTES], char text[DEMO_SEQUENCE_TEXT])
{
    static const char digits[] = "0123456789abcdef";
    size_t            i;

    for (i = 0; i < DEMO_SEQUENCE_BYTES; ++i) {
        text[2 * i]     = digits[sequence[i] >> 4];
        text[2 * i + 1] = digits[sequence[i] & 15];
    }
    text[2 * DEMO_SEQUENCE_BYTES] = 0;
}

int demo_nonblocking(int fd)
{
    int flags = fcntl(fd, F_GETFL);

    return flags < 0 ? -1 : fcntl(fd, F_SETFL, flags | O_NONBLOCK);
}

/* Waits for fd until the deadline. Returns 1 when ready, 0 to retry after a
 * signal, -1 on timeout or a dead descriptor. */
static int wait_ready(int fd, int writing, uint64_t deadline)
{
    struct pollfd pfd = {fd, writing ? POLLOUT : POLLIN, 0};
    uint64_t      now = demo_now();
    int           result;

    if (now >= deadline) {
        errno = ETIMEDOUT;
        return -1;
    }
    result = poll(&pfd, 1, (int)(deadline - now));
    if (result < 0) {
        return errno == EINTR ? 0 : -1;
    }
    if (result == 0) {
        errno = ETIMEDOUT;
        return -1;
    }
    if ((pfd.revents & (POLLERR | POLLNVAL)) || ((pfd.revents & POLLHUP) && !(pfd.revents & POLLIN))) {
        return -1;
    }
    return 1;
}

int demo_io(int fd, void *buffer, size_t length, int writing, unsigned timeout_ms)
{
    uint8_t *bytes    = buffer;
    uint64_t deadline = demo_now() + timeout_ms;

    while (length) {
        ssize_t count;
        int     ready = wait_ready(fd, writing, deadline);

        if (ready < 0) {
            return -1;
        }
        if (ready == 0) {
            continue;
        }
        count = writing ? write(fd, bytes, length) : read(fd, bytes, length);
        if (count < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) {
            continue;
        }
        if (count <= 0) {
            errno = ECONNRESET;
            return -1;
        }
        bytes += count;
        length -= (size_t)count;
    }
    return 0;
}
