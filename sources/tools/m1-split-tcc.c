/* TinyCC leaves standard streams unbuffered so stdio and raw system
 * calls can share them. Copy assembly in blocks, as M2libc does. */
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
