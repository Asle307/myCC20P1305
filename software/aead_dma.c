/*
 * KV260 UIO host for 128-bit KISS ChaCha20-Poly1305 AXI-DMA (VJU_SoC style)
 * Direct MMIO control of AXI-DMA Simple Mode registers (PG021):
 *   Reset -> Clear IRQ -> Run (RS=1) -> Config SA/DA/LEN -> Poll SR/ERR -> Stop (RS=0)
 *
 * Build : gcc -O2 -Wall -Wextra -o aead_dma software/aead_dma.c
 * Test  : sudo ./aead_dma                 (RFC 8439 §2.8.2 Enc -> Dec -> Tamper)
 * Bench : sudo ./aead_dma <bytes> [iters] (Throughput in MB/s & Gbps)
 */
#define _POSIX_C_SOURCE 200809L

#include <dirent.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define UIO_IP_NAME    "MY_IP"
#define UIO_DDR_NAME   "ddr_high"
#define DDR_BASE_PHYS  0x0000000800000000ULL
#define IP_MMAP_SIZE   0x00020000U   /* 128 KB: AEAD @ +0x00000, DMA @ +0x10000 */
#define DDR_MMAP_SIZE  0x00200000U   /* 2 MB: 1 MB src + 1 MB dst               */
#define DST_OFFSET     0x00100000U

/* AEAD CSR word offsets (0xA000_0000) & bit masks */
enum { AEAD_CTRL = 0, AEAD_STAT = 1, AEAD_AAD_LEN = 2, AEAD_PL_LEN = 3, AEAD_KEY0 = 4, AEAD_NONCE0 = 12 };
#define CTRL_START     (1U << 0)
#define CTRL_ENC       (1U << 1)
#define CTRL_SOFT_RST  (1U << 2)
#define STAT_DONE      (1U << 1)
#define STAT_AUTH_OK   (1U << 2)
#define STAT_ERR_FRAME (1U << 3)

/* Xilinx AXI-DMA Simple Mode word offsets (+0x10000) & PG021 bit masks */
enum { MM2S_CR = 0, MM2S_SR = 1, MM2S_SA = 6, MM2S_SA_MSB = 7, MM2S_LEN = 10,
       S2MM_CR = 12, S2MM_SR = 13, S2MM_DA = 18, S2MM_DA_MSB = 19, S2MM_LEN = 22 };
#define DMA_CR_RS       (1U << 0)      /* Run/Stop: 1=Run, 0=Stop              */
#define DMA_CR_RESET    (1U << 2)      /* Soft Reset (self-clearing)           */
#define DMA_SR_HALTED   (1U << 0)      /* Channel halted                       */
#define DMA_SR_IDLE     (1U << 1)      /* Channel idle (transfer complete)     */
#define DMA_SR_ERR_MASK (0x00000770U)  /* DMAIntErr/SlvErr/DecErr + SG errors  */
#define DMA_SR_IRQ_ALL  (0x00007000U)  /* IOC_Irq | Dly_Irq | Err_Irq (W1C)    */

static uint8_t           *ip_map, *ddr_map;
static volatile uint32_t *aead, *dma;
static volatile uint8_t  *ddr_src, *ddr_dst;

static void *map_uio(const char *target, size_t size) {
    DIR *dir = opendir("/sys/class/uio");
    if (!dir) return NULL;
    struct dirent *e;
    while ((e = readdir(dir)) != NULL) {
        if (strncmp(e->d_name, "uio", 3) != 0) continue;
        char path[512], name[64] = {0};
        snprintf(path, sizeof(path), "/sys/class/uio/%s/name", e->d_name);
        FILE *fp = fopen(path, "r");
        if (!fp) continue;
        int ok = (fgets(name, sizeof(name), fp) != NULL);
        fclose(fp);
        name[strcspn(name, "\r\n")] = '\0';
        if (!ok || strcmp(name, target) != 0) continue;
        snprintf(path, sizeof(path), "/dev/%s", e->d_name);
        closedir(dir);
        int fd = open(path, O_RDWR | O_SYNC);
        if (fd < 0) return NULL;
        void *p = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        close(fd);
        return (p == MAP_FAILED) ? NULL : p;
    }
    closedir(dir);
    return NULL;
}

static int dma_start(void) {
    int t = 1000000;
    /* 1. Reset ca 2 kenh MM2S & S2MM, cho bit RESET tu ha ve 0 */
    dma[MM2S_CR] = DMA_CR_RESET;
    dma[S2MM_CR] = DMA_CR_RESET;
    while (((dma[MM2S_CR] | dma[S2MM_CR]) & DMA_CR_RESET) && --t > 0) {}
    if (t <= 0) return -1;

    /* 2. Xoa co IRQ cu (W1C) & bat RS=1 (polling mode, tat IRQ) */
    dma[MM2S_SR] = DMA_SR_IRQ_ALL;
    dma[S2MM_SR] = DMA_SR_IRQ_ALL;
    dma[MM2S_CR] = DMA_CR_RS;
    dma[S2MM_CR] = DMA_CR_RS;

    /* 3. Xac nhan ca 2 kenh da thoat trang thai HALTED */
    t = 1000000;
    while (((dma[MM2S_SR] | dma[S2MM_SR]) & DMA_SR_HALTED) && --t > 0) {}
    return (t > 0) ? 0 : -1;
}

