#define _POSIX_C_SOURCE 200809L

/* Shared Linux UIO transport for the 16-register AEAD AXI4-Lite peripheral.
 * Same UIO mmap boundary as VJU_SoC, with no DMA or Xilinx BSP dependency.
 * Only one process may own the peripheral at a time. */

#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "aead_uio_internal.h"

/* Errors go to stderr; inside the demo they use its status line format. */
#ifdef DEMO_TERMINAL
#include "demo/terminal.h"
#define report(...) demo_terminal_printf(stderr, __VA_ARGS__)
#else
#define report(...) fprintf(stderr, __VA_ARGS__)
#endif

#define TAG_BYTES 16
#define TAG_WORDS (TAG_BYTES / 4)

/* --- Time and register access --------------------------------------------- */

uint64_t aead_uio_nanoseconds(void)
{
    struct timespec now;

    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0) {
        report("[ERROR] clock_gettime: %s\n", strerror(errno));
        exit(2);
    }
    return (uint64_t)now.tv_sec * UINT64_C(1000000000) + (uint64_t)now.tv_nsec;
}

static uint64_t milliseconds(void)
{
    return aead_uio_nanoseconds() / UINT64_C(1000000);
}

static void wait_for_progress(void)
{
    const struct timespec delay = {0, 1000000};

    nanosleep(&delay, NULL);
}

static uint32_t read_register(void *context, unsigned offset)
{
    volatile uint32_t *registers = context;
    uint32_t           value     = registers[offset / 4];

    __sync_synchronize();
    return value;
}

static void write_register(void *context, unsigned offset, uint32_t value)
{
    volatile uint32_t *registers = context;

    registers[offset / 4] = value;
    /* ARM Device-MMIO accesses must not reorder INPUT_DATA behind PUSH. */
    __sync_synchronize();
}

/* --- Word packing: little-endian bytes into 32-bit register words ----------- */

static uint32_t pack_word(const uint8_t *bytes, size_t count)
{
    uint32_t value = 0;
    size_t   index;

    for (index = 0; index < count; ++index) {
        value |= (uint32_t)bytes[index] << (8 * index);
    }
    return value;
}

size_t aead_uio_words(size_t count)
{
    return (count + 3) / 4;
}

/* An empty input section still takes one word, marked with zero valid bytes. */
size_t aead_uio_section_words(size_t count)
{
    return count == 0 ? 1 : aead_uio_words(count);
}

/* Input order: AAD, payload, then (decrypt only) the received tag. */
static void input_word(const struct test_case *test, size_t index, uint32_t *data, uint32_t *control)
{
    const uint8_t *bytes;
    size_t         length;
    size_t         offset;
    size_t         count;

    *control = 0;
    if (index < aead_uio_section_words(test->aad_bytes)) {
        bytes    = test->aad;
        length   = test->aad_bytes;
        *control = IS_AAD;
    }
    else {
        index -= aead_uio_section_words(test->aad_bytes);
        if (index < aead_uio_section_words(test->payload_bytes)) {
            bytes  = test->input;
            length = test->payload_bytes;
        }
        else {
            index -= aead_uio_section_words(test->payload_bytes);
            bytes  = test->tag;
            length = TAG_BYTES;
        }
    }
    offset = index * 4;
    count  = length > offset ? length - offset : 0;
    if (count > 4) {
        count = 4;
    }
    *data = count == 0 ? 0 : pack_word(bytes + offset, count);
    *control |= PUSH | (uint32_t)count | (offset + count == length ? LAST : 0);
}

/* Output order: payload, then (encrypt only) the computed tag. */
static void expected_word(const struct test_case *test, size_t index, uint32_t *data, uint32_t *metadata)
{
    const uint8_t *bytes  = test->expected;
    size_t         length = test->payload_bytes;
    size_t         offset;
    size_t         count;

    *metadata = META_VALID;
    if (index >= aead_uio_words(length)) {
        index -= aead_uio_words(length);
        bytes  = test->tag;
        length = TAG_BYTES;
        *metadata |= IS_TAG;
    }
    offset = index * 4;
    count  = length - offset;
    if (count > 4) {
        count = 4;
    }
    if (data != NULL) {
        *data = bytes ? pack_word(bytes + offset, count) : 0;
    }
    *metadata |= (uint32_t)count | (offset + count == length ? LAST : 0);
}

/* --- One operation, step by step ------------------------------------------ */

/* State of one AEAD operation. Diagnostics compare output with the fixture;
 * the public API captures it privately instead and publishes it only after
 * completion and (for decrypt) successful authentication. */
