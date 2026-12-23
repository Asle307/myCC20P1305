#include "kv260.h"
#include "rfc_aead.h"
#include <err.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void selftest(const struct rfc_vector *v) {
    struct packet p;
    uint8_t out[sizeof(v->plaintext)];

    kv260_key(v->key);
    memcpy(p.nonce, v->nonce, sizeof(p.nonce));

    kv260_load(v->aad, v->aad_len, v->plaintext, v->msg_len);
    if (!kv260_run(&p, 0, out) || memcmp(out, v->ciphertext, v->msg_len) ||
        memcmp(p.tag, v->tag, sizeof(p.tag)))
        errx(1, "encrypt failed");

    kv260_load(v->aad, v->aad_len, v->ciphertext, v->msg_len);
    if (!kv260_run(&p, 1, out) || memcmp(out, v->plaintext, v->msg_len))
        errx(1, "decrypt failed");

    p.tag[0] ^= 1;
    if (kv260_run(&p, 1, out))
        errx(1, "tampered tag accepted");
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

static void benchmark(void) {
    enum { N = 1000, P95 = 949 };
    const unsigned sizes[] = {64, 256, 512, 1024, 4096, 16384, 65536};
    struct packet p = {0};
    uint8_t key[32] = {1}, data[65536];
    uint64_t w[N], t[N];

    kv260_key(key);
    puts("payload_B mean_write_ns p95_write_ns mean_total_ns p95_total_ns Gbps");
    for (size_t k = 0; k < sizeof(sizes)/sizeof(*sizes); k++) {
        unsigned len = sizes[k];
        const uint8_t aad[5] = {1, 2, 3, 4, 5};
        memset(data, 0x5a, len);
        // Nạp một lần cho mỗi kích thước, ngoài khoảng đo từng lệnh.
        kv260_load(aad, sizeof(aad), data, len);

        uint64_t sw = 0, st = 0;
        for (int i = 0; i < N; i++) {
            p.nonce[0]++;
            if (!kv260_run(&p, 0, NULL)) errx(1, "bench failed");
            sw += (w[i] = p.write_ns);
            st += (t[i] = p.total_ns);
        }
        qsort(w, N, sizeof(*w), cmp_u64);
        qsort(t, N, sizeof(*t), cmp_u64);
        printf("%u %.1f %lu %.1f %lu %.4f\n", len,
               (double)sw/N, (unsigned long)w[P95],
               (double)st/N, (unsigned long)t[P95],
               8.0*len*N/st);
    }
}

int main(int argc, char **argv) {
    int only_test = argc == 4 && !strcmp(argv[3], "--selftest");
    if (argc != 3 && !only_test)
        errx(1, "usage: %s UIO_IP UIO_DDR [--selftest]", argv[0]);
    kv260_init(argv[1], argv[2]);
    size_t n = sizeof(rfc_vectors)/sizeof(*rfc_vectors);
    for (size_t i = 0; i < n; i++) selftest(&rfc_vectors[i]);
    printf("PASS %zu RFC vectors\n", n);
    if (!only_test) benchmark();
    return 0;
}
