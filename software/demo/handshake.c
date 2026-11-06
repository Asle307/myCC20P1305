#define _POSIX_C_SOURCE 200809L

#include "handshake.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/kdf.h>
#include <openssl/rand.h>

#include "events.h"
#include "record.h"
#include "terminal.h"

/* Every handshake message starts with an 8-byte header:
 * "SLH2", message type, sender role, two zero bytes. */
#define HS_HEADER     8
#define HS_CHALLENGE  32
#define HS_HELLO      (HS_HEADER + HS_CHALLENGE) /* 40 bytes */
#define HS_MAC        32
#define HS_TRANSCRIPT (2 * HS_HELLO) /* client hello + server hello */

enum hs_type { HS_CLIENT_HELLO = 1, HS_SERVER_HELLO = 2, HS_CLIENT_MAC = 3, HS_FINISHED = 4 };

#define LABEL_SERVER   "secure-link-v2 server"
#define LABEL_CLIENT   "secure-link-v2 client"
#define LABEL_FINISHED "secure-link-v2 finished"

int demo_psk_create(const char *path)
{
    uint8_t     key[DEMO_KEY_BYTES];
    struct stat st;
    size_t      offset = 0;
    int         fd;
    int         result = -1;

    if (RAND_bytes(key, sizeof(key)) != 1) {
        OPENSSL_cleanse(key, sizeof(key));
        return -1;
    }
    fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) {
        OPENSSL_cleanse(key, sizeof(key));
        return -1;
    }
    if (!fstat(fd, &st) && (st.st_mode & S_IRUSR)) {
        while (offset < sizeof(key)) {
            ssize_t n = write(fd, key + offset, sizeof(key) - offset);

            if (n < 0 && errno == EINTR) {
                continue;
            }
            if (n <= 0) {
                break;
            }
            offset += (size_t)n;
        }
    }
    result = offset == sizeof(key) && !fsync(fd) ? 0 : -1;
    if (close(fd)) {
        result = -1;
    }
    if (result && unlink(path) && errno != ENOENT) {
        demo_terminal_printf(stderr, "[ERROR] Failed to remove incomplete PSK file: %s\n", strerror(errno));
    }
    OPENSSL_cleanse(key, sizeof(key));
    return result;
}

int demo_psk_load(const char *path, uint8_t key[DEMO_KEY_BYTES])
{
    uint8_t     private_key[DEMO_KEY_BYTES];
    uint8_t     extra;
    struct stat st;
    size_t      offset = 0;
    int         result = -1;
    int         fd     = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);

    if (fd < 0) {
        return -1;
    }
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size != DEMO_KEY_BYTES || st.st_uid != geteuid() ||
        (st.st_mode & 077) || !(st.st_mode & S_IRUSR)) {
        goto out;
    }
    while (offset < sizeof(private_key)) {
        ssize_t n = read(fd, private_key + offset, sizeof(private_key) - offset);

        if (n < 0 && errno == EINTR) {
            continue;
        }
        if (n <= 0) {
            goto out;
        }
        offset += (size_t)n;
    }
    if (read(fd, &extra, 1) != 0) {
        goto out;
    }
    memcpy(key, private_key, DEMO_KEY_BYTES);
    result = 0;
out:
    OPENSSL_cleanse(private_key, sizeof(private_key));
    close(fd);
    return result;
}

/* MAC(K, L) = HMAC-SHA-256(K, L || transcript), with no separators. */
static int mac(const uint8_t key[DEMO_KEY_BYTES], const char *label, const uint8_t transcript[HS_TRANSCRIPT],
               uint8_t out[HS_MAC])
{
    uint8_t  message[128];
    unsigned length       = 0;
    size_t   label_length = strlen(label);

    if (label_length > sizeof(message) - HS_TRANSCRIPT) {
        return -1;
    }
    memcpy(message, label, label_length);
    memcpy(message + label_length, transcript, HS_TRANSCRIPT);
    if (!HMAC(EVP_sha256(), key, DEMO_KEY_BYTES, message, label_length + HS_TRANSCRIPT, out, &length)) {
        return -1;
    }
    return length == HS_MAC ? 0 : -1;
}

