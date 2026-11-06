#define _POSIX_C_SOURCE 200809L

/* demo: encrypted chat and file transfer between a KV260 and a laptop.
 * Parses the command line, opens the link, authenticates, then hands over
 * to the application event loop in app.c. */

#include <errno.h>
#include <getopt.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <openssl/crypto.h>

#include "app.h"
#include "events.h"
#include "handshake.h"
#include "record.h"
#include "terminal.h"
#include "transport.h"

struct options {
    const char *role;
    const char *serial;
    const char *address;
    const char *psk;
    const char *receive;
    const char *uio;
    const char *keygen;
    const char *check_key;
    unsigned    baud;
    unsigned    channel;
    unsigned    timeout_ms;
    int         verbose;
    int         test_fd; /* test builds only: an already connected socket */
    int         count;
};

static void usage(void)
{
    demo_terminal_puts("[HELP] demo --keygen PSK_FILE | --check-key PSK_FILE\n"
                       "[HELP] demo --role kv260 --serial PATH --psk FILE --receive DIR [--uio /dev/uio12]\n"
                       "[HELP] demo --role laptop --bluetooth AA:BB:CC:DD:EE:FF --psk FILE --receive DIR\n"
                       "[HELP] Options: --baud 230400 --channel 1 --timeout-ms 15000 --verbose\n"
                       "[HELP] Linux and OpenSSL required; laptop builds also require BlueZ. Create receive DIR.\n"
                       "[HELP] PSK: exactly 32 bytes, owned by invoking user, owner-readable, no group/other access.\n"
                       "[HELP] No automatic reconnect, retransmission or partial-file resume.");
}

#define BANNER_WIDTH 42 /* text columns between the two vertical bars */

/* One boxed line with the text centered. */
static void banner_row(const char *text)
{
    int left = (BANNER_WIDTH - (int)strlen(text)) / 2;

    demo_terminal_printf(stdout, "║%*s%s%*s║\n", left, "", text, BANNER_WIDTH - left - (int)strlen(text), "");
}

static void banner(int role, const char *backend)
{
    demo_terminal_puts("╔══════════════════════════════════════════╗");
    banner_row("DEMO");
    banner_row("ChaCha20-Poly1305");
    demo_terminal_puts("╚══════════════════════════════════════════╝");
    demo_terminal_printf(stdout, "[INFO] Role: %s | AEAD: %s\n", role == DEMO_ROLE_LAPTOP ? "LAPTOP" : "KV260",
                         backend);
}

/* The KV260 uses the FPGA core; the laptop and test builds use OpenSSL. */
static const char *backend_name(const struct options *o, int role)
{
    if (o->test_fd >= 0) {
        return "OpenSSL (test build)";
    }
    return role == DEMO_ROLE_LAPTOP ? "OpenSSL" : "FPGA / UIO";
}

/* Parses a decimal number within [minimum, maximum]. */
static int parse_number(const char *text, unsigned minimum, unsigned maximum, unsigned *out)
{
    char         *end;
    unsigned long value;

    errno = 0;
    value = strtoul(text, &end, 10);
    if (!text[0] || strspn(text, "0123456789") != strlen(text) || errno || *end || value < minimum || value > maximum) {
        return -1;
    }
    *out = (unsigned)value;
    return 0;
}

