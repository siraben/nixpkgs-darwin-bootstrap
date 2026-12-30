/* Link x86_64 Mach-O objects and archives into a signed Darwin executable. */
#include <strings.h>
#include <unistd.h>
#include "ld.h"

const char *program_name = "ld";
const char *output_path = "a.out", *map_path, *sdk;
/* GCC 4.6 targets 10.8. The pinned SDK supplies the default SDK version. */
unsigned deployment = 0x0a0800, sdk_version = 0x0e0400;
int dylib, pad_install_names;
unsigned stack_size, header_padding;
const char **interfaces;
unsigned ninterfaces;
uint64_t image_base = EXECUTABLE_BASE;
const char *install_name;
unsigned current_version = 0x10000, compatibility_version = 0x10000;
const char **rpaths;
unsigned nrpaths;

/* Mach-O alignments are base-two exponents. */
unsigned align_to(unsigned n, unsigned power)
{
    if (power > 28 || n > VM_LIMIT) fail("image too large", NULL);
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

unsigned version(const char *s)
{
    unsigned v = 0;
    for (int i = 0; i < 3; ++i)
    {
        char *end;
        unsigned long part = strtoul(s, &end, 10);
        if (end == s || part > (i ? 255 : 65535)) fail("bad version", s);
        v |= part << (16 - 8 * i);
        if (!*end) return v;
        if (*end != '.') fail("bad version", s);
        s = end + 1;
    }
    fail("bad version", s);
    return 0;
}

/* ld expresses sizes in hexadecimal, with or without a 0x prefix. */
static unsigned hex_size(const char *s)
{
    char *end;
    unsigned long n = strtoul(s, &end, 16);
    if (end == s || *end || n > LIMIT) fail("invalid size", s);
    return n;
}

static void input(const char *path)
{
    size_t n = strlen(path);
    if (n >= 4 && !strcmp(path + n - 4, ".tbd"))
        interfaces[ninterfaces++] = path;
    else
        add_file(path);
}

static int try_library(const char *dir, const char *name)
{
    char *path = join(dir, "/", name);
    if (!access(path, R_OK))
    {
        input(path);
        return 1;
    }
    free(path);
    return 0;
}

int main(int argc, char **argv)
{
    expand_arguments(&argc, &argv);
    rpaths = allocate(argc, sizeof(char *));
    const char **dirs = allocate(argc, sizeof(char *));
    const char **frameworks = allocate(argc, sizeof(char *));
    interfaces = allocate(argc, sizeof(char *));
    int ndirs = 0, nframeworks = 0, explicit_platform = 0;
    for (int i = 1; i < argc; i++)
    {
        const char *a = argv[i];
        if (!strncmp(a, "-L", 2))
            dirs[ndirs++] = a[2] ? a + 2 : argument(a, argv + ++i);
        else if (!strncmp(a, "-F", 2))
            frameworks[nframeworks++] = a[2] ? a + 2 : argument(a, argv + ++i);
        else if (!strcmp(a, "-syslibroot"))
            sdk = argument(a, argv + ++i);
    }
    if (sdk)
    {
        dirs[ndirs++] = join(sdk, "/usr/lib", "");
        frameworks[nframeworks++] = join(sdk, "/System/Library/Frameworks", "");
    }

    for (int i = 1; i < argc; i++)
    {
        const char *a = argv[i];
        if (a[0] != '-')
            input(a);
        else if (!strcmp(a, "-o"))
            output_path = argument(a, argv + ++i);
        else if (!strcmp(a, "-sectcreate"))
        {
            const char *segment = argument(a, argv + ++i);
            const char *name = argument(a, argv + ++i);
            add_section(segment, name, argument(a, argv + ++i));
        }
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
        else if (!strcmp(a, "-stack_size"))
            stack_size = hex_size(argument(a, argv + ++i));
        else if (!strcmp(a, "-headerpad"))
            header_padding = hex_size(argument(a, argv + ++i));
        else if (!strcmp(a, "-headerpad_max_install_names"))
            pad_install_names = 1;
        else if (!strcmp(a, "-map"))
            map_path = argument(a, argv + ++i);
        else if (!strcmp(a, "-syslibroot"))
            ++i;
        else if (!strcmp(a, "-macosx_version_min") || !strcmp(a, "-macos_version_min"))
            deployment = version(argument(a, argv + ++i));
        else if (!strcmp(a, "-sdk_version"))
        {
            unsigned sdk_value = version(argument(a, argv + ++i));
            if (!explicit_platform) sdk_version = sdk_value;
        }
        else if (!strcmp(a, "-platform_version"))
        {
            const char *platform = argument(a, argv + ++i);
            if (strcasecmp(platform, "macos") && strcmp(platform, "1"))
                fail("expected macOS platform", platform);
            deployment = version(argument(a, argv + ++i));
            sdk_version = version(argument(a, argv + ++i));
            explicit_platform = 1;
        }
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
        else if (!strcmp(a, "-framework"))
        {
            const char *name = argument(a, argv + ++i);
            char *leaf = join(name, ".framework/", name);
            char *stub = join(leaf, ".tbd", "");
            int j;
            for (j = 0; j < nframeworks; j++)
                if (try_library(frameworks[j], stub) ||
                    try_library(frameworks[j], leaf))
                    break;
            if (j == nframeworks) fail("framework not found", name);
            free(leaf);
            free(stub);
        }
        else if (!strncmp(a, "-L", 2) || !strncmp(a, "-F", 2))
        {
            if (!a[2]) ++i;
        }
        else if (!strncmp(a, "-l", 2))
        {
            char *stub = join("lib", a + 2, ".tbd");
            char *archive = join("lib", a + 2, ".a");
            char *shared = join("lib", a + 2, ".dylib");
            int j;
            for (j = 0; j < ndirs; j++)
                if (try_library(dirs[j], stub) || try_library(dirs[j], shared) ||
                    try_library(dirs[j], archive))
                    break;
            if (j == ndirs) fail("library not found", a);
            free(stub);
            free(archive);
            free(shared);
        }
        /* Search each directory for all supported formats before continuing.
         * The linker always signs, uses PIE and keeps DWARF unwind tables. */
        else if (strcmp(a, "-dynamic") && strcmp(a, "-adhoc_codesign") &&
                 strcmp(a, "-no_compact_unwind") && strcmp(a, "-pie") &&
                 strcmp(a, "-search_paths_first") && strcmp(a, "-w"))
            fail("unsupported option", a);
    }
    if (stack_size && (dylib || stack_size % 4096))
        fail("-stack_size requires a page-aligned executable stack", NULL);
    if (!install_name) install_name = output_path;
    resolve();
    layout();
    emit();
    return 0;
}
