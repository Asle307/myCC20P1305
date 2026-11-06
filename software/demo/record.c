#define _POSIX_C_SOURCE 200809L

#include "record.h"

#include <inttypes.h>
#include <string.h>

#include <openssl/crypto.h>
#include <openssl/evp.h>

#include "events.h"
#include "terminal.h"

/* Header byte 1 carries the one-hot type in bits 7..1 and the sender role in bit 0. */
static unsigned header_type(const uint8_t *header)
{
    return header[1] >> 1;
}

static int valid_type(unsigned type)
{
    return type && !(type & (type - 1)) && type <= DEMO_CLOSE;
}

int demo_header_length(const uint8_t header[DEMO_HEADER], size_t *length)
{
    unsigned type    = header_type(header);
    size_t   payload = ((size_t)(header[2] & 0x0fu) << 8) | header[3];

    if (header[0] != DEMO_RECORD_MAGIC || !valid_type(type) || (header[2] & 0xf0u) || payload > DEMO_CHUNK ||
        (type == DEMO_CHAT && !payload)) {
        return -1;
    }
    *length = DEMO_HEADER + payload + DEMO_TAG_BYTES;
    return 0;
}

int demo_software_crypt(int encrypt, const uint8_t key[DEMO_KEY_BYTES], const uint8_t nonce[DEMO_SEQUENCE_BYTES],
                        const uint8_t *aad, size_t aad_length, const uint8_t *input, size_t length,
                        uint8_t tag[DEMO_TAG_BYTES], uint8_t *output)
{
    EVP_CIPHER_CTX *ctx = EVP_CIPHER_CTX_new();
    uint8_t         private_output[DEMO_CHUNK + DEMO_TAG_BYTES];
    uint8_t         private_tag[DEMO_TAG_BYTES];
    int             n      = 0;
    int             total  = 0;
    int             result = -1;

    if (!ctx || length > DEMO_CHUNK || aad_length > DEMO_HEADER) {
        goto out;
    }
    if (EVP_CipherInit_ex(ctx, EVP_chacha20_poly1305(), NULL, NULL, NULL, encrypt) != 1 ||
        EVP_CIPHER_CTX_ctrl(ctx, EVP_CTRL_AEAD_SET_IVLEN, DEMO_SEQUENCE_BYTES, NULL) != 1 ||
        EVP_CipherInit_ex(ctx, NULL, NULL, key, nonce, encrypt) != 1 ||
        EVP_CipherUpdate(ctx, NULL, &n, aad, (int)aad_length) != 1 ||
        EVP_CipherUpdate(ctx, private_output, &n, input, (int)length) != 1) {
        goto out;
    }
    total = n;
    if (!encrypt && EVP_CIPHER_CTX_ctrl(ctx, EVP_CTRL_AEAD_SET_TAG, DEMO_TAG_BYTES, tag) != 1) {
        goto out;
    }
    if (EVP_CipherFinal_ex(ctx, private_output + total, &n) != 1) {
        result = encrypt ? DEMO_DECODE_FATAL : DEMO_DECODE_AUTH;
        goto out;
    }
    total += n;
    if ((size_t)total != length ||
        (encrypt && EVP_CIPHER_CTX_ctrl(ctx, EVP_CTRL_AEAD_GET_TAG, DEMO_TAG_BYTES, private_tag) != 1)) {
        goto out;
    }
    if (length) {
        memcpy(output, private_output, length);
    }
    if (encrypt) {
        memcpy(tag, private_tag, DEMO_TAG_BYTES);
    }
    result = 0;
out:
    OPENSSL_cleanse(private_output, sizeof(private_output));
    OPENSSL_cleanse(private_tag, sizeof(private_tag));
    EVP_CIPHER_CTX_free(ctx);
    return result;
}

/* --- FPGA call phases, forwarded to the activity console ---------------- */

struct core_trace_context {
    const uint8_t *sequence;
    unsigned       type;
};

