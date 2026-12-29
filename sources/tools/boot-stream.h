/* Process large objects in blocks. Reset the input cursor after a seek.
 * Buffer stdout explicitly because the bootstrap runtime shares its
 * standard descriptors with programs that also use read and write. */
#ifndef BOOT_STREAM_H
#define BOOT_STREAM_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define BLOCK 65536
static unsigned char *input_block;
static size_t available, cursor;

static void stream_reset(void)
{
    available = 0;
    cursor = 0;
}

static void stream_fail(const char *message)
{
    fprintf(stderr, "%s\n", message);
    exit(1);
}

static void *checked_alloc(size_t bytes)
{
    void *p = malloc(bytes);
    if (!p) stream_fail("out of memory");
    return p;
}

static int stream_get(FILE *f)
{
    if (cursor == available)
    {
        if (!input_block) input_block = checked_alloc(BLOCK);
        available = fread(input_block, 1, BLOCK, f);
        cursor = 0;
        if (!available)
        {
            if (ferror(f)) stream_fail("input error");
            return EOF;
        }
    }
    return input_block[cursor++];
}

static char *output_block;
static size_t pending;

static void stream_flush(void)
{
    if (pending && fwrite(output_block, 1, pending, stdout) != pending)
        stream_fail("short write");
    pending = 0;
}

static void stream_put(int c)
{
    if (!output_block) output_block = checked_alloc(BLOCK);
    output_block[pending++] = c;
    if (pending == BLOCK) stream_flush();
}

static void stream_string(const char *s)
{
    while (*s)
        stream_put(*s++);
}
#endif
