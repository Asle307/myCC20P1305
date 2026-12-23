#ifndef DE10S_H
#define DE10S_H

#include <stdint.h>

struct packet {
    uint32_t nonce[3], tag[4];
    uint64_t write_ns, total_ns;
};

void de10s_init(void);
void de10s_key(const uint8_t key[32]);
void de10s_load(const uint8_t *aad, unsigned aad_len, const uint8_t *msg, unsigned msg_len);
int  de10s_run(struct packet *p, int decrypt, uint8_t *out);

#endif