static void dma_stop(void) {
    int t = 1000000;
    dma[MM2S_CR] = 0U;
    dma[S2MM_CR] = 0U;
    while (((dma[MM2S_SR] & DMA_SR_HALTED) == 0U || (dma[S2MM_SR] & DMA_SR_HALTED) == 0U) && --t > 0) {}
}

static int fpga_open(void) {
    ip_map  = (uint8_t *)map_uio(UIO_IP_NAME, IP_MMAP_SIZE);
    ddr_map = (uint8_t *)map_uio(UIO_DDR_NAME, DDR_MMAP_SIZE);
    if (!ip_map || !ddr_map) return 0;
    aead    = (volatile uint32_t *)(ip_map + 0x00000U);
    dma     = (volatile uint32_t *)(ip_map + 0x10000U);
    ddr_src = (volatile uint8_t *)ddr_map;
    ddr_dst = (volatile uint8_t *)(ddr_map + DST_OFFSET);
    if (dma_start() != 0) return 0;
    aead[AEAD_CTRL] = CTRL_SOFT_RST;
    return 1;
}

static void fpga_close(void) {
    if (dma) dma_stop();
    if (ip_map)  munmap(ip_map, IP_MMAP_SIZE);
    if (ddr_map) munmap(ddr_map, DDR_MMAP_SIZE);
}

/* 64-bit aligned DDR transfer (ARM64 O_SYNC safe, avoids slow byte loops) */
static void ddr_copy64(volatile uint8_t *dst, const void *src, size_t n, int to_ddr) {
    uint8_t *host = (uint8_t *)src;
    size_t i = 0;
    for (; i + 8U <= n; i += 8U) {
        uint64_t w;
        if (to_ddr) { memcpy(&w, host + i, 8U); *(volatile uint64_t *)(dst + i) = w; }
        else        { w = *(const volatile uint64_t *)(dst + i); memcpy(host + i, &w, 8U); }
    }
    for (; i < n; i++) {
        if (to_ddr) dst[i] = host[i]; else host[i] = dst[i];
    }
    if (to_ddr) for (size_t j = n; j < ((n + 15U) & ~15U); j++) dst[j] = 0U;
}

static int aead_run(const uint32_t key[8], const uint32_t nonce[3],
                    uint32_t aad_len, uint32_t pl_len, int enc, uint32_t *stat) {
    uint32_t a = (aad_len + 15U) & ~15U, l = (pl_len + 15U) & ~15U;
    uint32_t in_b = a + l + (enc ? 0U : 16U), out_b = l + (enc ? 16U : 0U);
    if (in_b > DST_OFFSET || out_b > (DDR_MMAP_SIZE - DST_OFFSET)) return -1;

    /* Xoa co IRQ cu truoc phien moi & nap CSR cho loi AEAD */
    dma[MM2S_SR] = DMA_SR_IRQ_ALL;
    dma[S2MM_SR] = DMA_SR_IRQ_ALL;
    for (int i = 0; i < 8; i++) aead[AEAD_KEY0 + i]   = key[i];
    for (int i = 0; i < 3; i++) aead[AEAD_NONCE0 + i] = nonce[i];
    aead[AEAD_AAD_LEN] = aad_len;
    aead[AEAD_PL_LEN]  = pl_len;

    /* 1. Cau hinh & mo kenh nhan S2MM truoc -> 2. START AEAD -> 3. Mo kenh gui MM2S */
    if (out_b) {
        uint64_t dp = DDR_BASE_PHYS + DST_OFFSET;
        dma[S2MM_DA] = (uint32_t)dp; dma[S2MM_DA_MSB] = (uint32_t)(dp >> 32);
        dma[S2MM_LEN] = out_b;
    }
    aead[AEAD_CTRL] = CTRL_START | (enc ? CTRL_ENC : 0U);
    if (in_b) {
        dma[MM2S_SA] = (uint32_t)DDR_BASE_PHYS; dma[MM2S_SA_MSB] = (uint32_t)(DDR_BASE_PHYS >> 32);
        dma[MM2S_LEN] = in_b;
    }

    /* 4. Poll DONE cua AEAD va IDLE/ERR cua ca 2 kenh MM2S & S2MM */
    int t = 10000000;
    while (--t > 0) {
        uint32_t sr_mm = dma[MM2S_SR], sr_s2 = dma[S2MM_SR], st = aead[AEAD_STAT];
        if ((sr_mm | sr_s2) & DMA_SR_ERR_MASK) {
            fprintf(stderr, "DMA ERR: AEAD_STAT=0x%08x MM2S_SR=0x%08x S2MM_SR=0x%08x\n", st, sr_mm, sr_s2);
            return -1;
        }
        int mm_ok = !in_b  || (sr_mm & DMA_SR_IDLE);
        int s2_ok = !out_b || (sr_s2 & DMA_SR_IDLE);
        if ((st & STAT_DONE) && mm_ok && s2_ok) {
            if (stat) *stat = st;
            return 0;
        }
    }
    fprintf(stderr, "TIMEOUT: AEAD_STAT=0x%08x MM2S_SR=0x%08x S2MM_SR=0x%08x\n",
            aead[AEAD_STAT], dma[MM2S_SR], dma[S2MM_SR]);
    return -1;
}

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

