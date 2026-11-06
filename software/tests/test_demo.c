#define _XOPEN_SOURCE 600
#define _DEFAULT_SOURCE
#define _POSIX_C_SOURCE 200809L
#include "../demo/handshake.h"
#include "../demo/protocol.h"
#include "../demo/record.h"
#include "../demo/transfer.h"
#include "../demo/transport.h"
#include <assert.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>
#include "protocol_vector.h"

int main(void)
{
    struct demo_session sender = {0}, receiver = {0};
    struct demo_frame frame, original;
    uint8_t wire[DEMO_WIRE], other[DEMO_WIRE], tag[16], output[3];
    size_t length, other_length, i;
    const uint8_t message[] = {0xe2, 0x98, 0x83};
    {
        uint8_t sequence[12] = {0};
        memset(sequence + 4, 0xff, 8);
        assert(!demo_sequence_increment(sequence));
        assert(sequence[3] == 1 && !memcmp(sequence + 4, (uint8_t[8]){0}, 8));
        memset(sequence, 0xff, sizeof(sequence));
        assert(demo_sequence_increment(sequence) == -1 && demo_sequence_exhausted(sequence));
    }
    sender.role = 1;
    sender.established = receiver.established = 1;
    sender.timeout_ms = receiver.timeout_ms = 1000;
    for (i = 0; i < 32; ++i) {
        sender.tx_key[i] = receiver.rx_key[i] = (uint8_t)i;
    }
    assert(demo_encode(&sender, DEMO_CHAT, message, sizeof(message), wire, &length) == 0);
    assert(wire[0] == 0x36 && wire[1] == 3 && wire[2] == 0 && wire[3] == 3);
    assert(length == sizeof(protocol_vector) && !memcmp(wire, protocol_vector, length));
    assert(sender.tx_seq[11] == 1);
    assert(demo_decode(&receiver, wire, length, &frame) == 0);
    assert(!memcmp(frame.sequence, (uint8_t[12]){0}, 12) && frame.type == DEMO_CHAT && frame.length == 3);
    assert(!memcmp(frame.data, message, 3) && receiver.rx_seq[11] == 1);
    memset(&frame, 0xa5, sizeof(frame));
    original = frame;
    assert(demo_decode(&receiver, wire, length, &frame) == -3); /* Replay. */
    assert(!memcmp(&frame, &original, sizeof(frame)) && receiver.rx_seq[11] == 1);
    for (i = 0; i < 4; ++i) {
        const size_t offsets[] = {DEMO_HEADER, sizeof(protocol_vector) - 1, 1, 15};
        memcpy(other, wire, length);
        other[offsets[i]] ^= 1;
        /* Use a different well-formed one-hot type. */
        if (i == 2) other[1] = (DEMO_OFFER << 1) | 1;
        assert(demo_decode(&receiver, other, length, &frame) == -2);
        assert(!memcmp(&frame, &original, sizeof(frame)) && receiver.rx_seq[11] == 1);
    }
    sender.tx_seq[11] = 2;
    assert(demo_encode(&sender, DEMO_CHAT, message, 3, other, &other_length) == 0);
    assert(demo_decode(&receiver, other, other_length, &frame) == -3); /* Valid but ahead. */
    assert(receiver.rx_seq[11] == 1 && !memcmp(&frame, &original, sizeof(frame)));
    sender.tx_seq[11] = 1;
    assert(demo_encode(&sender, DEMO_CHAT, message, 3, other, &other_length) == 0);
    assert(memcmp(wire + DEMO_HEADER, other + DEMO_HEADER, 3)); /* Distinct nonce. */
    assert(demo_decode(&receiver, other, other_length, &frame) == 0);
    assert(receiver.rx_seq[11] == 2);
    memset(sender.tx_seq, 0xff, sizeof(sender.tx_seq));
    assert(demo_encode(&sender, DEMO_CHAT, message, 3, other, &other_length) == -1);
    assert(demo_sequence_exhausted(sender.tx_seq));
    sender.established = 0;
    assert(demo_encode(&sender, DEMO_CHAT, message, 3, other, &other_length) == -1);
    receiver.established = 0;
    assert(demo_decode(&receiver, wire, length, &frame) == -1);
    memcpy(tag, wire + length - 16, 16);
    tag[0] ^= 1;
    memset(output, 0xa5, sizeof(output));
    {
        const uint8_t nonce[12] = {0};
        assert(demo_software_crypt(0, receiver.rx_key, nonce, wire, DEMO_HEADER,
                                 wire + DEMO_HEADER, 3, tag, output) == -2);
        for (i = 0; i < sizeof(output); ++i) assert(output[i] == 0xa5);
    }
    memset(sender.tx_seq, 0, sizeof(sender.tx_seq));
    sender.established = 1;
    assert(demo_encode(&sender, DEMO_HEARTBEAT, NULL, 0, wire, &length) == 0);
    receiver.established = 1;
    memset(receiver.rx_seq, 0, sizeof(receiver.rx_seq));
    assert(demo_decode(&receiver, wire, length, &frame) == 0 && frame.length == 0);
    {
        uint8_t maximum[DEMO_CHUNK + 1] = {0};
        const uint8_t types[] = {DEMO_CHAT, DEMO_OFFER, DEMO_CHUNK_DATA, DEMO_ACK,
                                 DEMO_END, DEMO_HEARTBEAT, DEMO_CLOSE};
        sender.tx_seq[3] = receiver.rx_seq[3] = 1; /* Exercise more than 64 bits. */
        assert(!demo_encode(&sender, DEMO_CHAT, maximum, DEMO_CHUNK, wire, &length));
        assert(wire[2] == 0x0f && wire[3] == 0xff && wire[7] == 1);
        assert(!demo_decode(&receiver, wire, length, &frame) && frame.length == DEMO_CHUNK);
        assert(demo_encode(&sender, DEMO_CHAT, maximum, sizeof(maximum), wire, &length) == -1);
        for (i = 0; i < sizeof(types); ++i) {
            assert(!demo_encode(&sender, types[i], message, 1, wire, &length));
            assert((wire[1] >> 1) == types[i]);
        }
        assert(demo_encode(&sender, 0, message, 1, wire, &length) == -1);
        assert(demo_encode(&sender, DEMO_CHAT | DEMO_OFFER, message, 1, wire, &length) == -1);
        wire[0] = 0x36;
        wire[1] = (DEMO_CHAT << 1) | 1;
        wire[2] = 0x10;
        wire[3] = 1;
        assert(demo_header_length(wire, &length) == -1);
    }
    demo_session_clear(&sender);
    for (i = 0; i < sizeof(sender); ++i) assert(((uint8_t *)&sender)[i] == 0);
    assert(!demo_safe_name((const uint8_t *)"../x", 4));
    assert(!demo_safe_name((const uint8_t *)".hidden", 7));
    assert(demo_rfcomm_open("invalid", 1, 100) == -1);
    assert(demo_rfcomm_open("00:11:22:33:44:55", 31, 100) == -1);
    {
        int master = posix_openpt(O_RDWR | O_NOCTTY), serial;
        char *path;
        struct termios tty;
        assert(master >= 0 && !grantpt(master) && !unlockpt(master));
        path = ptsname(master);
        assert(path);
        serial = demo_serial_open(path, 230400);
        assert(serial >= 0 && !tcgetattr(serial, &tty));
        assert(cfgetispeed(&tty) == B230400 && cfgetospeed(&tty) == B230400);
        assert((tty.c_cflag & CSIZE) == CS8 && !(tty.c_cflag & (PARENB | CSTOPB | CRTSCTS)));
        assert(!(tty.c_iflag & (IXON | IXOFF | IXANY)) && !(tty.c_lflag & (ICANON | ECHO)));
        assert(demo_serial_open(path, 230400) == -1);
        close(serial);
        close(master);
    }
    puts("PASS demo independent wire vector, private plaintext, sequence bounds and serial PTY");
    return 0;
}
