/* Link x86_64 Mach-O objects and archives into a signed Darwin executable. */
#include <unistd.h>
#include "ld.h"

const char *output_path = "a.out", *map_path, *sdk;
unsigned deployment = 0x0a0800;
int system_library;

void fail(const char *detail, const char *path)
{
    fprintf(stderr, "ld: %s", detail);
    if (path) fprintf(stderr, ": %s", path);
    fputc('\n', stderr);
    exit(1);
}

void *allocate(size_t count, size_t size)
{
    if (size && count > LIMIT / size) fail("table too large", NULL);
    void *p = calloc(count ? count : 1, size);
    if (!p) fail("out of memory", NULL);
    return p;
}

char *join(const char *a, const char *b, const char *c)
{
    char *s = allocate(strlen(a) + strlen(b) + strlen(c) + 1, 1);
    strcpy(s, a);
    strcat(s, b);
    return strcat(s, c);
}

char *read_file(const char *path, unsigned *length)
{
    FILE *f = fopen(path, "rb");
    if (!f || fseek(f, 0, SEEK_END)) fail("cannot open", path);
    long n = ftell(f);
    if (n < 0 || n > LIMIT) fail("bad file size", path);
    char *p = allocate(n + 1, 1);
    rewind(f);
    if (fread(p, 1, n, f) != (size_t)n || fclose(f)) fail("cannot read", path);
    *length = n;
    return p;
}

/* Mach-O alignments are base-two exponents. */
unsigned align_to(unsigned n, unsigned power)
{
    if (power > 28 || n > LIMIT) fail("image too large", NULL);
    unsigned mask = (1U << power) - 1;
    return (n + mask) & ~mask;
}

unsigned append(Buffer *b, const void *p, unsigned size)
{
    unsigned start = b->size;
    if (size > LIMIT - start) fail("image too large", NULL);
    b->size += size;
    if (b->size > b->capacity)
    {
        unsigned n = b->capacity ? b->capacity : 256;
        while (n < b->size)
            n *= 2;
        b->data = realloc(b->data, n);
        if (!b->data) fail("out of memory", NULL);
        b->capacity = n;
    }
    if (size)
    {
        if (p)
            memcpy(b->data + start, p, size);
        else
            memset(b->data + start, 0, size);
    }
    return start;
}

void byte(Buffer *b, unsigned value)
{
    unsigned char c = value;
    append(b, &c, 1);
}

void string(Buffer *b, const char *s) { append(b, s, strlen(s) + 1); }

static const char *argument(const char *opt, char **argv)
{
    if (!*argv) fail("missing argument", opt);
    return *argv;
}

static unsigned version(const char *s)
{
    unsigned v = 0;
    for (int i = 0; i < 3; ++i)
    {
        char *end;
        unsigned long part = strtoul(s, &end, 10);
        if (end == s || part > 255) fail("bad deployment target", s);
        v |= part << (16 - 8 * i);
        if (!*end) return v;
        if (*end != '.') fail("bad deployment target", s);
        s = end + 1;
    }
    fail("bad deployment target", s);
    return 0;
}

int main(int argc, char **argv)
{
    const char **dirs = allocate(argc, sizeof(char *));
    int ndirs = 0;
    for (int i = 1; i < argc; i++)
    {
        const char *a = argv[i];
        if (!strncmp(a, "-L", 2))
            dirs[ndirs++] = a[2] ? a + 2 : argument(a, argv + ++i);
    }

    for (int i = 1; i < argc; i++)
    {
        const char *a = argv[i];
        if (a[0] != '-')
            add_file(a);
        else if (!strcmp(a, "-o"))
            output_path = argument(a, argv + ++i);
        else if (!strcmp(a, "-map"))
            map_path = argument(a, argv + ++i);
        else if (!strcmp(a, "-syslibroot"))
            sdk = argument(a, argv + ++i);
        else if (!strcmp(a, "-macosx_version_min"))
            deployment = version(argument(a, argv + ++i));
        else if (!strcmp(a, "-arch"))
        {
            if (strcmp(argument(a, argv + ++i), "x86_64"))
                fail("expected -arch x86_64", argv[i]);
        }
        else if (!strcmp(a, "-weak_reference_mismatches"))
        {
            if (strcmp(argument(a, argv + ++i), "non-weak"))
                fail("unsupported weak reference policy", argv[i]);
        }
        else if (!strcmp(a, "-v"))
            fprintf(stderr, "Darwin bootstrap ld (x86_64)\n");
        else if (!strcmp(a, "-lSystem"))
            system_library = 1;
        else if (!strncmp(a, "-L", 2))
        {
            if (!a[2]) ++i;
        }
        else if (!strncmp(a, "-l", 2))
        {
            char *name = join("lib", a + 2, ".a");
            int j;
            for (j = 0; j < ndirs; j++)
            {
                char *path = join(dirs[j], "/", name);
                if (access(path, R_OK) == 0)
                {
                    add_file(path);
                    break;
                }
                free(path);
            }
            if (j == ndirs) fail("library not found", name);
            free(name);
        }
        else if (strcmp(a, "-dynamic") && strcmp(a, "-adhoc_codesign") &&
                 strcmp(a, "-no_compact_unwind") && strcmp(a, "-pie"))
            fail("unsupported option", a);
    }
    resolve();
    layout();
    emit();
    return 0;
}