struct transfer {
    const struct io        *bus;
    const struct test_case *test;
    uint8_t                *capture; /* NULL: compare with test->expected */
    uint8_t                *capture_tag;
    bool                   *auth_failed; /* NULL: a bad tag is a plain failure */
    aead_uio_trace_fn       trace;
    void                   *trace_context;

    size_t   sent;     /* input words pushed */
    size_t   received; /* output words popped */
    size_t   input_count;
    size_t   output_count;
    uint32_t status; /* last STATUS value read over the bus */
    uint64_t deadline;
};

static void notify(const struct transfer *t, const char *phase)
{
    if (t->trace) {
        t->trace(t->trace_context, phase, t->status, t->sent, t->received);
    }
}

static uint32_t read_status(struct transfer *t)
{
    t->status = t->bus->read(t->bus->context, STATUS);
    return t->status;
}

/* Waits for START_READY. Never aborts a session another client left busy. */
static int wait_start_ready(struct transfer *t)
{
    for (;;) {
        read_status(t);
        if (t->status & ERROR) {
            report("[ERROR] FAIL %s: sticky ERROR before START (STATUS=0x%08" PRIx32 ")\n", t->test->name, t->status);
            return -1;
        }
        if (t->status & READY) {
            return 0;
        }
        if (milliseconds() >= t->deadline) {
            report("[ERROR] FAIL %s: timeout waiting for START_READY (STATUS=0x%08" PRIx32 ")\n", t->test->name,
                   t->status);
            return -1;
        }
        wait_for_progress();
    }
}

static void load_key_and_nonce(const struct transfer *t)
{
    unsigned index;

    for (index = 0; index < 8; ++index) {
        t->bus->write(t->bus->context, KEY0 + index * 4, pack_word(t->test->key + index * 4, 4));
    }
    for (index = 0; index < 3; ++index) {
        t->bus->write(t->bus->context, NONCE0 + index * 4, pack_word(t->test->nonce + index * 4, 4));
    }
}

/* --pause: lets an ILA be armed before START. */
static int pause_before_start(const struct transfer *t)
{
    int character;

    printf("%s ready. Arm ILA, then press Enter to issue START...", t->test->name);
    fflush(stdout);
    do {
        character = getchar();
        if (character == EOF) {
            report("\nCancelled before START.\n");
            return -1;
        }
    } while (character != '\n');
    return 0;
}

/* Stores one popped output word in the private capture buffers. */
static void capture_word(struct transfer *t, uint32_t value, uint32_t metadata)
{
    size_t   byte;
    size_t   offset      = t->received * 4;
    uint8_t *destination = t->capture;

    if (metadata & IS_TAG) {
        destination = t->capture_tag;
        offset      = (t->received - aead_uio_words(t->test->payload_bytes)) * 4;
    }
    for (byte = 0; byte < (metadata & 7u); ++byte) {
        destination[offset + byte] = (uint8_t)(value >> (8 * byte));
    }
}

/* Pops one output word if available. Returns 1 on progress, 0 if none, -1 on error. */
static int drain_output(struct transfer *t)
{
    const struct test_case *test = t->test;
    uint32_t                value;
    uint32_t                metadata;
    uint32_t                expected = 0;
    uint32_t                expected_metadata;

    if (!(t->status & OUTPUT_VALID)) {
        return 0;
    }
    metadata = t->bus->read(t->bus->context, OUTPUT_META);
    value    = t->bus->read(t->bus->context, OUTPUT_DATA);
    if (t->received >= t->output_count) {
        report("[ERROR] FAIL %s: extra output word\n", test->name);
        return -1;
    }
    /* Capture mode has no expected data, and an encrypt tag is output only:
     * it must not be read from the caller's buffer before completion. */
    expected_word(test, t->received, t->capture == NULL ? &expected : NULL, &expected_metadata);
    if ((t->capture == NULL && value != expected) || metadata != expected_metadata) {
        if (t->capture != NULL) {
            /* Captured data can be unauthenticated plaintext: never print it. */
            report("[ERROR] FAIL %s: output metadata at word %zu: %08" PRIx32 "/%08" PRIx32 " (actual/expected)\n",
                   test->name, t->received, metadata, expected_metadata);
        }
        else {
            report("[ERROR] FAIL %s: output word %zu, data %08" PRIx32 "/%08" PRIx32 ", metadata %08" PRIx32
                   "/%08" PRIx32 " (actual/expected)\n",
                   test->name, t->received, value, expected, metadata, expected_metadata);
        }
        return -1;
    }
    if (t->capture != NULL) {
        capture_word(t, value, metadata);
    }
    t->bus->write(t->bus->context, STREAM_CTRL, POP);
    ++t->received;
    if (t->received == aead_uio_words(test->payload_bytes) && test->payload_bytes) {
        notify(t, "payload_staged_private");
    }
    if (test->encrypt && t->received == t->output_count) {
        notify(t, "tag_staged");
    }
    return 1;
}