int main(int argc, char **argv) {
    if (!fpga_open()) { fprintf(stderr, "fpga_open failed\n"); return 1; }
    const uint32_t key[8] = {
        0x83828180U, 0x87868584U, 0x8b8a8988U, 0x8f8e8d8cU,
        0x93929190U, 0x97969594U, 0x9b9a9998U, 0x9f9e9d9cU
    };
    const uint32_t nonce[3] = {0x00000007U, 0x43424140U, 0x47464544U};
    int rc = 0;

    if (argc == 1) {
        const uint8_t aad[12] = {0x50,0x51,0x52,0x53,0xc0,0xc1,0xc2,0xc3,0xc4,0xc5,0xc6,0xc7};
        const char *pt = "Ladies and Gentlemen of the class of '99: If I could offer you only one "
                         "tip for the future, sunscreen would be it.";
        const uint8_t exp_tag[16] = {
            0x1a,0xe1,0x0b,0x59,0x4f,0x09,0xe2,0x6a,0x7e,0x90,0x2e,0xcb,0xd0,0x60,0x06,0x91
        };
        uint32_t aad_len = 12U, pl_len = (uint32_t)strlen(pt);
        uint32_t a = (aad_len + 15U) & ~15U, l = (pl_len + 15U) & ~15U, st = 0;
        uint8_t ct[128], tag[16], dec[128];

        ddr_copy64(ddr_src, aad, aad_len, 1);
        ddr_copy64(ddr_src + a, pt, pl_len, 1);
        if (aead_run(key, nonce, aad_len, pl_len, 1, &st) != 0) { fpga_close(); return 1; }
        ddr_copy64(ddr_dst, ct, pl_len, 0);
        ddr_copy64(ddr_dst + l, tag, 16U, 0);
        int enc_ok = (memcmp(tag, exp_tag, 16U) == 0) && !(st & STAT_ERR_FRAME);

        ddr_copy64(ddr_src + a, ct, pl_len, 1);
        ddr_copy64(ddr_src + a + l, tag, 16U, 1);
        if (aead_run(key, nonce, aad_len, pl_len, 0, &st) != 0) { fpga_close(); return 1; }
        int auth_ok = ((st & STAT_AUTH_OK) != 0U) && !(st & STAT_ERR_FRAME), dec_ok = 0;
        if (auth_ok) { ddr_copy64(ddr_dst, dec, pl_len, 0); dec_ok = (memcmp(dec, pt, pl_len) == 0); }

        ddr_src[a + l] ^= 0x01U;
        if (aead_run(key, nonce, aad_len, pl_len, 0, &st) != 0) { fpga_close(); return 1; }
        int tamper_ok = ((st & STAT_AUTH_OK) == 0U) && !(st & STAT_ERR_FRAME);

        printf("RFC8439 Enc=%s | Dec=%s (AUTH=%d) | Tamper=%s\n",
               enc_ok ? "PASS" : "FAIL", (auth_ok && dec_ok) ? "PASS" : "FAIL",
               auth_ok, tamper_ok ? "PASS" : "FAIL");
        rc = (enc_ok && auth_ok && dec_ok && tamper_ok) ? 0 : 1;
    } else {
        uint32_t pl_len = (uint32_t)strtoul(argv[1], NULL, 0);
        uint32_t iters  = (argc > 2) ? (uint32_t)strtoul(argv[2], NULL, 0) : 1000U;
        uint32_t l = (pl_len + 15U) & ~15U;
        if (16U + l > DST_OFFSET || l + 16U > (DDR_MMAP_SIZE - DST_OFFSET)) { fpga_close(); return 1; }
        for (size_t i = 0; i < 16U + l; i += 8U)
            *(volatile uint64_t *)(ddr_src + i) = 0x5A5A5A5A5A5A5A5AULL;

        uint64_t t0 = now_ns();
        for (uint32_t i = 0; i < iters; i++)
            if (aead_run(key, nonce, 16U, pl_len, 1, NULL) != 0) { fpga_close(); return 1; }
        double sec = (double)(now_ns() - t0) * 1e-9;
        double mbps = ((double)pl_len * (double)iters) / (sec * 1e6);
        printf("BENCH: pl=%u B, iters=%u, time=%.3f ms, %.2f MB/s (%.3f Gbps)\n",
               pl_len, iters, sec * 1e3, mbps, (mbps * 8.0) / 1000.0);
    }

    fpga_close();
    return rc;
}
