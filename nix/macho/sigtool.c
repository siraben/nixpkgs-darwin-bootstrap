/* Nixpkgs signingUtils needs two operations before C++ and OpenSSL exist.
 * Check for installable thin images, then replace their ad hoc signatures.
 * Keep allocation here so the seed needs no separate codesign_allocate. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "macho.h"
#include "code-directory.h"

#define CPU_ARM64 0x0100000c
#define MH_BUNDLE 8
#define MAX_IMAGE (1u << 30)
#define CD_HEADER 88
#define LLVM_DIRECTORY 24

struct signature
{
    struct command cmd;
    unsigned offset, size;
};

static char *path, *temporary;

static void fail(const char *reason)
{
    if (temporary) unlink(temporary);
    fprintf(stderr, "sigtool: %s: %s\n", path, reason);
    exit(2);
}

static const char *name(const char *file)
{
    const char *slash = strrchr(file, '/');
    return slash ? slash + 1 : file;
}

static void read_all(int fd, void *buffer, unsigned size)
{
    char *p = buffer;
    while (size)
    {
        long n = read(fd, p, size);
        if (n <= 0) fail("short read");
        p += n;
        size -= n;
    }
}

static void write_all(int fd, char *p, unsigned size)
{
    while (size)
    {
        long n = write(fd, p, size);
        if (n <= 0) fail("short write");
        p += n;
        size -= n;
    }
}

/* A fixup can change the bytes covered by a linker signature. Only replace
 * the single, ad hoc CodeDirectory format emitted by our linker and LLVM.
 * Refuse certificates, entitlements and other extra slots. */
static void check_signature(int fd, struct signature *sig)
{
    char blob[LLVM_DIRECTORY + CD_HEADER];
    if (sig->size < sizeof blob || lseek(fd, sig->offset, SEEK_SET) != sig->offset)
        fail("short signature");
    read_all(fd, blob, sizeof blob);
    unsigned size = big(blob + 4), offset = big(blob + 16);
    if (big(blob) != 0xfade0cc0 || size > sig->size || big(blob + 8) != 1 ||
        big(blob + 12) || (offset != DIRECTORY && offset != LLVM_DIRECTORY) ||
        size < offset + CD_HEADER)
        fail("expected one embedded CodeDirectory");
    char *cd = blob + offset;
    unsigned hashes = big(cd + 16), pages = (sig->offset + PAGE - 1) / PAGE;
    if (big(cd) != 0xfade0c02 || big(cd + 4) != size - offset ||
        big(cd + 8) != 0x20400 || big(cd + 12) != 0x20002 ||
        big(cd + 20) != CD_HEADER || hashes <= CD_HEADER || hashes > size - offset ||
        big(cd + 24) || big(cd + 28) != pages ||
        pages * HASH != size - offset - hashes || big(cd + 32) != sig->offset ||
        cd[36] != HASH || cd[37] != 2 || cd[39] != 12)
        fail("unsupported linker signature");
}

/* Keep __TEXT and the loader tables in place. An unsigned file must have
 * room for one more load command before the first file-backed section. */