/* Pushes one input word if the wrapper slot is free. Returns 1 on progress. */
static int push_input(struct transfer *t)
{
    const struct test_case *test = t->test;
    size_t                  aad_words;
    uint32_t                value;
    uint32_t                control;

    if (!(t->status & INPUT_FREE) || t->sent >= t->input_count) {
        return 0;
    }
    input_word(test, t->sent, &value, &control);
    t->bus->write(t->bus->context, INPUT_DATA, value);
    t->bus->write(t->bus->context, STREAM_CTRL, control);
    ++t->sent;
    aad_words = aead_uio_section_words(test->aad_bytes);
    if (t->sent == aad_words) {
        notify(t, "aad_queued");
    }
    if (t->sent == aad_words + aead_uio_section_words(test->payload_bytes)) {
        notify(t, "payload_queued");
    }
    if (!test->encrypt && t->sent == t->input_count) {
        notify(t, "received_tag_queued");
    }
    return 1;
}

/* Checks completion once DONE is set. Returns 1 when the operation finished
 * correctly, 0 while DONE is not set, -1 on failure (including a bad tag). */
static int check_done(struct transfer *t, bool quiet)
{
    const struct test_case *test     = t->test;
    bool                    complete = t->sent == t->input_count && t->received == t->output_count;

    if (!(t->status & DONE)) {
        return 0;
    }
    if (t->auth_failed && !test->encrypt && !(t->status & AUTH_OK) && complete && !(t->status & BUSY)) {
        *t->auth_failed = true;
        notify(t, "auth_rejected");
    }
    if (!complete || (t->status & BUSY) || !!(t->status & AUTH_OK) != test->auth_ok) {
        /* A complete decrypt with AUTH_OK=0 is an expected API rejection,
         * not a transport failure, so it is not reported as one. */
        if (!t->auth_failed || !*t->auth_failed) {
            report("[ERROR] FAIL %s: DONE with incomplete data or unexpected AUTH_OK "
                   "(STATUS=0x%08" PRIx32 ", sent=%zu/%zu, received=%zu/%zu)\n",
                   test->name, t->status, t->sent, t->input_count, t->received, t->output_count);
        }
        return -1;
    }
    /* Confirm the final state is held: idle, done, nothing pending. */
    read_status(t);
    if ((t->status & (READY | DONE)) != (READY | DONE) || (t->status & (BUSY | OUTPUT_VALID | ERROR)) ||
        !!(t->status & AUTH_OK) != test->auth_ok) {
        report("[ERROR] FAIL %s: final status not held (STATUS=0x%08" PRIx32 ")\n", test->name, t->status);
        return -1;
    }
    if (!quiet) {
        printf("PASS %s: %zu payload bytes, AUTH_OK=%u\n", test->name, test->payload_bytes, (unsigned)test->auth_ok);
    }
    notify(t, "done_ready");
    return 1;
}

/* Runs one operation. Returns 0 on success, 1 on failure. A failed operation
 * that was started is aborted with SOFT_RESET. */
static int run_transfer(struct transfer *t, const struct options *options, bool quiet)
{
    const struct test_case *test    = t->test;
    bool                    started = false;
    int                     result  = 1;

    t->input_count  = aead_uio_section_words(test->aad_bytes) + aead_uio_section_words(test->payload_bytes) +
                      (test->encrypt ? 0 : TAG_WORDS);
    t->output_count = aead_uio_words(test->payload_bytes) + (test->encrypt ? TAG_WORDS : 0);
    t->deadline     = milliseconds() + options->timeout_ms;

    notify(t, "wait_ready");
    if (wait_start_ready(t)) {
        goto out;
    }
    load_key_and_nonce(t);
    notify(t, "configured");
    if (options->pause && pause_before_start(t)) {
        goto out;
    }
    t->deadline = milliseconds() + options->timeout_ms;
    t->bus->write(t->bus->context, CONTROL, START | (test->encrypt ? ENCRYPT : 0));
    started = true;
    notify(t, "start_issued");

    for (;;) {
        int drained;
        int pushed;
        int done;

        read_status(t);
        if (t->status & ERROR) {
            report("[ERROR] FAIL %s: wrapper ERROR (STATUS=0x%08" PRIx32 ")\n", test->name, t->status);
            goto out;
        }
        /* Always drain available output before queuing more input. */
        drained = drain_output(t);
        if (drained < 0) {
            goto out;
        }
        pushed = push_input(t);
        done   = check_done(t, quiet);
        if (done < 0) {
            goto out;
        }
        if (done > 0) {
            result = 0;
            break;
        }
        if (milliseconds() >= t->deadline) {
            report("[ERROR] FAIL %s: timeout (STATUS=0x%08" PRIx32 ", sent=%zu/%zu, received=%zu/%zu)\n", test->name,
                   t->status, t->sent, t->input_count, t->received, t->output_count);
            goto out;
        }
        if (!drained && !pushed) {
            wait_for_progress();
        }
    }
out:
    if (result != 0 && started) {
        t->bus->write(t->bus->context, CONTROL, SOFT_RESET | (test->encrypt ? ENCRYPT : 0));
        notify(t, "soft_reset_issued");
        if (!t->auth_failed || !*t->auth_failed) {
            report("[ERROR] UIO operation aborted with SOFT_RESET.\n");
        }
    }
    return result;
}

