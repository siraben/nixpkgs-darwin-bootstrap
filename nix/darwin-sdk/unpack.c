/* Read the pinned macOS SDK installer without running any installer code.
 * XAR locates Payload. PBZX splits its cpio stream into independent XZ
 * blocks. A cpio entry can straddle any number of block boundaries.
 */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <xz.h>
#include <zlib.h>

static void fail(const char *what)
{
    fprintf(stderr, "unpack-sdk: %s\n", what);
    exit(1);
}

static void *allocate(size_t size)
{
    void *p = malloc(size);
    if (!p) fail("out of memory");
    return p;
}

/* XAR and PBZX store numbers most significant byte first. Bound every
 * field before using it as a buffer size or file offset. */
static size_t number(const unsigned char *bytes, int count, size_t limit)
{
    size_t value = 0;
    while (count--)
    {
        value = 256 * value + *bytes++;
        if (value > limit) fail("oversized archive field");
    }
    return value;
}

static FILE *package;

static void read_package(void *dst, size_t n)
{
    if (fread(dst, 1, n, package) != n) fail("truncated package");
}

/* This XAR has a flat table of files. Its decimal offsets are relative
 * to the first byte after the compressed table of contents. */
static size_t field(char *entry, const char *tag)
{
    char *p = strstr(entry, tag);
    if (!p) fail("missing XAR field");
    p += strlen(tag);
    char *end;
    unsigned long size = strtoul(p, &end, 10);
    if (end == p || *end != '<' || size > 1024 * 1024 * 1024) fail("bad XAR field");
    return size;
}

static size_t find_payload(void)
{
    unsigned char header[28];
    read_package(header, sizeof header);
    if (memcmp(header, "xar!", 4) || number(header + 4, 2, 65535) != sizeof header ||
        number(header + 6, 2, 65535) != 1)
        fail("expected XAR version 1");
    size_t packed = number(header + 8, 8, 1024 * 1024);
    uLongf size = number(header + 16, 8, 1024 * 1024);
    unsigned char *data = allocate(packed);
    char *toc = allocate(size + 1);
    read_package(data, packed);
    uLongf n = size;
    if (uncompress((Bytef *)toc, &n, data, packed) != Z_OK || n != size)
        fail("invalid XAR table");
    free(data);
    toc[n] = 0;

    char *p = toc;
    while ((p = strstr(p, "<file ")))
    {
        char *end = strstr(p, "</file>");
        if (!end) fail("unfinished XAR entry");
        *end = 0;
        if (strstr(p, "<name>Payload</name>"))
        {
            size_t offset = field(p, "<offset>");
            size_t length = field(p, "<length>");
            if (!strstr(p, "style=\"application/octet-stream\"") ||
                length != field(p, "<size>"))
                fail("expected uncompressed Payload");
            free(toc);
            if (fseek(package, sizeof header + packed + offset, SEEK_SET))
                fail("cannot seek to Payload");
            return length;
        }
        p = end + 1;
    }
    fail("missing XAR Payload");
    return 0;
}

static size_t remaining, block_size;
static struct xz_dec *decoder;
static unsigned char *packed, *block;
static size_t pos, available;

static void read_payload(void *dst, size_t size)
{
    if (size > remaining) fail("truncated PBZX stream");
    read_package(dst, size);
    remaining -= size;
}

static void next_block(void)
{
    unsigned char header[16];
    read_payload(header, sizeof header);
    available = number(header, 8, block_size);
    size_t length = number(header + 8, 8, block_size);
    if (!available || !length) fail("empty PBZX block");
    pos = 0;
    if (length == available)
    {
        read_payload(block, length);
        return;
    }
    read_payload(packed, length);
    struct xz_buf b = {packed, 0, length, block, 0, available};
    if (xz_dec_run(decoder, &b) != XZ_STREAM_END || b.in_pos != length ||
        b.out_pos != available)
        fail("bad XZ block");
}

/* Read, copy to a file, or skip bytes from the uncompressed stream. */
static void transfer(void *destination, int fd, size_t count)
{
    unsigned char *dst = destination;
    while (count)
    {
        if (pos == available) next_block();
        size_t n = available - pos;
        if (n > count) n = count;
        if (dst)
        {
            memcpy(dst, block + pos, n);
            dst += n;
        }
        if (fd >= 0 && write(fd, block + pos, n) != (ssize_t)n) fail("short write");
        pos += n;
        count -= n;
    }
}

/* The old portable ASCII cpio format uses fixed-width octal fields.
 * Unlike binary cpio, it inserts no padding between files. */
struct entry
{
    char magic[6], device[6], inode[6], mode[6], uid[6], gid[6], links[6], rdev[6];
    char mtime[11], namesize[6], filesize[11];
};

