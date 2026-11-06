#define _POSIX_C_SOURCE 200809L

#include "app.h"

#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include <openssl/crypto.h>

#include "events.h"
#include "line.h"
#include "record.h"
#include "terminal.h"

#define PEER_TIMEOUT_MS 30000 /* no authenticated record, chat receipt or file progress */
#define HEARTBEAT_MS    5000
#define POLL_MS         200
#define MAX_REJECTIONS  8 /* consecutive rejected records before the session ends */

static volatile sig_atomic_t interrupted;
static volatile sig_atomic_t suspend_requested;
static volatile sig_atomic_t redraw_requested;

static void on_stop(int signal_number)
{
    (void)signal_number;
    interrupted = 1;
}

static void on_suspend(int signal_number)
{
    (void)signal_number;
    suspend_requested = 1;
}

static void on_resize(int signal_number)
{
    (void)signal_number;
    redraw_requested = 1;
}

void demo_app_stop_on_signals(void)
{
    struct sigaction action = {0};

    action.sa_handler = on_stop;
    sigemptyset(&action.sa_mask);
    sigaction(SIGINT, &action, NULL);
    sigaction(SIGTERM, &action, NULL);
}

void demo_app_init(struct demo_app *app)
{
    memset(app, 0, sizeof(*app));
    app->fd                 = -1;
    app->transfer.file      = -1;
    app->transfer.directory = -1;
}

void demo_app_clear(struct demo_app *app)
{
    OPENSSL_cleanse(app->chat_wire, sizeof(app->chat_wire));
}

static void help(void)
{
    demo_terminal_puts("[HELP] /msg TEXT | plain text | /file PATH | /status\n"
                       "[HELP] /tamper TEXT | /replay TEXT | /clear | /help | /quit\n"
                       "[HELP] Demos deliver once, then inject a modified or replayed copy.");
}

/* --- Send queue ----------------------------------------------------------- */

static int queue_wire(struct demo_app *app, const uint8_t *wire, size_t length)
{
    struct demo_pending_send *send;

    if (app->send_count == DEMO_SEND_QUEUE || length > DEMO_WIRE) {
        demo_terminal_printf(stderr, "[ERROR] Link send queue full; ending session.\n");
        return -1;
    }
    send = &app->sends[(app->send_head + app->send_count) % DEMO_SEND_QUEUE];
    memcpy(send->wire, wire, length);
    send->length    = length;
    send->offset    = 0;
    send->queued_at = demo_now();
    ++app->send_count;
    return 0;
}

int demo_app_send(void *context, uint8_t type, const void *data, size_t length)
{
    struct demo_app *app = context;
    uint8_t          wire[DEMO_WIRE];
    size_t           wire_length;

    if (app->send_count == DEMO_SEND_QUEUE || demo_encode(&app->session, type, data, length, wire, &wire_length)) {
        return -1;
    }
    return queue_wire(app, wire, wire_length);
}

/* Writes as much of the oldest queued record as the link accepts. */
static int flush_send(struct demo_app *app)
{
    struct demo_pending_send *send = &app->sends[app->send_head];
    ssize_t                   n    = write(app->fd, send->wire + send->offset, send->length - send->offset);

    if (n < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) {
        return 0;
    }
    if (n <= 0) {
        demo_terminal_printf(stderr, "[ERROR] Link write failed.\n");
        return -1;
    }
    send->offset += (size_t)n;
    if (send->offset == send->length) {
        demo_event("link.sent", "type=%u wire_bytes=%zu queue_remaining=%u", (unsigned)(send->wire[1] >> 1),
                   send->length, app->send_count - 1);
        app->send_head = (app->send_head + 1) % DEMO_SEND_QUEUE;
        --app->send_count;
    }
    return 0;
}

/* --- Chat and commands ---------------------------------------------------- */

/* Accepts UTF-8 without overlong forms, surrogates, C1 controls or terminal
 * control characters (tab is allowed). Valid text is displayed verbatim. */
