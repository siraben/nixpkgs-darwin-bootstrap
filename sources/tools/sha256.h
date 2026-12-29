/* SHA-256 for the M2-Planet tools. M2 has machine-sized unsigned
 * words. Keep each addition and rotation within 32 bits. */
#ifndef BOOT_SHA256_H
#define BOOT_SHA256_H
#include <stdlib.h>
#include <string.h>

#define HASH 32

unsigned big(char *p)
{
    unsigned hi = p[0] & 255;
    return (hi << 24) | ((p[1] & 255) << 16) | ((p[2] & 255) << 8) | (p[3] & 255);
}

void put_be(char *p, unsigned value)
{
    p[0] = value >> 24;
    p[1] = value >> 16;
    p[2] = value >> 8;
    p[3] = value;
}

/* FIPS 180-4 sections 4.2.2 and 5.3.3. The first eight words are
 * the initial state. The remaining 64 are the round constants. */
unsigned mask;
unsigned *parameters;
unsigned *state;
unsigned *words;

int init_sha256(void)
{
    char *table = "\x6a\x09\xe6\x67\xbb\x67\xae\x85\x3c\x6e\xf3\x72\xa5\x4f\xf5\x3a"
                  "\x51\x0e\x52\x7f\x9b\x05\x68\x8c\x1f\x83\xd9\xab\x5b\xe0\xcd\x19"
                  "\x42\x8a\x2f\x98\x71\x37\x44\x91\xb5\xc0\xfb\xcf\xe9\xb5\xdb\xa5"
                  "\x39\x56\xc2\x5b\x59\xf1\x11\xf1\x92\x3f\x82\xa4\xab\x1c\x5e\xd5"
                  "\xd8\x07\xaa\x98\x12\x83\x5b\x01\x24\x31\x85\xbe\x55\x0c\x7d\xc3"
                  "\x72\xbe\x5d\x74\x80\xde\xb1\xfe\x9b\xdc\x06\xa7\xc1\x9b\xf1\x74"
                  "\xe4\x9b\x69\xc1\xef\xbe\x47\x86\x0f\xc1\x9d\xc6\x24\x0c\xa1\xcc"
                  "\x2d\xe9\x2c\x6f\x4a\x74\x84\xaa\x5c\xb0\xa9\xdc\x76\xf9\x88\xda"
                  "\x98\x3e\x51\x52\xa8\x31\xc6\x6d\xb0\x03\x27\xc8\xbf\x59\x7f\xc7"
                  "\xc6\xe0\x0b\xf3\xd5\xa7\x91\x47\x06\xca\x63\x51\x14\x29\x29\x67"
                  "\x27\xb7\x0a\x85\x2e\x1b\x21\x38\x4d\x2c\x6d\xfc\x53\x38\x0d\x13"
                  "\x65\x0a\x73\x54\x76\x6a\x0a\xbb\x81\xc2\xc9\x2e\x92\x72\x2c\x85"
                  "\xa2\xbf\xe8\xa1\xa8\x1a\x66\x4b\xc2\x4b\x8b\x70\xc7\x6c\x51\xa3"
                  "\xd1\x92\xe8\x19\xd6\x99\x06\x24\xf4\x0e\x35\x85\x10\x6a\xa0\x70"
                  "\x19\xa4\xc1\x16\x1e\x37\x6c\x08\x27\x48\x77\x4c\x34\xb0\xbc\xb5"
                  "\x39\x1c\x0c\xb3\x4e\xd8\xaa\x4a\x5b\x9c\xca\x4f\x68\x2e\x6f\xf3"
                  "\x74\x8f\x82\xee\x78\xa5\x63\x6f\x84\xc8\x78\x14\x8c\xc7\x02\x08"
                  "\x90\xbe\xff\xfa\xa4\x50\x6c\xeb\xbe\xf9\xa3\xf7\xc6\x71\x78\xf2";
    mask = 65535;
    mask = (mask << 16) + 65535;
    parameters = calloc(72, sizeof(unsigned));
    state = calloc(8, sizeof(unsigned));
    words = calloc(64, sizeof(unsigned));
    if (!parameters || !state || !words) return 0;
    int i;
    for (i = 0; i < 72; i++)
        parameters[i] = big(table + (i * 4));
    return 1;
}

unsigned rotate(unsigned x, int n) { return ((x >> n) | (x << (32 - n))) & mask; }

void sha256_block(char *block)
{
    int i;
    for (i = 0; i < 16; i++)
        words[i] = big(block + (i * 4));
    for (i = 16; i < 64; i++)
    {
        unsigned x = words[i - 15];
        unsigned y = words[i - 2];
        unsigned s0 = rotate(x, 7) ^ rotate(x, 18) ^ (x >> 3);
        unsigned s1 = rotate(y, 17) ^ rotate(y, 19) ^ (y >> 10);
        words[i] = (words[i - 16] + s0 + words[i - 7] + s1) & mask;
    }

    unsigned a = state[0];
    unsigned b = state[1];
    unsigned c = state[2];
    unsigned d = state[3];
    unsigned e = state[4];
    unsigned f = state[5];
    unsigned g = state[6];
    unsigned h = state[7];
    for (i = 0; i < 64; i++)
    {
        unsigned sum1 = rotate(e, 6) ^ rotate(e, 11) ^ rotate(e, 25);
        unsigned choose = (e & f) ^ ((~e) & g);
        unsigned t1 = h + sum1 + choose + parameters[i + 8] + words[i];
        unsigned sum0 = rotate(a, 2) ^ rotate(a, 13) ^ rotate(a, 22);
        unsigned majority = (a & b) ^ (a & c) ^ (b & c);
        h = g;
        g = f;
        f = e;
        e = (d + t1) & mask;
        d = c;
        c = b;
        b = a;
        a = (t1 + sum0 + majority) & mask;
    }
    state[0] = (state[0] + a) & mask;
    state[1] = (state[1] + b) & mask;
    state[2] = (state[2] + c) & mask;
    state[3] = (state[3] + d) & mask;
    state[4] = (state[4] + e) & mask;
    state[5] = (state[5] + f) & mask;
    state[6] = (state[6] + g) & mask;
    state[7] = (state[7] + h) & mask;
}

void sha256_start(void) { memcpy(state, parameters, 8 * sizeof(unsigned)); }

/* Finish a stream whose full 64-byte blocks have already been processed.
 * Append the stop bit, zero fill and the big-endian length in bits. */
void sha256_finish(char *tail, size_t length, char *digest)
{
    int count = length % 64;
    int end = count < 56 ? 64 : 128;
    char block[128];
    memset(block, 0, end);
    memcpy(block, tail, count);
    block[count] = -128;
    put_be(block + end - 8, length >> 29);
    put_be(block + end - 4, length << 3);
    sha256_block(block);
    if (end == 128) sha256_block(block + 64);

    int i;
    for (i = 0; i < 8; i++)
        put_be(digest + (i * 4), state[i]);
}
#endif
