/* macho-sign INPUT OUTPUT
 *
 * Add a deterministic ad hoc signature to an x86_64 bootstrap executable.
 * The linker already reserves header space and pads the file to the start
 * of an empty __LINKEDIT segment. Fill in the load command, hash the
 * resulting pages and append a CodeDirectory. No key or certificate is
 * involved. The signature lets Darwin check the executable's own bytes.
 */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "sha256.h"

#define PAGE 4096
#define HEADER 32
#define SEGMENT 25
#define SIGNATURE 29

void fail(char *message)
{
    fputs("macho-sign: ", stderr);
    fputs(message, stderr);
    fputs("\n", stderr);
    exit(1);
}

/* Mach-O fields are little endian. Code signing blobs and SHA-256
 * blocks are big endian. None of these fields require aligned loads. */
int little(char *p)
{
    unsigned hi = p[3] & 255;
    return (hi << 24) | ((p[2] & 255) << 16) | ((p[1] & 255) << 8) | (p[0] & 255);
}

void put_le(char *p, unsigned value)
{
    p[0] = value;
    p[1] = value >> 8;
    p[2] = value >> 16;
    p[3] = value >> 24;
}

void hash_page(char *page, char *digest)
{
    sha256_start();
    int offset;
    for (offset = 0; offset < PAGE; offset = offset + 64)
        sha256_block(page + offset);
    sha256_finish(page, PAGE, digest);
}

/* Only accept our two thin executable layouts. Both start with
 * __PAGEZERO and __TEXT. The smaller patcher omits __DATA. */
int prepare_header(char *page, int limit, int blob_size)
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
    char *linkedit = NULL;
    int text = 0;
    while (i < count)
    {
        if (pos > end - 8) fail("missing command");
        char *p = page + pos;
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

char *prepare_signature(char *blob, int limit, int text)
{
    int pages = limit / PAGE;
    int length = SLOTS + (pages * HASH);
    put_be(blob, 0xfade0cc0);
    put_be(blob + 4, DIRECTORY + length);
    put_be(blob + 8, 1);
    put_be(blob + 16, DIRECTORY);

    char *cd = blob + DIRECTORY;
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
int empty_page(void *data)
{
    unsigned *p = data;
    int n = PAGE / sizeof(unsigned);
    int i = 0;
    while (i < n)
    {
        if (p[i] != 0) return 0;
        i = i + 1;
    }
    return 1;
}

void read_page(int fd, char *page)
{
    int pos = 0;
    while (pos < PAGE)
    {
        int n = read(fd, page + pos, PAGE - pos);
        if (n <= 0) fail("short read");
        pos = pos + n;
    }
}

void write_at(int fd, int pos, char *data, int size)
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

int main(int argc, char **argv)
{
    if (argc != 3) fail("usage: macho-sign INPUT OUTPUT");
    int input = open(argv[1], O_RDONLY, 0);
    if (input < 0) fail("cannot open input");
    long limit = lseek(input, 0, SEEK_END);
    if ((limit < PAGE) || (limit > 536870912)) fail("invalid file size");
    if ((limit % PAGE) != 0) fail("incomplete page");
    if (lseek(input, 0, SEEK_SET) != 0) fail("cannot rewind");
    int size = 128 + ((limit / PAGE) * HASH);
    char *blob = calloc(size, 1);
    char *page = calloc(PAGE, 1);
    char *zeros = calloc(HASH, 1);
    if (!blob || !page || !zeros) fail("out of memory");
    if (!init_sha256()) fail("out of memory");
    hash_page(page, zeros);
    read_page(input, page);
    int text = prepare_header(page, limit, size);
    char *slot = prepare_signature(blob, limit, text);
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