static int safe_utf8(const uint8_t *s, size_t length)
{
    size_t i = 0;

    while (i < length) {
        uint32_t code;
        unsigned trailing;
        unsigned j;
        uint8_t  c = s[i++];

        if (c < 128) {
            if ((c < 32 && c != '\t') || c == 127) {
                return 0;
            }
            continue;
        }
        if (c >= 0xc2 && c <= 0xdf) {
            code     = c & 31;
            trailing = 1;
        }
        else if (c >= 0xe0 && c <= 0xef) {
            code     = c & 15;
            trailing = 2;
        }
        else if (c >= 0xf0 && c <= 0xf4) {
            code     = c & 7;
            trailing = 3;
        }
        else {
            return 0;
        }
        if (length - i < trailing) {
            return 0;
        }
        for (j = 0; j < trailing; ++j) {
            c = s[i++];
            if ((c & 0xc0) != 0x80) {
                return 0;
            }
            code = (code << 6) | (c & 63);
        }
        if ((trailing == 1 && code < 0x80) || (trailing == 2 && code < 0x800) || (trailing == 3 && code < 0x10000) ||
            code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) || (code >= 0x80 && code <= 0x9f)) {
            return 0;
        }
    }
    return 1;
}

/* Sends one chat line. The encrypted record is kept until its receipt so
 * that /tamper or /replay can inject a copy of it afterwards. */
static int send_chat(struct demo_app *app, const char *text, enum demo_injection injection)
{
    size_t length = strlen(text);

    if (app->chat_pending || app->transfer.state != DEMO_IDLE) {
        demo_terminal_puts("[WAIT] Busy: wait for the chat receipt or file transfer to finish.");
        return 0;
    }
    if (!length || length > DEMO_CHAT_LIMIT || !safe_utf8((const uint8_t *)text, length)) {
        demo_terminal_puts("[ERROR] Chat requires 1..4095 bytes of UTF-8 without terminal controls.");
        return 0;
    }
    memcpy(app->chat_sequence, app->session.tx_seq, DEMO_SEQUENCE_BYTES);
    if (app->send_count == DEMO_SEND_QUEUE ||
        demo_encode(&app->session, DEMO_CHAT, text, length, app->chat_wire, &app->chat_length) ||
        queue_wire(app, app->chat_wire, app->chat_length)) {
        return -1;
    }
    app->chat_pending = 1;
    app->chat_started = demo_now();
    app->injection    = injection;
    return 0;
}

static void show_status(const struct demo_app *app)
{
    char tx[DEMO_SEQUENCE_TEXT];
    char rx[DEMO_SEQUENCE_TEXT];

    demo_sequence_text(app->session.tx_seq, tx);
    demo_sequence_text(app->session.rx_seq, rx);
    demo_terminal_printf(stdout,
                         "[STATUS] Session authenticated; backend=%s; tx-next=%s; rx-next=%s"
                         "; file-state=%d; chat-pending=%d\n",
                         app->session.hardware ? "FPGA UIO" : "OpenSSL", tx, rx, app->transfer.state,
                         app->chat_pending);
}

static int starts_with(const char *text, const char *prefix)
{
    return !strncmp(text, prefix, strlen(prefix));
}

/* Returns 1 to end the session, 0 to continue, -1 on a fatal error. */
static int run_command(struct demo_app *app, const char *line)
{
    if (!strcmp(line, "/quit")) {
        return demo_app_send(app, DEMO_CLOSE, NULL, 0) ? -1 : 1;
    }
    if (!strcmp(line, "/help")) {
        help();
        return 0;
    }
    if (!strcmp(line, "/clear")) {
        demo_terminal_clear();
        return 0;
    }
    if (!strcmp(line, "/status")) {
        show_status(app);
        return 0;
    }
    if (starts_with(line, "/file ")) {
        if (app->chat_pending) {
            demo_terminal_puts("[WAIT] Wait for the chat receipt before offering a file.");
            return 0;
        }
        return demo_transfer_offer(&app->transfer, line + 6) < 0 ? -1 : 0;
    }
    if (starts_with(line, "/tamper ")) {
        return send_chat(app, line + 8, DEMO_INJECT_TAMPER);
    }
    if (starts_with(line, "/replay ")) {
        return send_chat(app, line + 8, DEMO_INJECT_REPLAY);
    }
    if (starts_with(line, "/msg ")) {
        return send_chat(app, line + 5, DEMO_INJECT_NONE);
    }
    if (line[0] == '/') {
        demo_terminal_puts("[ERROR] Unknown command; /help lists commands.");
        return 0;
    }
    return line[0] ? send_chat(app, line, DEMO_INJECT_NONE) : 0;
}

