/* Link x86_64 Mach-O objects and archives into a signed Darwin executable. */
#include <unistd.h>
#include "ld.h"

const char *program_name = "ld";
const char *output_path = "a.out", *map_path, *sdk;
unsigned deployment = 0x0a0800;
int system_library, dylib;
uint64_t image_base = EXECUTABLE_BASE;
const char *install_name;
unsigned current_version = 0x10000, compatibility_version = 0x10000;
const char **rpaths;
unsigned nrpaths;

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
        if (end == s || part > (i ? 255 : 65535)) fail("bad deployment target", s);
        v |= part << (16 - 8 * i);
        if (!*end) return v;
        if (*end != '.') fail("bad deployment target", s);
        s = end + 1;
    }
    fail("bad deployment target", s);
    return 0;
}

static int try_library(const char *dir, const char *name)
{
    char *path = join(dir, "/", name);
    if (!access(path, R_OK))
    {
        add_file(path);
        return 1;
    }
    free(path);
    return 0;
}

int main(int argc, char **argv)
{
    rpaths = allocate(argc, sizeof(char *));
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
        else if (!strcmp(a, "-dylib"))
        {
            dylib = 1;
            image_base = 0;
        }
        else if (!strcmp(a, "-install_name") || !strcmp(a, "-dylib_install_name"))
            install_name = argument(a, argv + ++i);
        else if (!strcmp(a, "-current_version") || !strcmp(a, "-dylib_current_version"))
            current_version = version(argument(a, argv + ++i));
        else if (!strcmp(a, "-compatibility_version") ||
                 !strcmp(a, "-dylib_compatibility_version"))
            compatibility_version = version(argument(a, argv + ++i));
        else if (!strcmp(a, "-rpath"))
            rpaths[nrpaths++] = argument(a, argv + ++i);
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
            char *archive = join("lib", a + 2, ".a");
            char *shared = join("lib", a + 2, ".dylib");
            int j;
            for (j = 0; j < ndirs; j++)
                if (try_library(dirs[j], shared) || try_library(dirs[j], archive))
                    break;
            if (j == ndirs) fail("library not found", a);
            free(archive);
            free(shared);
        }
        else if (strcmp(a, "-dynamic") && strcmp(a, "-adhoc_codesign") &&
                 strcmp(a, "-no_compact_unwind") && strcmp(a, "-pie"))
            fail("unsupported option", a);
    }
    if (!install_name) install_name = output_path;
    resolve();
    layout();
    emit();
    return 0;
}
