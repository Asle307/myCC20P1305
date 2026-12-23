#define _POSIX_C_SOURCE 200809L
#include "de10s.h"
#include <err.h>
#include <fcntl.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define LWH2F_BASE 0xff200000u
#define DDR_BASE   0x3fe00000u
#define SRC_OFF    0x1000u
#define DST_OFF    0x100000u
#define IP(off)    regs[(off) / 4]

enum { CTRL = 0, STATUS = 4, KEY = 0x10, TAG = 0x50 };
enum { BUSY = 1, DONE = 2, AUTH = 4, DMA_ERR = 8 };
enum { START = 1, CLEAR = 2 };

struct desc {
    uint32_t aad_len, msg_len, flags, rsvd;
    uint32_t nonce[3], rsvd2;
    uint32_t tag[4];
};

static volatile uint32_t *regs;
static volatile struct desc *desc;
static volatile uint8_t *src, *dst;
static unsigned msg_len;

static void *map_phys(off_t phys, size_t size) {
    int fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (fd < 0) err(1, "/dev/mem");
    void *ptr = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, phys);
    if (ptr == MAP_FAILED) err(1, "mmap 0x%lx", (unsigned long)phys);
    close(fd);
    return ptr;
}

static uint64_t now_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000ULL + (uint64_t)t.tv_nsec;
}

#define DSB() __asm__ volatile("dsb sy" ::: "memory")

void de10s_init(void) {
    uint8_t *ddr = map_phys((off_t)DDR_BASE, 2u * DST_OFF);
    regs = map_phys((off_t)LWH2F_BASE, 0x1000u);
    desc = (volatile struct desc *)ddr;
    src  = ddr + SRC_OFF;
    dst  = ddr + DST_OFF;

    if (IP(STATUS) & BUSY) errx(1, "DMA busy; buffers not safe to reuse");
    desc->rsvd = desc->rsvd2 = 0;
}

void de10s_key(const uint8_t key[32]) {
    uint32_t w[8];
    memcpy(w, key, sizeof(w));
    for (int i = 0; i < 8; i++) IP(KEY + 4 * i) = w[i];
}

void de10s_load(const uint8_t *aad, unsigned n, const uint8_t *msg, unsigned len) {
    if (n > DST_OFF - SRC_OFF) errx(1, "AAD too large");
    unsigned off = (n + 15u) & ~15u;
    if (len > DST_OFF - SRC_OFF - off) errx(1, "packet exceeds DMA buffer");
    for (unsigned i = 0; i < n; i++) src[i] = aad[i];
    for (unsigned i = 0; i < len; i++) src[off + i] = msg[i];
    desc->aad_len = n;
    desc->msg_len = len;
    msg_len = len;
}

int de10s_run(struct packet *p, int decrypt, uint8_t *out) {
    uint64_t t0 = now_ns();
    desc->flags = decrypt ? 1u : 0u;
    for (int i = 0; i < 3; i++) desc->nonce[i] = p->nonce[i];
    for (int i = 0; i < 4; i++) desc->tag[i]   = decrypt ? p->tag[i] : 0u;
    DSB();

    IP(CTRL) = START;
    DSB();
    p->write_ns = now_ns() - t0;

    uint32_t st;
    int timed_out = 0;
    while (!((st = IP(STATUS)) & DONE)) {
        if (now_ns() - t0 <= 1000000000ULL) continue;
        timed_out = 1;
        IP(CTRL) = CLEAR;
        DSB();
        while ((st = IP(STATUS)) & BUSY) {
            if (now_ns() - t0 > 2000000000ULL)
                errx(1, "DMA drain timeout; do not reuse DDR, STATUS=%x", st);
        }
        break;
    }
    DSB();
    p->total_ns = now_ns() - t0;

    if (timed_out || (st & DMA_ERR) || !(st & AUTH)) {
        for (unsigned i = 0; i < msg_len; i++) dst[i] = 0;
        DSB();
        if (timed_out || (st & DMA_ERR)) {
            IP(CTRL) = CLEAR;
            DSB();
            errx(1, "%s STATUS=%x", timed_out ? "timeout" : "DMA error", st);
        }
        return 0;
    }
    if (out) {
        for (unsigned i = 0; i < msg_len; i++) out[i] = dst[i];
        if (!decrypt)
            for (int i = 0; i < 4; i++) p->tag[i] = IP(TAG + 4 * i);
    }
    return 1;
}