static void core_trace(void *context, const char *phase, uint32_t status, size_t sent, size_t received)
{
    const struct core_trace_context *call = context;
    char                             sequence[DEMO_SEQUENCE_TEXT];

    demo_sequence_text(call->sequence, sequence);
    if (!strcmp(phase, "wait_ready")) {
        demo_event("core.wait_ready", "seq=%s type=%u waiting for initial STATUS; observation=host_intent", sequence,
                   call->type);
        return;
    }
    if (!strcmp(phase, "output_released")) {
        demo_event("core.output_ready",
                   "seq=%s type=%u UIO API returned private output; frame sequence check still required", sequence,
                   call->type);
        return;
    }
    /* status is the STATUS register value from the last poll, read over AXI4-Lite. */
    demo_event("core.phase",
               "seq=%s type=%u phase=%s last_STATUS=0x%08" PRIx32 " last_READY=%u last_DONE=%u last_AUTH_OK=%u"
               " queued_words=%zu drained_words=%zu observation=UIO",
               sequence, call->type, phase, status, (unsigned)(status & 1u), (unsigned)((status >> 2) & 1u),
               (unsigned)((status >> 3) & 1u), sent, received);
}

/* Encrypts or decrypts one record payload with the FPGA core or OpenSSL. */
static int crypt_record(struct demo_session *s, int encrypt, const uint8_t sequence[DEMO_SEQUENCE_BYTES],
                        const uint8_t *header, const uint8_t *input, size_t length, uint8_t *tag, uint8_t *output)
{
    const uint8_t            *key   = encrypt ? s->tx_key : s->rx_key;
    struct core_trace_context call  = {sequence, header_type(header)};
    uint64_t                  begin = demo_now();
    char                      text[DEMO_SEQUENCE_TEXT];
    int                       result;

    demo_sequence_text(sequence, text);
    demo_event("aead.begin", "mode=%s backend=%s seq=%s type=%u aad_bytes=16 payload_bytes=%zu",
               encrypt ? "encrypt" : "decrypt", s->hardware ? "FPGA_UIO" : "OpenSSL", text, call.type, length);
    if (s->hardware) {
        int redraw = demo_terminal_external_begin();

        result = aead_uio_crypt_traced(s->hardware, encrypt, key, sequence, header, DEMO_HEADER, input, length, tag,
                                       output, s->timeout_ms, demo_events_enabled() ? core_trace : NULL, &call);
        demo_terminal_external_end(redraw);
    }
    else {
        result = demo_software_crypt(encrypt, key, sequence, header, DEMO_HEADER, input, length, tag, output);
    }
    demo_event("aead.end", "seq=%s type=%u result=%d elapsed_host_ms=%" PRIu64 " output=%s (not core cycles)", text,
               call.type, result, demo_now() - begin,
               result    ? "withheld"
               : encrypt ? "ciphertext_ready"
                         : "private_until_sequence_check");
    return result;
}

/* --- Verbose trace (--verbose): public record fields only, never keys ---- */

static void trace_hex(const char *label, const uint8_t *bytes, size_t length)
{
    static const char digits[] = "0123456789abcdef";
    char              text[DEMO_CHUNK * 2 + 1];
    size_t            i;

    if (length > DEMO_CHUNK) {
        return;
    }
    for (i = 0; i < length; ++i) {
        text[i * 2]     = digits[bytes[i] >> 4];
        text[i * 2 + 1] = digits[bytes[i] & 15];
    }
    text[length * 2] = 0;
    demo_terminal_printf(stderr, "[TRACE] %s=%s\n", label, text);
}

static void trace_record(const char *direction, const uint8_t *wire, size_t length, int result)
{
    demo_terminal_printf(stderr, "[TRACE] %s result=%d (0=accepted, -2=authentication, -3=sequence)\n", direction,
                         result);
    trace_hex("nonce", wire + 4, DEMO_SEQUENCE_BYTES);
    trace_hex("AAD", wire, DEMO_HEADER);
    trace_hex("ciphertext", wire + DEMO_HEADER, length - DEMO_HEADER - DEMO_TAG_BYTES);
    trace_hex("tag", wire + length - DEMO_TAG_BYTES, DEMO_TAG_BYTES);
}

/* --- Records -------------------------------------------------------------- */