static struct signature *layout(int fd, struct header *h, unsigned size,
                                struct segment **text, struct segment **linkedit)
{
    char *p = (char *)(h + 1), *end = p + h->size;
    unsigned first = size, last = 0;
    struct signature *sig = NULL;
    for (unsigned i = 0; i < h->count; ++i)
    {
        struct command *cmd = (void *)p;
        if ((size_t)(end - p) < sizeof *cmd || cmd->size < sizeof *cmd ||
            cmd->size > end - p || cmd->size % 8)
            fail("invalid load command");
        if (cmd->kind == LC_CODE_SIGNATURE)
        {
            if (sig || cmd->size != sizeof *sig) fail("invalid signature command");
            sig = (void *)cmd;
        }
        if (cmd->kind == LC_SEGMENT_64)
        {
            struct segment *s = (void *)cmd;
            if (cmd->size < sizeof *s ||
                sizeof *s + (uint64_t)s->count * sizeof(struct section) != cmd->size ||
                s->offset > size || s->filesize > size - s->offset)
                fail("invalid segment");
            if (!strncmp(s->name, "__LINKEDIT", 16))
            {
                if (*linkedit || s->count || s->offset + s->filesize != size)
                    fail("invalid __LINKEDIT");
                *linkedit = s;
            }
            else if (s->offset + s->filesize > last)
                last = s->offset + s->filesize;
            if (!strncmp(s->name, "__TEXT", 16))
            {
                if (*text || s->offset || !s->filesize) fail("invalid __TEXT");
                *text = s;
                /* A library that only re-exports symbols can have no
                 * sections. Its header must still fit inside __TEXT. */
                if (h->type == MH_DYLIB && !s->count) first = s->filesize;
                struct section *sec = (void *)(s + 1);
                for (unsigned j = 0; j < s->count; ++j)
                {
                    if (!sec[j].size) continue;
                    if (sec[j].offset > s->filesize ||
                        sec[j].size > s->filesize - sec[j].offset)
                        fail("invalid text section");
                    if (sec[j].offset < first) first = sec[j].offset;
                }
            }
        }
        p += cmd->size;
    }
    unsigned used = sizeof *h + h->size;
    if (p != end || !*text || !*linkedit || first == size || first < used ||
        last > (*linkedit)->offset)
        fail("unsupported image layout");
    if (sig)
    {
        if (sig->offset < (*linkedit)->offset || sig->offset > size ||
            sig->offset % 16 || sig->size != size - sig->offset)
            fail("signature must end the image");
        check_signature(fd, sig);
    }
    else
    {
        if (first - used < sizeof *sig) fail("no space for signature command");
        sig = (void *)end;
        read_all(fd, sig, sizeof *sig);
        if (sig->cmd.kind || sig->cmd.size || sig->offset || sig->size)
            fail("header padding is in use");
        sig->cmd.kind = LC_CODE_SIGNATURE;
        sig->cmd.size = sizeof *sig;
        sig->offset = (size + 15) & ~15u;
        h->count++;
        h->size += sizeof *sig;
    }
    return sig;
}

/* Unlike the first linker, LLVM can end its loader tables partway through
 * a page. Hash only the bytes before LC_CODE_SIGNATURE.dataoff. */
static void copy_pages(int input, int output, struct header *h, unsigned size,
                       unsigned limit, char *slots)
{
    if (lseek(input, 0, SEEK_SET) != 0) fail("cannot rewind");
    unsigned header = sizeof *h + h->size;
    for (unsigned pos = 0; pos < limit; pos += PAGE, slots += HASH)
    {
        char page[PAGE];
        unsigned n = limit - pos < PAGE ? limit - pos : PAGE;
        unsigned bytes = size - pos < n ? size - pos : n;
        read_all(input, page, bytes);
        if (bytes < n) memset(page + bytes, 0, n - bytes);
        if (pos < header)
            memcpy(page, (char *)h + pos, header - pos < n ? header - pos : n);
        write_all(output, page, n);
        if (n == PAGE)
            hash_page(page, slots);
        else
        {
            sha256_start();
            unsigned i = 0;
            for (; i + 64 <= n; i += 64)
                sha256_block(page + i);
            sha256_finish(page + i, n, slots);
        }
    }
}