int aead_uio_transfer_case(const struct io *bus, const struct test_case *test, const struct options *options,
                           uint8_t *capture, uint8_t *capture_tag, bool quiet)
{
    struct transfer t = {0};

    t.bus         = bus;
    t.test        = test;
    t.capture     = capture;
    t.capture_tag = capture_tag;
    return run_transfer(&t, options, quiet);
}

int aead_uio_run_case(const struct io *bus, const struct test_case *test, const struct options *options)
{
    return aead_uio_transfer_case(bus, test, options, NULL, NULL, false);
}

/* --- Public API ----------------------------------------------------------- */

static void wipe(void *memory, size_t length)
{
    volatile uint8_t *bytes = memory;

    while (length--) {
        *bytes++ = 0;
    }
}

int aead_uio_crypt(const struct io *bus, int encrypt, const uint8_t key[32], const uint8_t nonce[12],
                   const uint8_t *aad, size_t aad_length, const uint8_t *input, size_t length, uint8_t tag[16],
                   uint8_t *out, unsigned timeout_ms)
{
    return aead_uio_crypt_traced(bus, encrypt, key, nonce, aad, aad_length, input, length, tag, out, timeout_ms, NULL,
                                 NULL);
}

int aead_uio_crypt_traced(const struct io *bus, int encrypt, const uint8_t key[32], const uint8_t nonce[12],
                          const uint8_t *aad, size_t aad_length, const uint8_t *input, size_t length, uint8_t tag[16],
                          uint8_t *out, unsigned timeout_ms, aead_uio_trace_fn trace, void *trace_context)
{
    struct options   options = {NULL, NULL, timeout_ms, false};
    struct test_case test    = {
        .name          = "AEAD API",
        .key           = key,
        .nonce         = nonce,
        .aad           = aad,
        .input         = input,
        .expected      = NULL,
        .tag           = tag,
        .aad_bytes     = aad_length,
        .payload_bytes = length,
        .encrypt       = encrypt != 0,
        .auth_ok       = encrypt == 0, /* a successful decrypt must report AUTH_OK */
    };
    struct transfer t                      = {0};
    uint8_t         private_tag[TAG_BYTES] = {0};
    uint8_t        *private_output;
    bool            auth_failed = false;
    int             result;

    if (!bus || !bus->read || !bus->write || !key || !nonce || !tag || (length && (!input || !out)) ||
        (aad_length && !aad) || length > 16777216 || aad_length > 1048576 || !timeout_ms || timeout_ms > 600000) {
        return -1;
    }
    private_output = malloc(length ? length : 1);
    if (!private_output) {
        return -1;
    }
    t.bus           = bus;
    t.test          = &test;
    t.capture       = private_output;
    t.capture_tag   = private_tag;
    t.auth_failed   = &auth_failed;
    t.trace         = trace;
    t.trace_context = trace_context;
    result          = run_transfer(&t, &options, true);
    if (!result) {
        if (length) {
            memcpy(out, private_output, length);
        }
        if (encrypt) {
            memcpy(tag, private_tag, TAG_BYTES);
        }
        if (trace) {
            trace(trace_context, "output_released", 0, 0, 0);
        }
    }
    wipe(private_output, length);
    wipe(private_tag, sizeof(private_tag));
    free(private_output);
    if (result) {
        return auth_failed ? -2 : -1;
    }
    return 0;
}

/* --- Opening the device --------------------------------------------------- */

