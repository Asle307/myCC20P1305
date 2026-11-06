#define _POSIX_C_SOURCE 200809L

#include "transfer.h"

#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include <openssl/rand.h>

#include "events.h"
#include "terminal.h"

#define OFFER_HEADER  8 /* u64 total size before the file name */
#define PROGRESS_STEP 5 /* print progress every 5 percent */

int demo_safe_name(const uint8_t *name, size_t length)
{
    size_t i;

    if (!length || length > DEMO_NAME_LIMIT || name[0] == '.') {
        return 0;
    }
    for (i = 0; i < length; ++i) {
        uint8_t c = name[i];

        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' ||
              c == '.')) {
            return 0;
        }
    }
    return 1;
}

/* Closes the file, deletes an unpublished temporary file and returns to idle. */
static void reset_file(struct demo_transfer *t)
{
    if (t->file >= 0) {
        close(t->file);
    }
    if (t->temporary[0] && unlinkat(t->directory, t->temporary, 0) && errno != ENOENT) {
        demo_terminal_printf(stderr, "[ERROR] Incomplete temporary file removal failed: %s\n", strerror(errno));
    }
    t->file         = -1;
    t->temporary[0] = 0;
    t->state        = DEMO_IDLE;
    t->count        = 0;
    t->size         = 0;
    t->last_percent = 0;
}

int demo_transfer_init(struct demo_transfer *t, const char *directory, demo_send_fn send, void *context)
{
    struct stat st;

    memset(t, 0, sizeof(*t));
    t->file      = -1;
    t->send      = send;
    t->context   = context;
    t->directory = open(directory, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (t->directory < 0) {
        return -1;
    }
    if (fstat(t->directory, &st) || st.st_uid != geteuid() || (st.st_mode & 022)) {
        demo_terminal_printf(stderr,
                             "[ERROR] Receive directory must be owned by this user and not group/world writable\n");
        demo_transfer_clear(t);
        return -1;
    }
    return 0;
}

void demo_transfer_clear(struct demo_transfer *t)
{
    reset_file(t);
    if (t->directory >= 0) {
        close(t->directory);
    }
    t->directory = -1;
}

/* Prints progress at the start, the end and every PROGRESS_STEP percent. */
static void progress(struct demo_transfer *t, const char *verb)
{
    unsigned percent = t->size ? (unsigned)(t->count * 100 / t->size) : 100;

    t->progressed = demo_now();
    if (t->count && t->count != t->size && percent < t->last_percent + PROGRESS_STEP) {
        return;
    }
    demo_terminal_printf(stdout, "[FILE] %s %s: %" PRIu64 "/%" PRIu64 " bytes (%u%%)\n", verb, t->name, t->count,
                         t->size, percent);
    demo_event("file.progress", "phase=%s bytes=%" PRIu64 " total=%" PRIu64 " percent=%u", verb, t->count, t->size,
               percent);
    t->last_percent = percent;
}

/* --- Sending -------------------------------------------------------------- */

int demo_transfer_offer(struct demo_transfer *t, const char *path)
{
    uint8_t     offer[OFFER_HEADER + DEMO_NAME_LIMIT];
    struct stat st;
    const char *name = strrchr(path, '/');

    name = name ? name + 1 : path;
    if (t->state != DEMO_IDLE) {
        demo_terminal_puts("[WAIT] File transfer busy; try again after completion.");
        return 1;
    }
    if (!demo_safe_name((const uint8_t *)name, strlen(name))) {
        demo_terminal_puts(
            "[ERROR] Unsafe filename: use 1..128 ASCII letters, digits, dot, dash or underscore; no leading dot.");
        return 1;
    }
    /* The size is a snapshot; a file that later grows or shrinks is refused. */
    t->file = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (t->file < 0 || fstat(t->file, &st) || !S_ISREG(st.st_mode) || st.st_size < 0) {
        demo_terminal_puts("[ERROR] Cannot send file: require a readable regular file, without a final symlink.");
        reset_file(t);
        return 1;
    }
    if ((uint64_t)st.st_size > DEMO_FILE_LIMIT) {
        demo_terminal_printf(stdout, "[ERROR] File too large: %" PRIu64 " bytes exceeds the %u-byte (1 MiB) limit.\n",
                             (uint64_t)st.st_size, (unsigned)DEMO_FILE_LIMIT);
        reset_file(t);
        return 1;
    }
    strcpy(t->name, name);
    t->size  = (uint64_t)st.st_size;
    t->count = 0;
    t->state = DEMO_TX_OFFER;
    demo_put64(offer, t->size);
    memcpy(offer + OFFER_HEADER, name, strlen(name));
    progress(t, "Offering");
    return t->send(t->context, DEMO_OFFER, offer, OFFER_HEADER + strlen(name));
}

/* Reads exactly length bytes of the source file. */
static int read_source(struct demo_transfer *t, uint8_t *buffer, size_t length)
{
    while (length) {
        ssize_t count = read(t->file, buffer, length);

        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0 || (size_t)count > length) {
            demo_terminal_printf(stderr, "[ERROR] Source file truncated or unreadable\n");
            return -1;
        }
        buffer += count;
        length -= (size_t)count;
    }
    return 0;
}