static void write_header(uint8_t *message, enum hs_type type, int role)
{
    memcpy(message, "SLH2", 4);
    message[4] = (uint8_t)type;
    message[5] = (uint8_t)role;
    message[6] = 0;
    message[7] = 0;
}

/* Reads one fixed-size message and checks its exact header. */
static int read_message(int fd, uint8_t *message, size_t length, enum hs_type type, int role, unsigned timeout)
{
    uint8_t expected[HS_HEADER];

    write_header(expected, type, role);
    if (demo_io(fd, message, length, 0, timeout)) {
        return -1;
    }
    return CRYPTO_memcmp(expected, message, HS_HEADER) ? -1 : 0;
}

/* HKDF-SHA-256 with IKM = PSK, salt = SHA-256(transcript), and one fixed
 * label per direction. */
static int derive_key(const uint8_t psk[DEMO_KEY_BYTES], const uint8_t transcript[HS_TRANSCRIPT], int direction,
                      uint8_t key[DEMO_KEY_BYTES])
{
    const char   *info = direction ? "secure-link-v2 laptop to kv260" : "secure-link-v2 kv260 to laptop";
    uint8_t       salt[32];
    size_t        length = DEMO_KEY_BYTES;
    EVP_PKEY_CTX *ctx    = EVP_PKEY_CTX_new_id(EVP_PKEY_HKDF, NULL);
    int           ok;

    ok = ctx && EVP_Digest(transcript, HS_TRANSCRIPT, salt, NULL, EVP_sha256(), NULL) == 1 &&
         EVP_PKEY_derive_init(ctx) > 0 && EVP_PKEY_CTX_set_hkdf_md(ctx, EVP_sha256()) > 0 &&
         EVP_PKEY_CTX_set1_hkdf_salt(ctx, salt, sizeof(salt)) > 0 &&
         EVP_PKEY_CTX_set1_hkdf_key(ctx, psk, DEMO_KEY_BYTES) > 0 &&
         EVP_PKEY_CTX_add1_hkdf_info(ctx, (const unsigned char *)info, (int)strlen(info)) > 0 &&
         EVP_PKEY_derive(ctx, key, &length) > 0 && length == DEMO_KEY_BYTES;
    EVP_PKEY_CTX_free(ctx);
    return ok ? 0 : -1;
}

/* Sends, or receives and verifies, a 40-byte message carrying MAC(key, label). */
static int exchange_mac(int fd, int sending, enum hs_type type, int role, const uint8_t key[DEMO_KEY_BYTES],
                        const char *label, const uint8_t transcript[HS_TRANSCRIPT], unsigned timeout)
{
    uint8_t message[HS_HEADER + HS_MAC];
    uint8_t expected[HS_MAC];
    int     result = -1;

    if (mac(key, label, transcript, expected)) {
        goto out;
    }
    if (sending) {
        write_header(message, type, role);
        memcpy(message + HS_HEADER, expected, HS_MAC);
        result = demo_io(fd, message, sizeof(message), 1, timeout);
    }
    else if (!read_message(fd, message, sizeof(message), type, role, timeout)) {
        result = CRYPTO_memcmp(expected, message + HS_HEADER, HS_MAC) ? -1 : 0;
    }
out:
    OPENSSL_cleanse(expected, sizeof(expected));
    return result;
}