/* Reads /sys/class/uio/uioN/maps/map0/<field> as a number. */
static int read_sysfs_number(const char *device, const char *field, uint64_t *value)
{
    char        path[256];
    char        buffer[128];
    char       *end;
    const char *name = strrchr(device, '/');
    FILE       *file;

    name = name == NULL ? device : name + 1;
    if (strncmp(name, "uio", 3) != 0 || name[3] == '\0' || strspn(name + 3, "0123456789") != strlen(name + 3)) {
        report("[ERROR] Expected /dev/uioN, got %s\n", device);
        return -1;
    }
    if (snprintf(path, sizeof(path), "/sys/class/uio/%s/maps/map0/%s", name, field) >= (int)sizeof(path)) {
        return -1;
    }
    file = fopen(path, "r");
    if (file == NULL) {
        report("[ERROR] %s: %s\n", path, strerror(errno));
        return -1;
    }
    if (fgets(buffer, sizeof(buffer), file) == NULL) {
        fclose(file);
        report("[ERROR] Cannot read %s\n", path);
        return -1;
    }
    fclose(file);
    errno  = 0;
    *value = strtoull(buffer, &end, 0);
    if (errno != 0 || end == buffer || (*end != '\n' && *end != '\0')) {
        report("[ERROR] Invalid number in %s\n", path);
        return -1;
    }
    return 0;
}

/* The manager reports its own programming state, not the PL clock or bus
 * health. Reject unconfirmed state before even opening the UIO device. */
int aead_uio_fpga_operating(FILE *state)
{
    char   value[32];
    size_t length = fread(value, 1, sizeof(value), state);

    return !ferror(state) && ((length == 10 && memcmp(value, "operating\n", 10) == 0) ||
                              (length == 9 && memcmp(value, "operating", 9) == 0));
}

static int check_fpga_operating(void)
{
    FILE *state = fopen("/sys/class/fpga_manager/fpga0/state", "r");
    int   operating;

    if (!state) {
        report("[ERROR] Cannot verify FPGA manager state; refusing UIO access.\n");
        return -1;
    }
    operating = aead_uio_fpga_operating(state);
    fclose(state);
    if (!operating) {
        report("[ERROR] FPGA manager is not operating; refusing UIO access.\n");
        return -1;
    }
    return 0;
}

/* map0 must start at the peripheral base, cover one page, with no offset. */
static int check_mapping(const char *path, long page)
{
    uint64_t base;
    uint64_t size;
    uint64_t offset;

    if (page <= 0 || read_sysfs_number(path, "addr", &base) || read_sysfs_number(path, "size", &size) ||
        read_sysfs_number(path, "offset", &offset)) {
        return -1;
    }
    if (base != UINT64_C(0xa0000000) || size < (uint64_t)page || offset) {
        report("[ERROR] UIO map0 must start at 0xA0000000, cover one page and have offset 0\n");
        return -1;
    }
    return 0;
}

int aead_uio_open(struct aead_uio_device *device, const char *path)
{
    struct stat info;
    long        page = sysconf(_SC_PAGESIZE);

    if (!device) {
        return -1;
    }
    memset(device, 0, sizeof(*device));
    device->fd = -1;
    if (!path || !path[0] || check_fpga_operating() || check_mapping(path, page)) {
        return -1;
    }
    device->fd = open(path, O_RDWR | O_SYNC | O_CLOEXEC);
    if (device->fd < 0) {
        report("[ERROR] %s: %s\n", path, strerror(errno));
        return -1;
    }
    device->owns_fd = 1;
    if (fstat(device->fd, &info) || !S_ISCHR(info.st_mode) || flock(device->fd, LOCK_EX | LOCK_NB)) {
        report("[ERROR] UIO must be an available character device\n");
        aead_uio_close(device);
        return -1;
    }
    device->mapping_size = (size_t)page;
    device->mapping      = mmap(NULL, (size_t)page, PROT_READ | PROT_WRITE, MAP_SHARED, device->fd, 0);
    if (device->mapping == MAP_FAILED) {
        device->mapping = NULL;
        report("[ERROR] UIO mmap: %s\n", strerror(errno));
        aead_uio_close(device);
        return -1;
    }
    device->bus = (struct io){read_register, write_register, device->mapping};
    return 0;
}

void aead_uio_close(struct aead_uio_device *device)
{
    if (!device) {
        return;
    }
    if (device->mapping) {
        munmap(device->mapping, device->mapping_size);
    }
    if (device->owns_fd && device->fd >= 0) {
        close(device->fd);
    }
    memset(device, 0, sizeof(*device));
    device->fd = -1;
}