/* --- Received records ----------------------------------------------------- */

/* The chat was delivered. For /tamper or /replay, now inject a copy of the
 * accepted record: tamper flips the first ciphertext bit, replay is exact. */
static int chat_receipt(struct demo_app *app, const struct demo_frame *f)
{
    char        sequence[DEMO_SEQUENCE_TEXT];
    const char *kind = app->injection == DEMO_INJECT_TAMPER ? "tamper" : "replay";

    if (f->length != 1 || f->data[0] != DEMO_ACK_OK) {
        return -1;
    }
    demo_terminal_puts("[OK] Chat delivered (authenticated receipt).");
    app->chat_pending = 0;
    if (app->injection != DEMO_INJECT_NONE) {
        if (app->injection == DEMO_INJECT_TAMPER) {
            app->chat_wire[DEMO_HEADER] ^= 1;
        }
        demo_sequence_text(app->chat_sequence, sequence);
        demo_terminal_printf(stdout, "[DEMO] %s: injecting a copy of accepted sequence %s. Observe peer.\n", kind,
                             sequence);
        if (queue_wire(app, app->chat_wire, app->chat_length)) {
            return -1;
        }
        demo_event("demo.injected", "kind=%s accepted_sequence=%s", kind, sequence);
        app->injection = DEMO_INJECT_NONE;
    }
    demo_app_clear(app);
    return 0;
}

/* Returns 1 when the peer closed the session, 0 to continue, -1 on error. */
static int handle_frame(struct demo_app *app, const struct demo_frame *f)
{
    static const uint8_t ok      = DEMO_ACK_OK;
    static const uint8_t refused = DEMO_ACK_REFUSED;
    char                 sequence[DEMO_SEQUENCE_TEXT];

    switch (f->type) {
    case DEMO_CHAT:
        if (!f->length || !safe_utf8(f->data, f->length)) {
            return -1;
        }
        demo_terminal_printf(stdout, "[CHAT] From %s: %.*s\n",
                             app->session.role == DEMO_ROLE_LAPTOP ? "kv260" : "laptop", (int)f->length,
                             (const char *)f->data);
        demo_sequence_text(f->sequence, sequence);
        demo_event("chat.delivered", "seq=%s bytes=%zu plaintext_not_logged", sequence, f->length);
        return demo_app_send(app, DEMO_ACK, &ok, 1);
    case DEMO_ACK:
        /* While a chat waits, the ACK is its receipt; otherwise it belongs to a file. */
        return app->chat_pending ? chat_receipt(app, f) : demo_transfer_handle(&app->transfer, f);
    case DEMO_CLOSE:
        if (f->length) {
            return -1;
        }
        demo_terminal_puts("[INFO] Peer closed the session. Restart both endpoints for a new session.");
        return 1;
    case DEMO_HEARTBEAT:
        return f->length ? -1 : 0;
    case DEMO_OFFER:
        /* Keeps the one-byte ACK unambiguous: no file while a chat waits. */
        if (app->chat_pending) {
            return demo_app_send(app, DEMO_ACK, &refused, 1);
        }
        return demo_transfer_handle(&app->transfer, f);
    default:
        return demo_transfer_handle(&app->transfer, f);
    }
}

/* Reports a rejected record. Returns -1 when the session must end. */
static int reject_record(struct demo_app *app, int result, const uint8_t *wire)
{
    if (result == DEMO_DECODE_AUTH) {
        demo_terminal_printf(stderr, "[AUTH] REJECTED: authentication failed; no plaintext released.\n");
    }
    else if (memcmp(wire + 4, app->session.rx_seq, DEMO_SEQUENCE_BYTES) < 0) {
        demo_terminal_printf(stderr, "[REPLAY] REJECTED: sequence already accepted; no plaintext released.\n");
    }
    else {
        demo_terminal_printf(stderr, "[ORDER] REJECTED: unexpected sequence; no plaintext released.\n");
    }
    /* Any rejection during a file transfer, or too many in a row, is fatal. */
    if (++app->rejections > MAX_REJECTIONS || app->transfer.state != DEMO_IDLE) {
        return -1;
    }
    return 0;
}