/* Returns 0 for a command to run, 1 for --help, -1 for a usage error. */
static int parse_options(int argc, char **argv, struct options *o)
{
    static const struct option long_options[] = {
        {"role", required_argument, NULL, 'r'},
        {"serial", required_argument, NULL, 's'},
        {"bluetooth", required_argument, NULL, 'b'},
        {"psk", required_argument, NULL, 'p'},
        {"receive", required_argument, NULL, 'o'},
        {"uio", required_argument, NULL, 'u'},
        {"baud", required_argument, NULL, 'a'},
        {"channel", required_argument, NULL, 'c'},
        {"timeout-ms", required_argument, NULL, 't'},
        {"verbose", no_argument, NULL, 'v'},
        {"keygen", required_argument, NULL, 'k'},
        {"check-key", required_argument, NULL, 'K'},
        {"help", no_argument, NULL, 'h'},
#ifdef DEMO_TESTING
        {"test-fd", required_argument, NULL, 'F'},
#endif
        {NULL, 0, NULL, 0},
    };
    int      opt;
    unsigned fd;

    while ((opt = getopt_long(argc, argv, "", long_options, NULL)) != -1) {
        ++o->count;
        switch (opt) {
        case 'r':
            o->role = optarg;
            break;
        case 's':
            o->serial = optarg;
            break;
        case 'b':
            o->address = optarg;
            break;
        case 'p':
            o->psk = optarg;
            break;
        case 'o':
            o->receive = optarg;
            break;
        case 'u':
            o->uio = optarg;
            break;
        case 'v':
            o->verbose = 1;
            break;
        case 'k':
            o->keygen = optarg;
            break;
        case 'K':
            o->check_key = optarg;
            break;
        case 'h':
            return 1;
        case 'a':
            if (parse_number(optarg, 9600, 921600, &o->baud)) {
                return -1;
            }
            break;
        case 'c':
            if (parse_number(optarg, 1, 30, &o->channel)) {
                return -1;
            }
            break;
        case 't':
            if (parse_number(optarg, 100, 60000, &o->timeout_ms)) {
                return -1;
            }
            break;
        case 'F':
            if (parse_number(optarg, 3, 1048575, &fd)) {
                return -1;
            }
            o->test_fd = (int)fd;
            break;
        default:
            return -1;
        }
    }
    return optind == argc ? 0 : -1;
}

/* --keygen and --check-key run alone and never open a link. */
static int key_command(const struct options *o)
{
    uint8_t psk[DEMO_KEY_BYTES];
    int     result;

    if (o->count != 1) {
        usage();
        return 2;
    }
    result = o->keygen ? demo_psk_create(o->keygen) : demo_psk_load(o->check_key, psk);
    OPENSSL_cleanse(psk, sizeof(psk));
    if (result) {
        demo_terminal_printf(stderr, "[ERROR] PSK operation failed; require a new output path or a private, owned "
                                     "32-byte regular input file.\n");
        return 1;
    }
    demo_terminal_puts(o->keygen ? "[OK] Created random 32-byte PSK (private file; key not displayed)."
                                 : "[OK] PSK size, owner and access permissions OK.");
    return 0;
}

/* The KV260 uses the serial port and the FPGA; the laptop uses Bluetooth. */
static int valid_session_options(const struct options *o)
{
    if (!o->role || !o->psk || !o->receive || (strcmp(o->role, "kv260") && strcmp(o->role, "laptop"))) {
        return 0;
    }
    if (o->test_fd >= 0) {
        return 1;
    }
    if (!strcmp(o->role, "laptop")) {
        return o->address && !o->serial;
    }
    return o->serial && !o->address;
}

/* Opens the link and, on the KV260, the FPGA. Returns the link descriptor. */
static int open_link(const struct options *o, struct demo_app *app, struct aead_uio_device *device)
{
    if (o->test_fd >= 0) {
        demo_terminal_printf(stderr, "[WARN] TEST BUILD: socket transport and software AEAD for both roles.\n");
        return o->test_fd;
    }
    if (app->session.role == DEMO_ROLE_LAPTOP) {
        return demo_rfcomm_open(o->address, o->channel, o->timeout_ms);
    }
    if (aead_uio_open(device, o->uio)) {
        demo_event("core.open_failed", "FPGA state, UIO map, access or ownership check failed");
        return -2;
    }
    demo_event("core.mapped", "UIO map opened; first MMIO access occurs only during an AEAD operation");
    app->session.hardware = &device->bus;
    return demo_serial_open(o->serial, o->baud);
}

