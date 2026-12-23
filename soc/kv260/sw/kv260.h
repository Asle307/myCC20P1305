#ifndef KV260_H
#define KV260_H

#include <stdint.h>

struct packet {
    uint32_t nonce[3], tag[4];
    uint64_t write_ns, total_ns;
};

void kv260_init(const char *uio_ip, const char *uio_ddr);
void kv260_key(const uint8_t key[32]);
void kv260_load(const uint8_t *aad, unsigned aad_len, const uint8_t *msg, unsigned msg_len);
int  kv260_run(struct packet *p, int decrypt, uint8_t *out);

#endif