/* Reads available link bytes. Never waits for a whole record: one read
 * fills at most the current header or body. Returns 1 when the peer closed. */
static int receive_bytes(struct demo_app *app)
{
    struct demo_decoder *d = &app->decoder;
    struct demo_frame    frame;
    ssize_t              n;
    int                  result;

    if (!d->target) {
        d->target = DEMO_HEADER;
    }
    n = read(app->fd, d->wire + d->used, d->target - d->used);
    if (n < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) {
        return 0;
    }
    if (n <= 0) {
        demo_terminal_printf(stderr, "[ERROR] Link disconnected.\n");
        demo_event("link.disconnected", "read EOF or transport error; incomplete data discarded");
        return -1;
    }
    if (!d->used) {
        d->started = demo_now();
    }
    d->used += (size_t)n;
    if (d->used != d->target) {
        return 0;
    }
    if (d->target == DEMO_HEADER) {
        /* The header gives the body length; it is checked before any body is read. */
        if (demo_header_length(d->wire, &d->target)) {
            demo_terminal_printf(stderr, "[ERROR] Invalid/oversized frame header; ending session.\n");
            demo_event("frame.invalid_header", "ending session before body processing");
            return -1;
        }
        demo_event("link.header", "type=%u body_and_tag_bytes=%zu", (unsigned)(d->wire[1] >> 1),
                   d->target - DEMO_HEADER);
        return 0;
    }
    result    = demo_decode(&app->session, d->wire, d->target, &frame);
    d->used   = 0;
    d->target = 0;
    if (result == DEMO_DECODE_AUTH || result == DEMO_DECODE_SEQUENCE) {
        return reject_record(app, result, d->wire);
    }
    if (result) {
        demo_terminal_printf(stderr, "[ERROR] Fatal frame or AEAD backend error.\n");
        return -1;
    }
    app->last_rx    = demo_now();
    app->rejections = 0;
    result          = handle_frame(app, &frame);
    OPENSSL_cleanse(&frame, sizeof(frame));
    return result;
}

/* --- Event loop ----------------------------------------------------------- */

static int send_close(struct demo_app *app)
{
    demo_terminal_submit();
    if (demo_app_send(app, DEMO_CLOSE, NULL, 0)) {
        return -1;
    }
    app->closing = 1;
    return 0;
}

/* Stops for job control (Ctrl-Z) with the terminal restored, then resumes. */
static int suspend_terminal(const struct demo_line *line)
{
    struct sigaction action = {0};

    demo_terminal_finish();
    action.sa_handler = SIG_DFL;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGTSTP, &action, NULL) || raise(SIGTSTP)) {
        return -1;
    }
    action.sa_handler = on_suspend;
    if (sigaction(SIGTSTP, &action, NULL) || demo_terminal_start() < 0) {
        return -1;
    }
    demo_terminal_resume(line->text, line->used, line->cursor);
    return 0;
}

/* Handles one completed input line. Returns -1 on a fatal error. */
static int submit_line(struct demo_app *app, struct demo_line *line, enum demo_line_event event)
{
    int result = 0;

    demo_terminal_update(line->text, line->used, line->cursor);
    demo_terminal_submit();
    if (event == DEMO_LINE_DISCARDED) {
        demo_terminal_puts("[ERROR] Input line discarded: too long or contains NUL.");
    }
    else {
        result = run_command(app, line->text);
        if (result < 0) {
            return -1;
        }
        if (result > 0) {
            app->closing = 1;
            return 0;
        }
    }
    demo_line_reset(line);
    demo_terminal_resume(line->text, line->used, line->cursor);
    return 0;
}

static int read_input(struct demo_app *app, struct demo_line *line)
{
    char    bytes[1024];
    ssize_t n           = read(STDIN_FILENO, bytes, sizeof(bytes));
    int     interactive = demo_terminal_active();
    ssize_t i;

    if (n == 0 && send_close(app)) {
        return -1;
    }
    if (n < 0 && errno != EINTR && errno != EAGAIN) {
        return -1;
    }
    for (i = 0; i < n && !app->closing; ++i) {
        enum demo_line_event event = demo_line_feed(line, (unsigned char)bytes[i], interactive);

        if (event == DEMO_LINE_END) {
            return send_close(app);
        }
        if ((event == DEMO_LINE_SUBMIT || event == DEMO_LINE_DISCARDED) && submit_line(app, line, event)) {
            return -1;
        }
    }
    if (!app->closing) {
        demo_terminal_update(line->text, line->used, line->cursor);
    }
    return 0;
}