/* Sends END once every byte has gone out, after checking the file did not grow. */
static int send_end(struct demo_transfer *t)
{
    uint8_t buffer[8];
    ssize_t extra;

    do {
        extra = read(t->file, buffer, 1);
    } while (extra < 0 && errno == EINTR);
    if (extra != 0) {
        demo_terminal_printf(stderr, "[ERROR] Source file changed size during transfer\n");
        return -1;
    }
    demo_put64(buffer, t->count);
    t->state = DEMO_TX_COMPLETE;
    return t->send(t->context, DEMO_END, buffer, sizeof(buffer));
}

/* Sends the next CHUNK, or END when the whole file has been sent. */
static int send_next(struct demo_transfer *t)
{
    uint8_t buffer[DEMO_CHUNK];
    size_t  length;

    if (t->count > t->size) {
        return -1;
    }
    length = (size_t)(t->size - t->count);
    if (length > sizeof(buffer)) {
        length = sizeof(buffer);
    }
    if (!length) {
        return send_end(t);
    }
    if (read_source(t, buffer, length)) {
        return -1;
    }
    t->count += length;
    t->state      = DEMO_TX_ACK;
    t->progressed = demo_now();
    return t->send(t->context, DEMO_CHUNK_DATA, buffer, length);
}

/* An ACK for our OFFER, CHUNK or END. */
static int handle_ack(struct demo_transfer *t, const struct demo_frame *f)
{
    if (f->length != 1 || f->data[0] > DEMO_ACK_REFUSED) {
        return -1;
    }
    if (t->state == DEMO_TX_OFFER && f->data[0] == DEMO_ACK_REFUSED) {
        demo_terminal_puts("[REJECT] Peer refused file (busy, unsafe name, size, or existing destination).");
        reset_file(t);
        return 0;
    }
    if (f->data[0] != DEMO_ACK_OK) {
        return -1;
    }
    switch (t->state) {
    case DEMO_TX_OFFER:
        return send_next(t);
    case DEMO_TX_ACK:
        progress(t, "Sent");
        return send_next(t);
    case DEMO_TX_COMPLETE:
        demo_event("file.complete", "bytes=%" PRIu64 " peer_confirmed=1", t->size);
        demo_terminal_printf(stdout, "[OK] File delivered: %s (%" PRIu64 " bytes, peer confirmed)\n", t->name, t->size);
        reset_file(t);
        return 0;
    default:
        return -1;
    }
}

/* --- Receiving ------------------------------------------------------------ */

static int send_ack(struct demo_transfer *t, uint8_t status)
{
    return t->send(t->context, DEMO_ACK, &status, 1);
}

static int refuse(struct demo_transfer *t)
{
    demo_event("file.refused", "incoming offer refused; filenames not logged");
    return send_ack(t, DEMO_ACK_REFUSED);
}

/* Creates a random hidden temporary name (".demo-" + 24 hex digits) and the
 * file itself with O_EXCL, relative to the pinned receive directory. */
