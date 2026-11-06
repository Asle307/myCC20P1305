#define _DEFAULT_SOURCE

#include "transport.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <termios.h>
#include <unistd.h>

#ifndef DEMO_SERIAL_ONLY
#include <bluetooth/bluetooth.h>
#include <bluetooth/rfcomm.h>
#endif

#include "protocol.h"
#include "terminal.h"

static int baud_constant(unsigned baud, speed_t *speed)
{
    switch (baud) {
    case 9600:
        *speed = B9600;
        return 0;
    case 19200:
        *speed = B19200;
        return 0;
    case 38400:
        *speed = B38400;
        return 0;
    case 57600:
        *speed = B57600;
        return 0;
    case 115200:
        *speed = B115200;
        return 0;
    case 230400:
        *speed = B230400;
        return 0;
    case 460800:
        *speed = B460800;
        return 0;
    case 921600:
        *speed = B921600;
        return 0;
    default:
        return -1;
    }
}

int demo_serial_open(const char *path, unsigned baud)
{
    struct termios tty;
    speed_t        speed;
    int            fd;

    if (baud_constant(baud, &speed)) {
        errno = EINVAL;
        return -1;
    }
    fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
        return -1;
    }
    /* Exclusive use: an advisory lock plus TIOCEXCL against other openers. */
    if (flock(fd, LOCK_EX | LOCK_NB) || ioctl(fd, TIOCEXCL) || tcgetattr(fd, &tty)) {
        goto fail;
    }
    /* Raw 8N1, no flow control. */
    cfmakeraw(&tty);
    tty.c_cflag &= ~(PARENB | CSTOPB | CSIZE | CRTSCTS);
    tty.c_cflag |= CS8 | CLOCAL | CREAD;
    tty.c_iflag &= ~(IXON | IXOFF | IXANY);
    tty.c_cc[VMIN]  = 1;
    tty.c_cc[VTIME] = 0;
    if (cfsetispeed(&tty, speed) || cfsetospeed(&tty, speed) || tcsetattr(fd, TCSANOW, &tty) ||
        tcflush(fd, TCIOFLUSH)) {
        goto fail;
    }
    return fd;
fail:
    close(fd);
    return -1;
}

#ifdef DEMO_SERIAL_ONLY

int demo_rfcomm_open(const char *address, unsigned channel, unsigned timeout_ms)
{
    (void)address;
    (void)channel;
    (void)timeout_ms;
    errno = ENOTSUP;
    demo_terminal_printf(stderr, "[ERROR] Serial-only build: rebuild without DEMO_SERIAL_ONLY for laptop RFCOMM.\n");
    return -1;
}

#else

/* AA:BB:CC:DD:EE:FF with hexadecimal digits. */
static int valid_address(const char *address)
{
    size_t i;

    if (strlen(address) != 17) {
        return 0;
    }
    for (i = 0; i < 17; ++i) {
        char c = address[i];

        if (i % 3 == 2 ? c != ':' : !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) {
            return 0;
        }
    }
    return 1;
}

/* Waits for a non-blocking connect to finish before the deadline. */
static int wait_connected(int fd, unsigned timeout_ms)
{
    struct pollfd pfd      = {fd, POLLOUT, 0};
    uint64_t      deadline = demo_now() + timeout_ms;
    int           error    = 0;
    socklen_t     length   = sizeof(error);

    for (;;) {
        uint64_t now = demo_now();
        int      result;

        if (now >= deadline) {
            errno = ETIMEDOUT;
            return -1;
        }
        result = poll(&pfd, 1, (int)(deadline - now));
        if (result < 0 && errno == EINTR) {
            continue;
        }
        if (result <= 0 || getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) || error) {
            if (error) {
                errno = error;
            }
            return -1;
        }
        return 0;
    }
}

int demo_rfcomm_open(const char *address, unsigned channel, unsigned timeout_ms)
{
    struct sockaddr_rc peer = {0};
    int                fd;

    if (!valid_address(address) || channel < 1 || channel > 30) {
        errno = EINVAL;
        return -1;
    }
    peer.rc_family  = AF_BLUETOOTH;
    peer.rc_channel = (uint8_t)channel;
    if (str2ba(address, &peer.rc_bdaddr)) {
        return -1;
    }
    fd = socket(AF_BLUETOOTH, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, BTPROTO_RFCOMM);
    if (fd < 0) {
        return -1;
    }
    if (connect(fd, (struct sockaddr *)&peer, sizeof(peer)) == 0) {
        return fd;
    }
    if (errno == EINPROGRESS && !wait_connected(fd, timeout_ms)) {
        return fd;
    }
    close(fd);
    return -1;
}

#endif
