/* Size the Darwin header using the report from m1-to-hex2. The
 * first byte of code follows a 1024-byte header at 0x600000. Read the
 * assembler report on stdin, write the new hex2 template and print the
 * file offset up to which the caller must zero-pad the unsigned image. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "macho-layout.h"
static unsigned char image[HEADER];

static void fail(const char *why)
{
    fprintf(stderr, "macho-layout: %s\n", why);
    exit(1);
}

static int digit(int c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    fail("invalid hexadecimal digit");
    return 0;
}

static void expect(FILE *f, const char *s)
{
    while (*s)
        if (fgetc(f) != *s++) fail("unexpected input");
}

static unsigned long number(int delimiter)
{
    int c, n = 0;
    unsigned long v = 0;
    while ((c = getchar()) != delimiter)
    {
        if (++n > 8) fail("address out of range");
        v = v * 16 + digit(c);
    }
    if (!n) fail("missing address");
    return v;
}

static void load(const char *path)
{
    int i, hi;
    FILE *f = fopen(path, "rb");
    if (!f) fail("cannot read template");
    expect(f, ":MACHO_base\n");
    for (i = 0; i < HEADER; i++)
    {
        hi = digit(fgetc(f));
        image[i] = hi * 16 + digit(fgetc(f));
        if (fgetc(f) != ((i % 16 == 15) ? '\n' : ' ')) fail("invalid template");
    }
    expect(f, ":MACHO_text\n");
    if (fgetc(f) != EOF) fail("trailing template bytes");
    fclose(f);
}

static void store(const char *path)
{
    const char *hex = "0123456789abcdef";
    char line[48];
    int i;
    FILE *f = fopen(path, "wb");
    if (!f) fail("cannot create header");
    fputs(":MACHO_base\n", f);
    for (i = 0; i < HEADER; i++)
    {
        int j = (i % 16) * 3;
        line[j] = hex[image[i] / 16];
        line[j + 1] = hex[image[i] % 16];
        line[j + 2] = j == 45 ? '\n' : ' ';
        if (j == 45 && fwrite(line, 1, 48, f) != 48) fail("short write");
    }
    fputs(":MACHO_text\n", f);
    if (fclose(f)) fail("write error");
}

static void field(int offset, unsigned long old, unsigned long value)
{
    int i;
    for (i = 0; i < 8; i++)
    {
        if (image[offset + i] != (old & 255)) fail("unexpected segment layout");
        image[offset + i] = value & 255;
        value >>= 8;
        old >>= 8;
    }
}

/* hex2 stops after the last byte of data. Fill the remainder of the
 * segment with zeroes. Never shrink a file that exceeds the layout. */
static void pad(const char *path, const char *size)
{
    char *end;
    unsigned long limit = strtoul(size, &end, 10);
    if (*end || !limit || limit % ALIGN || limit > 0xffffffffUL)
        fail("invalid segment end");
    int fd = open(path, O_WRONLY);
    if (fd < 0) fail("cannot open program");
    long length = lseek(fd, 0, SEEK_END);
    if (length < HEADER || (unsigned long)length > limit || limit - length > ALIGN)
        fail("program does not fit layout");
    if (ftruncate(fd, limit) || close(fd)) fail("cannot pad program");
}

int main(int argc, char **argv)
{
    unsigned long data, end, text_size, data_size, padded;
    /* Offset of vmaddr within each LC_SEGMENT_64, plus the __text section. */
    int text_vm = 0x80, section = 0xd0, data_vm = 0x118, link_vm = 0x160;
    if (argc == 4 && !strcmp(argv[1], "--pad"))
    {
        pad(argv[2], argv[3]);
        return 0;
    }
    if (argc != 3) fail("expected input and output templates");
    expect(stdin, "DATA_VMADDR=");
    data = number(' ');
    expect(stdin, "DATA_END=");
    end = number('\n');
    if (getchar() != EOF || data < BASE + HEADER || data % ALIGN || end < data)
        fail("invalid assembler report");
    text_size = data - BASE;
    data_size = end - data;
    padded = (data_size + ALIGN - 1) / ALIGN * ALIGN;
    if (!padded) padded = ALIGN;
    if (data + padded > 0xffffffffUL) fail("image exceeds 32-bit relocation range");

    load(argv[1]);
    field(text_vm, BASE, BASE);
    field(text_vm + 8, 0x800000, text_size);
    field(text_vm + 24, 0x800000, text_size);
    field(section, BASE + HEADER, BASE + HEADER);
    field(section + 8, 0x800000 - HEADER, text_size - HEADER);
    field(data_vm, BASE + 0x800000, data);
    field(data_vm + 8, 0x2000000, padded);
    field(data_vm + 16, 0x800000, text_size);
    field(data_vm + 24, 0x2000000, padded);
    field(link_vm, BASE + 0x2800000, data + padded);
    field(link_vm + 16, 0x2800000, text_size + padded);
    store(argv[2]);
    printf("%ld\n", text_size + padded);
    return 0;
}