int demo_encode(struct demo_session *s, uint8_t type, const void *data, size_t length, uint8_t wire[DEMO_WIRE],
                size_t *wire_length)
{
    char sequence[DEMO_SEQUENCE_TEXT];

    if (!s->established || demo_sequence_exhausted(s->tx_seq) || length > DEMO_CHUNK || (length && !data) ||
        !valid_type(type) || (type == DEMO_CHAT && !length) ||
        (s->role != DEMO_ROLE_KV260 && s->role != DEMO_ROLE_LAPTOP)) {
        return -1;
    }
    memset(wire, 0, DEMO_HEADER);
    wire[0] = DEMO_RECORD_MAGIC;
    wire[1] = (uint8_t)((type << 1) | (unsigned)s->role);
    wire[2] = (uint8_t)(length >> 8);
    wire[3] = (uint8_t)length;
    memcpy(wire + 4, s->tx_seq, DEMO_SEQUENCE_BYTES);
    if (crypt_record(s, 1, s->tx_seq, wire, data, length, wire + DEMO_HEADER + length, wire + DEMO_HEADER)) {
        return -1;
    }
    *wire_length = DEMO_HEADER + length + DEMO_TAG_BYTES;
    demo_sequence_text(s->tx_seq, sequence);
    demo_sequence_increment(s->tx_seq);
    demo_event("frame.encoded", "seq=%s type=%u bytes=%zu", sequence, (unsigned)type, *wire_length);
    if (s->verbose) {
        trace_record("TX", wire, *wire_length, 0);
    }
    return 0;
}

static const char *decode_event(int result)
{
    switch (result) {
    case DEMO_DECODE_OK:
        return "frame.accepted";
    case DEMO_DECODE_AUTH:
        return "frame.auth_rejected";
    case DEMO_DECODE_SEQUENCE:
        return "frame.sequence_rejected";
    default:
        return "frame.backend_error";
    }
}

int demo_decode(struct demo_session *s, const uint8_t *wire, size_t length, struct demo_frame *out)
{
    struct demo_frame frame = {0};
    uint8_t           tag[DEMO_TAG_BYTES];
    char              sequence[DEMO_SEQUENCE_TEXT];
    char              expected_sequence[DEMO_SEQUENCE_TEXT];
    size_t            expected_length;
    int               result;

    if (!s->established || length < DEMO_HEADER + DEMO_TAG_BYTES || demo_header_length(wire, &expected_length) ||
        expected_length != length || (wire[1] & 1u) == (unsigned)s->role || demo_sequence_exhausted(s->rx_seq)) {
        return DEMO_DECODE_FATAL;
    }
    frame.length = length - DEMO_HEADER - DEMO_TAG_BYTES;
    frame.type   = (uint8_t)header_type(wire);
    memcpy(frame.sequence, wire + 4, DEMO_SEQUENCE_BYTES);
    memcpy(tag, wire + length - DEMO_TAG_BYTES, DEMO_TAG_BYTES);

    /* Decrypt privately, then accept only the exact next sequence. */
    result = crypt_record(s, 0, frame.sequence, wire, wire + DEMO_HEADER, frame.length, tag, frame.data);
    demo_sequence_text(frame.sequence, sequence);
    demo_sequence_text(s->rx_seq, expected_sequence);
    if (result == DEMO_DECODE_OK && memcmp(frame.sequence, s->rx_seq, DEMO_SEQUENCE_BYTES)) {
        result = DEMO_DECODE_SEQUENCE;
    }
    if (result == DEMO_DECODE_OK) {
        *out = frame;
        demo_sequence_increment(s->rx_seq);
    }
    demo_event(decode_event(result), "seq=%s expected=%s type=%u bytes=%zu result=%d", sequence, expected_sequence,
               (unsigned)frame.type, frame.length, result);
    if (s->verbose) {
        trace_record("RX", wire, length, result);
    }
    OPENSSL_cleanse(&frame, sizeof(frame));
    return result;
}

void demo_session_clear(struct demo_session *s)
{
    OPENSSL_cleanse(s, sizeof(*s));
}
