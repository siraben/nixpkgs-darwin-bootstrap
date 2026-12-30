/* Ad hoc signatures for page-aligned Mach-O images. Both linkers
 * finish the load commands before hashing the first page. The caller
 * supplies a zero-filled blob and one digest slot per file page. */
#ifndef BOOT_CODE_DIRECTORY_H
#define BOOT_CODE_DIRECTORY_H
#include "sha256.h"

#define PAGE 4096

void hash_page(char *page, char *digest)
{
    sha256_start();
    int offset;
    for (offset = 0; offset < PAGE; offset = offset + 64)
        sha256_block(page + offset);
    sha256_finish(page, PAGE, digest);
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

#endif