/* Returns the process exit code: 0 clean end, 1 session failure, 2 setup failure. */
static int run_session(const struct options *o, struct demo_app *app, struct aead_uio_device *device)
{
    uint8_t psk[DEMO_KEY_BYTES] = {0};
    int     result              = 2;

    app->session.role       = !strcmp(o->role, "laptop") ? DEMO_ROLE_LAPTOP : DEMO_ROLE_KV260;
    app->session.timeout_ms = o->timeout_ms;
    app->session.verbose    = o->verbose;
    if (demo_events_init()) {
        demo_terminal_printf(stderr, "[WARN] Invalid event pipe; monitoring disabled.\n");
    }
    banner(app->session.role, backend_name(o, app->session.role));
    demo_event("session.start", "role=%s transport=%s", o->role, o->test_fd >= 0 ? "TEST_SOCKET" : "Bluetooth_SPP");
    if (demo_psk_load(o->psk, psk)) {
        demo_terminal_printf(stderr, "[ERROR] Invalid PSK file: check owner, permissions and exact 32-byte length.\n");
        demo_event("session.invalid_psk", "check size, owner and permissions; key and path not logged");
        goto out;
    }
    if (demo_transfer_init(&app->transfer, o->receive, demo_app_send, app)) {
        demo_terminal_printf(stderr, "[ERROR] Receive directory: %s\n", strerror(errno));
        demo_event("session.invalid_directory", "receive directory check failed; path not logged");
        goto out;
    }
    demo_app_stop_on_signals();
    app->fd = open_link(o, app, device);
    if (app->fd == -2) {
        app->fd = -1; /* aead_uio_open already reported why */
        goto out;
    }
    if (app->fd < 0 || demo_nonblocking(app->fd)) {
        demo_terminal_printf(stderr, "[ERROR] Open Bluetooth/serial transport: %s\n", strerror(errno));
        demo_event("link.open_failed", "transport open failed; errno=%d", errno);
        goto out;
    }
    demo_terminal_puts("[INFO] Transport open; authenticating a fresh session...");
    demo_event("link.open", "backend=%s", app->session.hardware ? "FPGA_UIO" : "OpenSSL");
    if (demo_handshake(app->fd, app->session.role, psk, &app->session)) {
        demo_terminal_printf(stderr, "[ERROR] Handshake failed (PSK, altered transcript, link or timeout). "
                                     "Restart both endpoints.\n");
        result = 1;
        goto out;
    }
    OPENSSL_cleanse(psk, sizeof(psk));
    demo_terminal_puts("[OK] Session established: mutual authentication and directional keys confirmed.");
    result = demo_app_run(app) ? 1 : 0;
    if (result) {
        demo_terminal_printf(stderr, "[ERROR] Session ended on link/protocol/IO error; restart both endpoints. "
                                     "No resume or automatic retry.\n");
        demo_event("session.failed", "link, protocol or I/O error; no retry or resume");
    }
out:
    OPENSSL_cleanse(psk, sizeof(psk));
    return result;
}

int main(int argc, char **argv)
{
    struct options         o = {0};
    struct demo_app        app;
    struct aead_uio_device device = {0};
    int                    parsed;
    int                    result;

    o.uio        = "/dev/uio12";
    o.baud       = 230400;
    o.channel    = 1;
    o.timeout_ms = 15000;
    o.test_fd    = -1;
    device.fd    = -1;
    demo_app_init(&app);
    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGPIPE, SIG_IGN);

    parsed = parse_options(argc, argv, &o);
    if (parsed > 0) {
        usage();
        return 0;
    }
    if (parsed == 0 && (o.keygen || o.check_key)) {
        return key_command(&o);
    }
    if (parsed < 0 || !valid_session_options(&o)) {
        usage();
        return 2;
    }

    result = run_session(&o, &app, &device);
    demo_event("session.end", "exit_code=%d incomplete_file=%d", result, app.transfer.state != DEMO_IDLE);
    if (app.transfer.state != DEMO_IDLE) {
        demo_terminal_printf(stderr, "[WARN] File transfer aborted; discarding incomplete data. No resume.\n");
    }
    demo_transfer_clear(&app.transfer);
    if (app.fd >= 0) {
        close(app.fd);
    }
    aead_uio_close(&device);
    demo_session_clear(&app.session);
    demo_app_clear(&app);
    demo_events_close();
    return result;
}
