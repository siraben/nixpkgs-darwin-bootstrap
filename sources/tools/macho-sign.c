/* macho-sign INPUT OUTPUT
 *
 * Add a deterministic ad hoc signature to an x86_64 bootstrap executable.
 * The linker already reserves header space and pads the file to the start
 * of an empty __LINKEDIT segment. Fill in the load command, hash the
 * resulting pages and append a CodeDirectory. No key or certificate is
 * involved. The signature lets Darwin check the executable's own bytes.
 *
 * This is M2-Planet C. An unsigned word is 64 bits here. SHA-256 uses
 * 32-bit words, so reduce additions and rotations explicitly.
 */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define PAGE 4096
#define HASH 32
#define HEADER 32
#define SEGMENT 25
#define SIGNATURE 29

void fail(char* message)
{
    fputs("macho-sign: ", stderr);
    fputs(message, stderr);
    fputs("\n", stderr);
    exit(1);
}

/* Mach-O fields are little endian. Code signing blobs and SHA-256
 * blocks are big endian. None of these fields require aligned loads. */
int little(char* p)
{
    unsigned hi = p[3] & 255;
    return (hi << 24) | ((p[2] & 255) << 16) | ((p[1] & 255) << 8) | (p[0] & 255);
}

void put_le(char* p, unsigned value)
{
    p[0] = value;
    p[1] = value >> 8;
    p[2] = value >> 16;
    p[3] = value >> 24;
}

unsigned big(char* p)
{
    unsigned hi = p[0] & 255;
    return (hi << 24) | ((p[1] & 255) << 16) | ((p[2] & 255) << 8) | (p[3] & 255);
}

void put_be(char* p, unsigned value)
{
    p[0] = value >> 24;
    p[1] = value >> 16;
    p[2] = value >> 8;
    p[3] = value;
}

/* FIPS 180-4 sections 4.2.2 and 5.3.3. The first eight words are
 * the initial state. The remaining 64 are the round constants. */
unsigned mask;
unsigned* parameters;
unsigned* state;
unsigned* words;
char* padding;

void init_sha256(void)
{
    char* table = "\x6a\x09\xe6\x67\xbb\x67\xae\x85\x3c\x6e\xf3\x72\xa5\x4f\xf5\x3a"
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
    padding = calloc(64, 1);
    if (!parameters || !state || !words || !padding) fail("out of memory");
    int i = 0;
    while (i < 72)
    {
        parameters[i] = big(table + (i * 4));
        i = i + 1;
    }
    /* Every code page is exactly 4096 bytes. Its padding is one block. */
    padding[0] = -128; /* 0x80 */
    put_be(padding + 60, PAGE * 8);
}

unsigned rotate(unsigned x, int n)
{
    return ((x >> n) | (x << (32 - n))) & mask;
}