static int create_temporary(struct demo_transfer *t)
{
    static const char prefix[] = ".demo-";
    uint8_t           random[12];
    size_t            i;

    if (RAND_bytes(random, sizeof(random)) != 1) {
        return -1;
    }
    memcpy(t->temporary, prefix, sizeof(prefix) - 1);
    for (i = 0; i < sizeof(random); ++i) {
        snprintf(t->temporary + sizeof(prefix) - 1 + i * 2, 3, "%02x", random[i]);
    }
    t->file = openat(t->directory, t->temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (t->file < 0) {
        /* Never unlink a temporary name that this process did not create. */
        t->temporary[0] = 0;
        return -1;
    }
    return 0;
}

static int receive_offer(struct demo_transfer *t, const struct demo_frame *f)
{
    struct stat st;
    size_t      name_length = f->length - OFFER_HEADER;

    if (f->length <= OFFER_HEADER || f->length > OFFER_HEADER + DEMO_NAME_LIMIT) {
        return -1;
    }
    if (t->state != DEMO_IDLE) {
        return refuse(t); /* Simultaneous offers are both refused, without deadlock. */
    }
    if (demo_get64(f->data) > DEMO_FILE_LIMIT) {
        demo_terminal_puts("[REJECT] Refused oversized file: exceeds the 1 MiB limit.");
        return refuse(t);
    }
    if (!demo_safe_name(f->data + OFFER_HEADER, name_length)) {
        demo_terminal_puts("[REJECT] Refused unsafe filename.");
        return refuse(t);
    }
    memcpy(t->name, f->data + OFFER_HEADER, name_length);
    t->name[name_length] = 0;
    if (!fstatat(t->directory, t->name, &st, AT_SYMLINK_NOFOLLOW) || errno != ENOENT) {
        demo_terminal_puts("[REJECT] Refused file: destination already exists or cannot be checked.");
        return refuse(t);
    }
    if (create_temporary(t)) {
        return -1;
    }
    t->state = DEMO_RX;
    t->size  = demo_get64(f->data);
    t->count = 0;
    progress(t, "Receiving");
    return send_ack(t, DEMO_ACK_OK);
}

static int receive_chunk(struct demo_transfer *t, const struct demo_frame *f)
{
    size_t offset = 0;

    if (t->state != DEMO_RX || !f->length || f->length > t->size - t->count) {
        return -1;
    }
    while (offset < f->length) {
        ssize_t n = write(t->file, f->data + offset, f->length - offset);

        if (n < 0 && errno == EINTR) {
            continue;
        }
        if (n <= 0) {
            return -1;
        }
        offset += (size_t)n;
    }
    t->count += f->length;
    progress(t, "Receiving");
    return send_ack(t, DEMO_ACK_OK);
}

/* END must confirm the advertised and received sizes. The file is then
 * published atomically: linkat refuses a destination that appeared
 * meanwhile, so nothing is ever overwritten. */
static int receive_end(struct demo_transfer *t, const struct demo_frame *f)
{
    if (t->state != DEMO_RX || f->length != 8 || demo_get64(f->data) != t->size || t->count != t->size ||
        fsync(t->file)) {
        return -1;
    }
    if (close(t->file)) {
        t->file = -1;
        return -1;
    }
    t->file = -1;
    if (linkat(t->directory, t->temporary, t->directory, t->name, 0) || unlinkat(t->directory, t->temporary, 0)) {
        return -1;
    }
    t->temporary[0] = 0;
    if (fsync(t->directory)) {
        return -1;
    }
    demo_event("file.published", "bytes=%" PRIu64 " authenticated_end=1 no_overwrite=1", t->count);
    demo_terminal_printf(stdout, "[OK] File received: %s (%" PRIu64 " bytes, authenticated)\n", t->name, t->count);
    reset_file(t);
    return send_ack(t, DEMO_ACK_OK);
}

int demo_transfer_handle(struct demo_transfer *t, const struct demo_frame *f)
{
    switch (f->type) {
    case DEMO_OFFER:
        return receive_offer(t, f);
    case DEMO_ACK:
        return handle_ack(t, f);
    case DEMO_CHUNK_DATA:
        return receive_chunk(t, f);
    case DEMO_END:
        return receive_end(t, f);
    default:
        return -1;
    }
}