static size_t octal(const char *text, int n)
{
    size_t value = 0;
    while (n--)
    {
        if (*text < '0' || *text > '7') fail("invalid cpio number");
        value = value * 8 + *text++ - '0';
    }
    return value;
}

static int under(const char *name, const char *directory)
{
    size_t n = strlen(directory);
    return !strncmp(name, directory, n) && (!name[n] || name[n] == '/');
}

/* Parents precede children. Never write through an archived symlink. */
static int check_path(char *path)
{
    int depth = 0;
    struct stat st;
    char *name = path;
    for (;;)
    {
        if (!*name || *name == '/' || under(name, ".") || under(name, ".."))
            fail("unsafe SDK path");
        char *slash = strchr(name, '/');
        if (!slash) return depth;
        depth++;
        *slash = 0;
        if (lstat(path, &st) || !S_ISDIR(st.st_mode)) fail("bad SDK parent directory");
        *slash = '/';
        name = slash + 1;
    }
}

/* Frameworks use relative links, including ".." to reach a parent. */
static void check_link(const char *target, int depth)
{
    if (*target == '/') fail("absolute SDK link");
    while (*target)
    {
        if (under(target, ".."))
        {
            if (!depth) fail("link outside SDK");
            depth--;
        }
        else if (*target != '/' && !under(target, "."))
            depth++;
        const char *slash = strchr(target, '/');
        if (!slash) break;
        target = slash + 1;
    }
}

static void unpack(const char *prefix)
{
    struct entry file;
    char name[1024], target[1024];
    size_t prefix_len = strlen(prefix);
    if (!prefix_len || prefix[prefix_len - 1] != '/')
        fail("expected a directory prefix");
    int found = 0;
    for (;;)
    {
        transfer(&file, -1, sizeof file);
        if (memcmp(file.magic, "070707", 6)) fail("expected ASCII cpio");
        size_t n = octal(file.namesize, 6);
        size_t size = octal(file.filesize, 11);
        if (!n || n > sizeof name) fail("bad name length");
        transfer(name, -1, n);
        if (name[n - 1] || strlen(name) != n - 1) fail("bad cpio name");
        if (!strcmp(name, "TRAILER!!!"))
        {
            if (!found) fail("missing SDK contents");
            if (size || remaining) fail("premature cpio trailer");
            while (pos < available)
                if (block[pos++]) fail("data after cpio trailer");
            return;
        }

        /* Match the exclusions in Nixpkgs' apple-sdk/common/fetch-sdk.nix. */
        if (strncmp(name, prefix, prefix_len))
        {
            transfer(NULL, -1, size);
            continue;
        }
        char *path = name + prefix_len;
        if (under(path, "..") || under(path, ".")) fail("unsafe SDK path");
        if (*path == '.' || under(path, "usr/bin") || under(path, "usr/share") ||
            under(path, "System/Library/Perl"))
        {
            transfer(NULL, -1, size);
            continue;
        }
        int depth = check_path(path);
        int mode = octal(file.mode, 6);
        if (S_ISDIR(mode))
        {
            if (size || mkdir(path, 0755)) fail(path);
        }
        else if (S_ISLNK(mode))
        {
            if (!size || size >= sizeof target) fail("bad link length");
            transfer(target, -1, size);
            target[size] = 0;
            if (strlen(target) != size) fail("bad cpio link");
            check_link(target, depth);
            if (symlink(target, path)) fail(path);
        }
        else if (S_ISREG(mode))
        {
            int fd =
                open(path, O_WRONLY | O_CREAT | O_EXCL, (mode & 0100) ? 0755 : 0644);
            if (fd < 0) fail(path);
            transfer(NULL, fd, size);
            if (close(fd)) fail(path);
            found = 1;
        }
        else
            fail("unexpected SDK file type");
    }
}

int main(int argc, char **argv)
{
    if (argc != 4) fail("usage: unpack-sdk FILE.pkg PREFIX NEW-DIRECTORY");
    package = fopen(argv[1], "rb");
    if (!package) fail(argv[1]);
    remaining = find_payload();
    unsigned char header[12];
    read_payload(header, sizeof header);
    if (memcmp(header, "pbzx", 4)) fail("expected PBZX");
    block_size = number(header + 4, 8, 16 * 1024 * 1024);
    packed = allocate(block_size);
    block = allocate(block_size);
    xz_crc32_init();
    decoder = xz_dec_init(XZ_SINGLE, 0);
    if (!decoder) fail("cannot initialize XZ decoder");
    if (mkdir(argv[3], 0755) || chdir(argv[3])) fail(argv[3]);
    unpack(argv[2]);
    xz_dec_end(decoder);
    free(packed);
    free(block);
    if (fclose(package)) fail("cannot close package");
    return 0;
}
