/* Hash an archive on standard input. Print the digest alone, in the
 * same lowercase hexadecimal form as the source manifest. */
#include <stdio.h>
#include <unistd.h>
#include "sha256.h"

#define CHUNK 65536

int main(void)
{
    if (!init_sha256()) return 1;
    char *buffer = malloc(CHUNK);
    if (!buffer) return 1;

    sha256_start();
    size_t length = 0;
    char digest[HASH];
    int i;
    while (1)
    {
        /* A short read need not mean end of file. */
        int used = 0;
        while (used < CHUNK)
        {
            int n = read(0, buffer + used, CHUNK - used);
            if (n < 0) return 1;
            if (n == 0) break;
            used += n;
        }
        length += used;
        for (i = 0; i + 64 <= used; i += 64)
            sha256_block(buffer + i);
        if (used < CHUNK)
        {
            sha256_finish(buffer + i, length, digest);
            break;
        }
    }
    char *hex = "0123456789abcdef";
    for (i = 0; i < HASH; i++)
    {
        fputc(hex[(digest[i] >> 4) & 15], stdout);
        fputc(hex[digest[i] & 15], stdout);
    }
    fputc('\n', stdout);
    return 0;
}