/* Laptop: send the client hello, verify the server hello MAC, send the client MAC. */
static int initiate(int fd, const uint8_t psk[DEMO_KEY_BYTES], uint8_t transcript[HS_TRANSCRIPT], unsigned timeout)
{
    uint8_t server_hello[HS_HELLO + HS_MAC];
    uint8_t expected[HS_MAC];
    int     result = -1;

    write_header(transcript, HS_CLIENT_HELLO, DEMO_ROLE_LAPTOP);
    if (RAND_bytes(transcript + HS_HEADER, HS_CHALLENGE) != 1 || demo_io(fd, transcript, HS_HELLO, 1, timeout) ||
        read_message(fd, server_hello, sizeof(server_hello), HS_SERVER_HELLO, DEMO_ROLE_KV260, timeout)) {
        goto out;
    }
    memcpy(transcript + HS_HELLO, server_hello, HS_HELLO);
    demo_event("handshake.challenges", "both challenges exchanged; checking responder transcript MAC");
    if (mac(psk, LABEL_SERVER, transcript, expected) || CRYPTO_memcmp(expected, server_hello + HS_HELLO, HS_MAC) ||
        exchange_mac(fd, 1, HS_CLIENT_MAC, DEMO_ROLE_LAPTOP, psk, LABEL_CLIENT, transcript, timeout)) {
        goto out;
    }
    demo_event("handshake.peer_authenticated", "responder transcript MAC accepted");
    result = 0;
out:
    OPENSSL_cleanse(expected, sizeof(expected));
    return result;
}

/* KV260: read the client hello, send the server hello with its MAC, verify the client MAC. */
static int respond(int fd, const uint8_t psk[DEMO_KEY_BYTES], uint8_t transcript[HS_TRANSCRIPT], unsigned timeout)
{
    uint8_t server_hello[HS_HELLO + HS_MAC];
    int     result = -1;

    if (read_message(fd, transcript, HS_HELLO, HS_CLIENT_HELLO, DEMO_ROLE_LAPTOP, timeout)) {
        goto out;
    }
    write_header(transcript + HS_HELLO, HS_SERVER_HELLO, DEMO_ROLE_KV260);
    if (RAND_bytes(transcript + HS_HELLO + HS_HEADER, HS_CHALLENGE) != 1) {
        goto out;
    }
    memcpy(server_hello, transcript + HS_HELLO, HS_HELLO);
    if (mac(psk, LABEL_SERVER, transcript, server_hello + HS_HELLO) ||
        demo_io(fd, server_hello, sizeof(server_hello), 1, timeout) ||
        exchange_mac(fd, 0, HS_CLIENT_MAC, DEMO_ROLE_LAPTOP, psk, LABEL_CLIENT, transcript, timeout)) {
        goto out;
    }
    demo_event("handshake.peer_authenticated", "initiator transcript MAC accepted");
    result = 0;
out:
    OPENSSL_cleanse(server_hello, sizeof(server_hello));
    return result;
}

int demo_handshake(int fd, int role, const uint8_t psk[DEMO_KEY_BYTES], struct demo_session *s)
{
    uint8_t  transcript[HS_TRANSCRIPT];
    unsigned timeout = s->timeout_ms;
    int      result  = -1;

    s->established = 0;
    s->role        = role;
    memset(s->tx_seq, 0, sizeof(s->tx_seq));
    memset(s->rx_seq, 0, sizeof(s->rx_seq));
    if ((role != DEMO_ROLE_KV260 && role != DEMO_ROLE_LAPTOP) || !timeout) {
        goto out;
    }
    demo_event("handshake.begin", "role=%s random_challenge_bytes=32 HMAC=SHA256 HKDF=SHA256",
               role == DEMO_ROLE_LAPTOP ? "laptop" : "kv260");
    if (role == DEMO_ROLE_LAPTOP ? initiate(fd, psk, transcript, timeout) : respond(fd, psk, transcript, timeout)) {
        goto out;
    }
    /* Direction 0 (KV260 to laptop) also keys the finished message, which
     * the KV260 sends and the laptop verifies. */
    if (derive_key(psk, transcript, role, s->tx_key) || derive_key(psk, transcript, !role, s->rx_key) ||
        exchange_mac(fd, role == DEMO_ROLE_KV260, HS_FINISHED, DEMO_ROLE_KV260,
                     role == DEMO_ROLE_LAPTOP ? s->rx_key : s->tx_key, LABEL_FINISHED, transcript, timeout)) {
        goto out;
    }
    s->established = 1;
    demo_event("handshake.established", "two directional keys derived; finished confirmed; keys never logged");
    result = 0;
out:
    if (result) {
        demo_event("handshake.failed", "no application data accepted; session state cleared");
        demo_session_clear(s);
    }
    return result;
}