/* Returns 1 when a send, partial record, peer, receipt or file deadline passed. */
static int deadline_passed(const struct demo_app *app, uint64_t now)
{
    unsigned timeout = app->session.timeout_ms;

    return (app->decoder.used && now - app->decoder.started >= timeout) ||
           (app->send_count && now - app->sends[app->send_head].queued_at >= timeout) ||
           now - app->last_rx >= PEER_TIMEOUT_MS || (app->chat_pending && now - app->chat_started >= PEER_TIMEOUT_MS) ||
           (app->transfer.state != DEMO_IDLE && now - app->transfer.progressed >= PEER_TIMEOUT_MS);
}

/* Returns 0 on a clean end, -1 on error. */
static int event_loop(struct demo_app *app)
{
    struct demo_line line = {0};

    app->last_rx = app->last_heartbeat = demo_now();
    while (!interrupted) {
        struct pollfd fds[2] = {
            {app->fd, (short)((app->closing ? 0 : POLLIN) | (app->send_count ? POLLOUT : 0)), 0},
            {app->closing ? -1 : STDIN_FILENO, POLLIN, 0},
        };
        uint64_t now;
        int      result;

        if (suspend_requested) {
            suspend_requested = 0;
            if (suspend_terminal(&line)) {
                return -1;
            }
        }
        if (redraw_requested) {
            redraw_requested = 0;
            demo_terminal_update(line.text, line.used, line.cursor);
        }
        if (poll(fds, 2, POLL_MS) < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        if (!app->closing && (fds[0].revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL))) {
            result = receive_bytes(app);
            if (result) {
                return result < 0 ? -1 : 0;
            }
        }
        else if (app->closing && (fds[0].revents & (POLLHUP | POLLERR | POLLNVAL))) {
            demo_terminal_printf(stderr, "[ERROR] Link closed while sending.\n");
            return -1;
        }
        if (app->send_count && (fds[0].revents & POLLOUT) && flush_send(app)) {
            return -1;
        }
        if ((fds[1].revents & (POLLIN | POLLHUP)) && read_input(app, &line)) {
            return -1;
        }

        now = demo_now();
        if (app->closing && !app->send_count) {
            return 0;
        }
        if (deadline_passed(app, now)) {
            demo_terminal_printf(stderr,
                                 "[ERROR] Session timeout (send, partial frame, peer, receipt or file progress).\n");
            demo_event("session.timeout", "send/partial_frame/peer/receipt/file progress deadline");
            return -1;
        }
        if (!app->closing && now - app->last_heartbeat >= HEARTBEAT_MS) {
            if (demo_app_send(app, DEMO_HEARTBEAT, NULL, 0)) {
                return -1;
            }
            app->last_heartbeat = now;
        }
    }
    demo_terminal_puts("[INFO] Interrupted; ending session.");
    return 0;
}

int demo_app_run(struct demo_app *app)
{
    struct sigaction action = {0};
    struct sigaction previous_suspend;
    struct sigaction previous_resize;
    int              handlers_installed = 0;
    int              result;

    help();
    demo_terminal_set_role(app->session.role);
    if (demo_terminal_start() < 0) {
        demo_terminal_printf(stderr, "[ERROR] Cannot configure interactive terminal.\n");
        return -1;
    }
    if (demo_terminal_active()) {
        action.sa_handler = on_suspend;
        sigemptyset(&action.sa_mask);
        if (sigaction(SIGTSTP, &action, &previous_suspend)) {
            demo_terminal_finish();
            return -1;
        }
        action.sa_handler = on_resize;
        if (sigaction(SIGWINCH, &action, &previous_resize)) {
            sigaction(SIGTSTP, &previous_suspend, NULL);
            demo_terminal_finish();
            return -1;
        }
        handlers_installed = 1;
    }
    demo_terminal_resume("", 0, 0);
    result = event_loop(app);
    demo_terminal_finish();
    if (handlers_installed) {
        sigaction(SIGTSTP, &previous_suspend, NULL);
        sigaction(SIGWINCH, &previous_resize, NULL);
    }
    return result;
}