static void process(int fd, struct header *h, unsigned size, unsigned mode,
                    const char *id)
{
    struct segment *text = NULL, *linkedit = NULL;
    struct signature *sig = layout(fd, h, size, &text, &linkedit);
    if (!id) return;
    unsigned limit = sig->offset, pages = (limit + PAGE - 1) / PAGE;
    unsigned hashes = (CD_HEADER + strlen(id) + 1 + 15) & ~15u;
    if (hashes < SLOTS) hashes = SLOTS;
    unsigned length = hashes + pages * HASH;
    sig->size = (DIRECTORY + length + 15) & ~15u;
    linkedit->filesize = limit + sig->size - linkedit->offset;
    /* Arm64 maps 16 KiB pages. The CodeDirectory still hashes 4 KiB
     * slots on both architectures. */
    unsigned page = h->cpu == CPU_ARM64 ? 16384 : PAGE;
    linkedit->vmsize = (linkedit->filesize + page - 1) & ~(page - 1);

    /* Start with the seed's CodeDirectory and size its identifier to the
     * installed filename. A dylib or bundle is never the main executable. */
    char *blob = calloc(sig->size, 1);
    if (!blob || !init_sha256()) fail("out of memory");
    prepare_signature(blob, pages * PAGE, text->filesize);
    char *cd = blob + DIRECTORY;
    put_be(blob + 4, DIRECTORY + length);
    put_be(cd + 4, length);
    put_be(cd + 16, hashes);
    put_be(cd + 32, limit);
    if (h->type != MH_EXECUTE) put_be(cd + 84, 0);
    memset(cd + CD_HEADER, 0, hashes - CD_HEADER);
    memcpy(cd + CD_HEADER, id, strlen(id));

    /* Publish a fresh inode only after the complete signature is on disk.
     * The kernel may already have cached the installed program's pages. */
    unsigned prefix = name(path) - path;
    char *tmp = malloc(prefix + sizeof ".sigtool.XXXXXX");
    if (!tmp) fail("out of memory");
    memcpy(tmp, path, prefix);
    strcpy(tmp + prefix, ".sigtool.XXXXXX");
    int out = mkstemp(tmp);
    if (out < 0) fail("cannot create temporary file");
    temporary = tmp;
    copy_pages(fd, out, h, size, limit, cd + hashes);
    write_all(out, blob, sig->size);
    if (fchmod(out, mode & 0777) || close(out) || rename(tmp, path))
        fail("cannot replace file");
}

int main(int argc, char **argv)
{
    int check = !strcmp(name(argv[0]), "sigtool");
    const char *id = NULL;
    const char *usage = check ? "sigtool --file FILE check-requires-signature"
                              : "codesign -f [-i IDENTIFIER] -s - FILE";
    if (argc == 2 && (!strcmp(argv[1], "--help") || !strcmp(argv[1], "-h")))
    {
        puts(usage);
        return 0;
    }
    if (check && argc == 4 && !strcmp(argv[1], "--file") &&
        !strcmp(argv[3], "check-requires-signature"))
        path = argv[2];
    else if (!check && (argc == 5 || argc == 7) && !strcmp(argv[1], "-f") &&
             (argc == 5 || !strcmp(argv[2], "-i")) && !strcmp(argv[argc - 3], "-s") &&
             !strcmp(argv[argc - 2], "-"))
    {
        /* The Nixpkgs unpacker signs FILE.new with FILE's final basename. */
        path = argv[argc - 1];
        id = argc == 7 ? argv[3] : name(path);
        if (!*id || strlen(id) > 255) fail("invalid identifier");
    }
    else
    {
        fprintf(stderr, "usage: %s\n", usage);
        return 2;
    }

    struct stat st, original;
    if (lstat(path, &original) || !S_ISREG(original.st_mode))
        fail("expected a regular file");
    int fd = open(path, O_RDONLY, 0);
    if (fd < 0 || fstat(fd, &st) || st.st_dev != original.st_dev ||
        st.st_ino != original.st_ino || st.st_size < 0)
        fail("cannot open file");
    struct header head = {0};
    uint64_t size = st.st_size;
    read_all(fd, &head, size < sizeof head ? size : sizeof head);
    if (head.magic != MH_MAGIC_64)
    {
        if (head.magic == 0xbebafeca || head.magic == 0xbfbafeca ||
            head.magic == 0xfeedface || head.magic == 0xcffaedfe)
            fail("expected a thin 64-bit image");
        if (check) return 1;
        fail("not a Mach-O file");
    }
    if (size < sizeof head || (head.cpu != CPU_X86_64 && head.cpu != CPU_ARM64) ||
        head.size > size - sizeof head || head.size > 8 * 1024 * 1024)
        fail("invalid x86_64 or arm64 header");
    if (head.type == MH_OBJECT && check) return 1;
    if (head.type != MH_EXECUTE && head.type != MH_DYLIB && head.type != MH_BUNDLE)
        fail("unsupported file type");
    if (size > MAX_IMAGE || (st.st_mode & (S_ISUID | S_ISGID)))
        fail("unsupported size or mode");
    struct header *h = malloc(sizeof head + head.size + sizeof(struct signature));
    if (!h) fail("out of memory");
    *h = head;
    read_all(fd, h + 1, head.size);
    process(fd, h, size, st.st_mode, id);
    return 0;
}