void compress(char* block)
{
    int i = 0;
    while (i < 16)
    {
        words[i] = big(block + (i * 4));
        i = i + 1;
    }
    while (i < 64)
    {
        unsigned x = words[i - 15];
        unsigned y = words[i - 2];
        unsigned s0 = rotate(x, 7) ^ rotate(x, 18) ^ (x >> 3);
        unsigned s1 = rotate(y, 17) ^ rotate(y, 19) ^ (y >> 10);
        words[i] = (words[i - 16] + s0 + words[i - 7] + s1) & mask;
        i = i + 1;
    }

    unsigned a = state[0];
    unsigned b = state[1];
    unsigned c = state[2];
    unsigned d = state[3];
    unsigned e = state[4];
    unsigned f = state[5];
    unsigned g = state[6];
    unsigned h = state[7];
    i = 0;
    while (i < 64)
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
        i = i + 1;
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

void hash_page(char* page, char* digest)
{
    memcpy(state, parameters, 8 * sizeof(unsigned));
    int i = 0;
    while (i < PAGE)
    {
        compress(page + i);
        i = i + 64;
    }
    compress(padding);
    i = 0;
    while (i < 8)
    {
        put_be(digest + (i * 4), state[i]);
        i = i + 1;
    }
}

/* Only accept our two thin executable layouts. Both start with
 * __PAGEZERO and __TEXT. The smaller patcher omits __DATA. */
int prepare_header(char* page, int limit, int blob_size)
{
    if (memcmp(page, "\xcf\xfa\xed\xfe\x07\x00\x00\x01", 8) != 0)
        fail("expected an Intel Mach-O");
    if (little(page + 12) != 2) fail("expected an executable");
    int count = little(page + 16);
    int size = little(page + 20);
    int code = 712;
    if (count == 14)
    {
        code = 1024;
        if (size != 720) fail("unexpected commands");
    }
    else if ((count != 13) || (size != 648))
        fail("unexpected commands");

    int end = HEADER + size;
    int pos = HEADER;
    int i = 0;
    char* linkedit = NULL;
    int text = 0;
    while (i < count)
    {
        if (pos > end - 8) fail("missing command");
        char* p = page + pos;
        int length = little(p + 4);
        if ((length < 8) || (length > (end - pos))) fail("bad command length");
        if (little(p) == SIGNATURE) fail("already signed");
        if (little(p) == SEGMENT)
        {
            if (length < 72) fail("short segment");
            if (strncmp(p + 8, "__TEXT", 16) == 0)
            {
                if (text != 0) fail("duplicate text");
                if ((length != 152) || (little(p + 64) != 1)) fail("bad text segment");
                if (little(p + 120) != code) fail("unexpected code offset");
                if ((little(p + 40) != 0) || (little(p + 44) != 0))
                    fail("bad text offset");
                if (little(p + 52) != 0) fail("text too large");
                text = little(p + 48);
                if ((text < PAGE) || (text > limit)) fail("bad text size");
            }
            if (strncmp(p + 8, "__LINKEDIT", 16) == 0)
            {
                if (length != 72) fail("unexpected linkedit");
                if (linkedit != NULL) fail("duplicate linkedit");
                linkedit = p;
            }
        }
        pos = pos + length;
        i = i + 1;
    }
    if ((pos != end) || (linkedit == NULL)) fail("missing linkedit");
    if (text == 0) fail("missing text");
    if ((little(linkedit + 40) != limit) || (little(linkedit + 44) != 0))
        fail("wrong linkedit offset");
    if ((little(linkedit + 48) != 0) || (little(linkedit + 52) != 0))
        fail("linkedit is not empty");
    i = 0;
    while (i < 16)
    {
        if (page[end + i] != 0) fail("header padding in use");
        i = i + 1;
    }

    /* The header itself is in page zero. Finish it before hashing. */
    put_le(page + 16, count + 1);
    put_le(page + 20, size + 16);
    put_le(page + end, SIGNATURE);
    put_le(page + end + 4, 16);
    put_le(page + end + 8, limit);
    put_le(page + end + 12, blob_size);
    put_le(linkedit + 32, ((blob_size + 16383) / 16384) * 16384);
    put_le(linkedit + 36, 0);
    put_le(linkedit + 48, blob_size);
    return text;
}

/* One SuperBlob entry points to a version 0x20400 CodeDirectory.
 * Its 88-byte header and 16-byte identifier precede the page hashes. */
#define DIRECTORY 20
#define SLOTS 104

char* prepare_signature(char* blob, int limit, int text)
{
    int pages = limit / PAGE;
    int length = SLOTS + (pages * HASH);
    put_be(blob, 0xfade0cc0);
    put_be(blob + 4, DIRECTORY + length);
    put_be(blob + 8, 1);
    put_be(blob + 16, DIRECTORY);

    char* cd = blob + DIRECTORY;
    put_be(cd, 0xfade0c02);
    put_be(cd + 4, length);
    put_be(cd + 8, 0x20400);
    put_be(cd + 12, 0x20002); /* CS_ADHOC | CS_LINKER_SIGNED */
    put_be(cd + 16, SLOTS);
    put_be(cd + 20, 88);
    put_be(cd + 28, pages);
    put_be(cd + 32, limit);
    cd[36] = HASH;
    cd[37] = 2; /* SHA-256 */
    cd[39] = 12;
    put_be(cd + 76, text);
    put_be(cd + 84, 1); /* main executable */
    memcpy(cd + 88, "darwin-stage0", 13);
    return cd + SLOTS;
}

/* Most of an early executable is zero-filled address space. Hash
 * the all-zero page once, and keep the corresponding output sparse. */
int empty_page(void* data)
{
    unsigned* p = data;
    int n = PAGE / sizeof(unsigned);
    int i = 0;
    while (i < n)
    {
        if (p[i] != 0) return 0;
        i = i + 1;
    }
    return 1;
}

void read_page(int fd, char* page)
{
    int pos = 0;
    while (pos < PAGE)
    {
        int n = read(fd, page + pos, PAGE - pos);
        if (n <= 0) fail("short read");
        pos = pos + n;
    }
}

void write_at(int fd, int pos, char* data, int size)
{
    if (lseek(fd, pos, SEEK_SET) != pos) fail("cannot seek");
    int offset = 0;
    while (offset < size)
    {
        int n = write(fd, data + offset, size - offset);
        if (n <= 0) fail("short write");
        offset = offset + n;
    }
}

int main(int argc, char** argv)
{
    if (argc != 3) fail("usage: macho-sign INPUT OUTPUT");
    int input = open(argv[1], O_RDONLY, 0);
    if (input < 0) fail("cannot open input");
    int limit = lseek(input, 0, SEEK_END);
    if ((limit < PAGE) || (limit > 536870912)) fail("invalid file size");
    if ((limit % PAGE) != 0) fail("incomplete page");
    if (lseek(input, 0, SEEK_SET) != 0) fail("cannot rewind");
    int size = 128 + ((limit / PAGE) * HASH);
    char* blob = calloc(size, 1);
    char* page = calloc(PAGE, 1);
    char* zeros = calloc(HASH, 1);
    if (!blob || !page || !zeros) fail("out of memory");
    init_sha256();
    hash_page(page, zeros);
    read_page(input, page);
    int text = prepare_header(page, limit, size);
    char* slot = prepare_signature(blob, limit, text);
    int output = open(argv[2], O_WRONLY | O_CREAT | O_EXCL, 493);
    if (output < 0) fail("cannot create output");

    int pos = 0;
    while (pos < limit)
    {
        if (pos != 0) read_page(input, page);
        if (empty_page(page))
            memcpy(slot, zeros, HASH);
        else
        {
            hash_page(page, slot);
            write_at(output, pos, page, PAGE);
        }
        slot = slot + HASH;
        pos = pos + PAGE;
    }
    write_at(output, limit, blob, size);
    close(input);
    if (close(output) != 0) fail("cannot close output");
    return 0;
}
