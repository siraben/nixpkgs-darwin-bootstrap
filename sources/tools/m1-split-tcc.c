/* The M2libc version already buffers stdio. The TinyCC runtime uses one
 * system call per byte, so adapt the same splitter to block transfers. */
#include "boot-stream.h"
#define fgetc stream_get
#define fputc(c, f) stream_put(c)
#define main split_main
#include "m1-split.c"
#undef main

int main(int argc, char **argv)
{
    int status = split_main(argc, argv);
    stream_flush();
    return status;
}
